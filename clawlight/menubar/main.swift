// Clawlight in the Mac menu bar: a dot in the light's colour, and the status
// card in a popover. Built and installed by build.sh; see README.md.
//
// The dot is polled from here rather than taken from the web view, because a web
// view in a closed popover gets throttled and the dot would keep an old colour.
// Anything not known to be current is a hollow grey ring, never the last colour.
import AppKit
import Carbon.HIToolbox
import Network
import ServiceManagement
import WebKit

struct Status: Decodable {
    struct Session: Decodable { let host, state, label, session: String }
    struct Limit: Decodable { let used_percentage, resets_at: Double }
    let state: String
    let sessions: [Session]
    let usage: [String: Limit]?
}

func log(_ message: String) {
    NSLog("clawlight: %@", message)
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Clawlight.log")
    if let handle = try? FileHandle(forWritingTo: url) {
        defer { try? handle.close() }
        // Only changes are logged, so this grows slowly; start over at 1 MB.
        if (try? handle.seekToEnd()) ?? 0 > 1_000_000 { try? handle.truncate(atOffset: 0) }
        try? handle.write(contentsOf: Data(line.utf8))
    } else {
        try? Data(line.utf8).write(to: url)
    }
}

/// Which address to use right now: the LAN one at home, the tailnet one elsewhere.
/// Asks the same server-url.sh the hooks use, so the two cannot disagree.
/// `-server URL` on the command line overrides it, for testing.
func resolveServer() -> String {
    if let fixed = UserDefaults.standard.string(forKey: "server") { return fixed }
    let info = Bundle.main.infoDictionary?["ClawlightEnvironment"] as? [String: String] ?? [:]
    let fallback = info["CLAWLIGHT_SERVER_URL"] ?? "http://localhost:8126"
    guard let script = Bundle.main.path(forResource: "server-url", ofType: "sh") else { return fallback }
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = ["-c", ". \"$0\"; clawlight_server_url", script]
    process.environment = info.merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { a, _ in a }
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return fallback }
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return output.isEmpty ? fallback : output
}

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate, WKNavigationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
    let pathMonitor = NWPathMonitor()
    let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config)
    }()

    var server = ""
    var status: Status?          // nil = not known to be current
    var loadedURL: URL?          // what the card is showing, nil if it failed
    var polling = false
    var generation = 0           // bumped to disown a poll that began before sleep or a network change
    var lastLogged = ""
    var lastPath = ""
    var dotPlace = ""            // last logged
    /// Where the card hangs from when it was not the dot that opened it.
    let anchor = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                          styleMask: .borderless, backing: .buffered, defer: false)

    let colours: [String: NSColor] = [  // same as COLORS in web/index.html
        "waiting": NSColor(srgbRed: 0.937, green: 0.267, blue: 0.267, alpha: 1),
        "active": NSColor(srgbRed: 0.133, green: 0.773, blue: 0.369, alpha: 1),
        "shells": NSColor(srgbRed: 0.961, green: 0.620, blue: 0.043, alpha: 1),
        "idle": NSColor(srgbRed: 0.420, green: 0.447, blue: 0.502, alpha: 1),
    ]
    let labels = ["waiting": "needs input", "active": "active", "shells": "running shells", "idle": "idle"]

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageLeading

        let controller = NSViewController()
        controller.view = webView
        webView.navigationDelegate = self
        popover.contentViewController = controller
        popover.behavior = .transient  // closes when you click elsewhere, or jump to a terminal
        popover.delegate = self

        anchor.backgroundColor = .clear
        anchor.level = .statusBar
        anchor.ignoresMouseEvents = true
        anchor.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        registerShortcut()

        render()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)

        // The right address depends on the network, and sleep makes everything old.
        // macOS reports a path again and again without it changing, so compare.
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let now = "\(path.status) \(path.availableInterfaces.map(\.name)) \(path.gateways)"
            guard let self, now != self.lastPath else { return }
            self.lastPath = now
            self.startOver("network changed", forget: false)
        }
        pathMonitor.start(queue: .main)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.startOver("woke up", forget: true)
            }
        log("started")
    }

    /// `forget` drops the colour at once; otherwise it stays until a poll fails.
    func startOver(_ why: String, forget: Bool) {
        log(why)
        generation += 1
        polling = false
        server = ""
        if forget {
            status = nil
            render()
            tellCard("goOffline()")
        }
        poll()
    }

    func poll() {
        if polling { return }
        polling = true
        let mine = generation
        let known = server
        DispatchQueue.global(qos: .utility).async {
            let base = known.isEmpty ? resolveServer() : known
            guard let url = URL(string: base + "/clawlight/api/status") else {
                DispatchQueue.main.async { self.finish(mine, base, nil) }
                return
            }
            self.session.dataTask(with: url) { data, response, _ in
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                let result = ok ? data.flatMap { try? JSONDecoder().decode(Status.self, from: $0) } : nil
                DispatchQueue.main.async { self.finish(mine, base, result) }
            }.resume()
        }
    }

    func finish(_ mine: Int, _ base: String, _ result: Status?) {
        guard mine == generation else { return }
        polling = false
        // Keep the card in step with the dot: it cannot tell by itself right away.
        if result == nil, status != nil { tellCard("goOffline()") }
        if result != nil, status == nil { tellCard("fetchStatus()") }
        status = result
        server = result == nil ? "" : base  // after a failure, work the address out again
        render()
        let state = result.map { labels[$0.state] ?? $0.state } ?? "unreachable"
        if "\(state) \(base)" != lastLogged {
            lastLogged = "\(state) \(base)"
            log("\(state) via \(base)")
        }
        showCard()  // also while closed, so the first click opens a loaded card
        logDot()
    }

    /// Where the dot is, when that changes. Nothing tells an app that its item is
    /// hidden: macOS leaves one it has no room for without a height, and Hidden Bar
    /// pushes its hidden part off the screen.
    func logDot() {
        guard let window = item.button?.window else { return }
        let frame = window.frame
        var place = "hidden: no room in the menu bar"
        if frame.height > 0 {
            let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
            place = screen.map { "\(Int($0.frame.maxX - frame.maxX)) points from the right edge" }
                ?? "hidden: pushed off the screen"
        }
        if place == dotPlace { return }
        dotPlace = place
        log("dot \(place)")
    }

    // MARK: without the dot

    /// ⌃⌥⌘L. Carbon is still the only global shortcut that needs no permission.
    func registerShortcut() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { delegate.toggleFromAnchor() }
            return noErr
        }, 1, &pressed, nil, nil)
        var key: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey | cmdKey),
                                         EventHotKeyID(signature: 0x434C_4157, id: 1),
                                         GetApplicationEventTarget(), 0, &key)
        if result != noErr { log("shortcut not available: \(result)") }
    }

    /// Opening the app while it runs (Spotlight, Finder).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !popover.isShown { toggleFromAnchor() }
        return false
    }

    func toggleFromAnchor() {
        if popover.isShown { return popover.performClose(nil) }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let view = anchor.contentView else { return }
        anchor.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 180, y: screen.visibleFrame.maxY - 1))
        anchor.orderFrontRegardless()
        openCard(from: view)
        log("card opened without the dot")
    }

    func openCard(from view: NSView) {
        showCard()
        tellCard("fetchStatus()")  // it may have been asleep
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) { anchor.orderOut(nil) }

    // MARK: the icon

    func render() {
        guard let button = item.button else { return }
        let colour = status.flatMap { colours[$0.state] }
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            if let colour {
                colour.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5)).fill()
            } else {
                NSColor.systemGray.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 2.5, dy: 2.5))
                ring.lineWidth = 1.5
                ring.stroke()
            }
            return true
        }
        image.isTemplate = false
        button.image = image

        var text = "Claude: server not answering"
        if let status {
            text = "Claude: \(labels[status.state] ?? status.state)"
            let names = status.sessions.filter { $0.state == status.state }.map { $0.label }
            if !names.isEmpty { text += " - " + names.joined(separator: ", ") }
        }
        button.toolTip = text
        button.setAccessibilityLabel(text)
        image.accessibilityDescription = text

        var title = ""
        if UserDefaults.standard.bool(forKey: "showPercent"),
           let limit = status?.usage?["five_hour"], limit.resets_at > Date().timeIntervalSince1970 {
            title = " \(Int(limit.used_percentage.rounded()))%"
        }
        button.title = title
    }

    // MARK: clicks

    @objc func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            openCard(from: button)
        }
    }

    func showCard() {
        // Room for the sessions there are; the card itself scrolls past that.
        let rows = CGFloat(max(status?.sessions.count ?? 1, 2))
        popover.contentSize = NSSize(width: 320, height: min(130 + rows * 24, 420))
        guard !server.isEmpty else {
            if loadedURL == nil { showMessage("The clawlight server is not answering.") }
            return
        }
        guard let url = URL(string: server + "/clawlight/?card"), url != loadedURL else { return }
        loadedURL = url
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8))
    }

    /// Calls a function of the page, if the page is what is loaded.
    func tellCard(_ call: String) {
        guard loadedURL != nil, !webView.isLoading else { return }
        webView.evaluateJavaScript("void \(call)") { _, error in
            if let error { log("card \(call): \(error.localizedDescription)") }
        }
    }

    func showMessage(_ message: String) {
        webView.loadHTMLString("""
            <body style="margin:0;padding:16px;background:#0b0b0d;color:#999;font:13px -apple-system">\(message)</body>
            """, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.query == "card" { log("card loaded from \(webView.url?.host ?? "?")") }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        log("card failed: \(error.localizedDescription)")
        loadedURL = nil
        showMessage("The card did not load.")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadedURL = nil }

    // MARK: the right-click menu

    func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, on: Bool = false) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.state = on ? .on : .off
        }
        add("Open Full Page", #selector(openPage))
        add("Reload Card", #selector(reloadCard))
        add("Show Session Percentage", #selector(togglePercent), on: UserDefaults.standard.bool(forKey: "showPercent"))
        add("Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit Clawlight", #selector(quit))
        // Not item.menu: that would take the left click too.
        if let button = item.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
        }
    }

    @objc func openPage() {
        DispatchQueue.global().async {
            let base = resolveServer()
            DispatchQueue.main.async {
                if let url = URL(string: base + "/clawlight/") { NSWorkspace.shared.open(url) }
            }
        }
    }

    @objc func reloadCard() {
        loadedURL = nil
        showCard()
    }

    @objc func togglePercent() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "showPercent"), forKey: "showPercent")
        render()
    }

    @objc func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            log("open at login: \(error.localizedDescription)")
        }
        // Registered but switched off in System Settings: only the user can turn it on there.
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc func quit() { NSApp.terminate(nil) }
}

// build.sh --uninstall: the login item can only be removed by the app itself.
if CommandLine.arguments.contains("--unregister") {
    try? SMAppService.mainApp.unregister()
    exit(0)
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // no Dock icon
app.run()
