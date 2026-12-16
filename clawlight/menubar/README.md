# Clawlight in the Mac menu bar

A dot in the menu bar in the light's colour. Click it for the status card
(sessions and usage limits); click a session to jump to its console.

| | |
|---|---|
| **Runs on** | any Mac with the clawlight hooks set up (`../README.md`); macOS 13 or later |
| **Started by** | you, or "Open at Login" in its right-click menu |
| **Installed at** | `~/Applications/Clawlight.app` (a build, not in git) |
| **Log** | `~/Library/Logs/Clawlight.log`, changes only |

## Install, update, remove

```sh
clawlight/menubar/build.sh              # build, install, start
clawlight/menubar/build.sh --uninstall  # app, login item, settings and log
```

- **Needs** Apple's Command Line Tools and `jq`. No Xcode, no developer account:
  an app built on the Mac itself is not a download, so Gatekeeper does not ask.
- **Build it on each Mac.** It is built for that Mac's own processor.
- **Re-run after** changing `main.swift` or `../server-url.sh`, or re-running the
  hook setup. The card is a web page from xero (`/clawlight/?card`), so a change
  to its look needs no rebuild, only "Reload Card" in the right-click menu.

## The dot

| Dot | Meaning |
|---|---|
| red, green, amber, grey | needs input, active, running shells, idle |
| **hollow grey ring** | not known: xero is not answering, or the Mac just woke up |

Right-click for the full page, reloading the card, the session percentage next to the dot, opening
at login, and quitting.

## When the dot is not there

macOS hides menu bar icons it has no room for (beside the notch, behind a front app
with many menus, in Hidden Bar's hidden part), and an app can neither prevent it nor
choose its place. The app keeps running; the log says `dot hidden by macOS`.

- **⌃⌥⌘L** opens and closes the card, dot or not. So does opening Clawlight again.
- **To keep the dot in view,** ⌘-drag it to the far right, past Hidden Bar's `|`.

## Worth knowing

- **The app polls the dot itself** (every 3 s). The card is a web view, and macOS
  slows those down while the popover is closed, so its colour could go stale.
- **The address** (LAN at home, tailnet elsewhere) is picked by `server-url.sh`,
  as for the hooks, and again after any failure, network change or wake-up.
- **"Find devices on your local network"** may be asked the first time it uses
  the LAN address. Allow it, or the dot stays hollow at home.
- **Testing:** `open ~/Applications/Clawlight.app --args -server http://127.0.0.1:18130`
  points it at another server for that run.
