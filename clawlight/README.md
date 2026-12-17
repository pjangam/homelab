# Clawlight (software-only)

A color-coded status light for Claude Code sessions - green while Claude is
working, red when it needs your input, amber when a session's turn ended but
its own background shells are still running, gray when nothing's running. This is a
software stand-in for the parked "Claw Light" hardware idea in `PROJECTS.md`
(a physical ESP32 desk light) - no hardware here, just a web page you keep
floating on top of everything else via the browser's native Picture-in-Picture.

## How it works

- `server.py` runs on `xero` (port 8126, reverse-proxied by Caddy under
  `/clawlight`). It holds an in-memory registry of active sessions and serves
  the status page + a JSON/SSE API. The session list is saved to
  `~/.local/state/clawlight/sessions.json`, so a restart keeps it.
- `set-status.sh` is called by Claude Code hooks on every relevant event. It
  reads the session ID (and cwd, for labeling) from the hook's stdin JSON and
  POSTs the new state to the server. Failures are swallowed so a network
  hiccup never blocks an actual Claude Code turn. It also honours a
  per-session ignore marker - see "Hiding a single session" below.
- Each session tracks three things: a **foreground** state (`active`/`waiting`,
  from `UserPromptSubmit`/`Stop`/`Notification`/`PermissionRequest`), a
  **needs-input** flag (set by `Notification`/`PermissionRequest` only, cleared
  by `active`, and the sole trigger for a push - see "Push notifications"), and
  a **background** task counter (from `SubagentStart`/`SubagentStop`/
  `TaskCreated`/`TaskCompleted`). A session reads as `active` if either the
  foreground turn is active OR any background task is still running - so a
  forked/background agent still working doesn't make the light lie about
  needing your input just because the main turn ended.
- **Background shells** (Bash `run_in_background`, Monitor) fire no hook at
  all when they start or finish, so the counter above can't see them. Instead
  `set-status.sh` checks the process table when `Stop` fires: every shell
  Claude Code runs a command in is a direct child of the `claude` process
  sourcing a `~/.claude/shell-snapshots/` file, and no foreground command can
  still be running at `Stop`, so any such child left is a background one. Then
  it reports `shells` instead of `waiting` - **amber**, never a push. Claude is
  re-invoked when the shell finishes, and that turn's own `Stop` re-checks.
  The same check covers the **idle nudge**: about 60s after a turn ends,
  Claude Code sends a `Notification` ("Claude is waiting for your input").
  With the session's own shells still running, that stays `shells` too.
  Before 2026-09-24 it turned the light red, and could push, a minute into
  every long background job. A permission prompt is still red.
  Two edges: a turn you interrupt (Esc) with a shell still running shows amber
  though it is waiting on you, and between a shell finishing and Claude's
  reply it can read amber for a few seconds. The Pi LED shows `shells` as
  green (amber there already means idle/unknown).
- The light is an **aggregate** across every session that has reported in and
  hasn't gone stale ([below](#how-long-a-session-stays-on-the-light)): red if any session needs input, green if any is
  active, amber if any is only waiting on its own shells, gray otherwise. This intentionally doesn't distinguish which
  account a session belongs to - on both machines only one account is logged
  in at a time, so concurrent sessions are never split across accounts on the
  same host.
- Each session is labeled by its cwd's last path segment (e.g. `homelab`),
  falling back to a short session id if cwd wasn't available yet. Inside
  tmux it also reports the tmux session's name (the group name, for a grouped
  session) as `session` in `/api/status`; the Pi's screensaver clock shows
  sessions as `label:session`. `claude-tmux-name.zsh`, sourced from `~/.zshrc`, also
  starts every Claude Code session inside tmux with `claude -n <tmux session>`,
  so `/resume` shows the same name.
- **A `/rename` name wins over the tmux one.** `set-status.sh` reads the last
  `custom-title` line of the session's transcript (`transcript_path` in the hook
  input) and reports it as `session`. Remote Control sessions have no tmux pane,
  so this is the only way they get a name past plain `homelab`.
- The page
  shows `host/label: state` per session, and the
  floating card lists every session with its own colour, so you can tell *which* console needs you, not just that one
  does.
- `web/index.html` shows the light and a "Float" button. Float opens a small
  always-on-top **card**: the colour with its state, every session (most urgent
  first), and the usage limits. The same card is floated in one of two ways:

  | Browser | How | Resizing | Clicking a session |
  |---|---|---|---|
  | Chrome, Edge and other Chromium on desktop | a real document (`documentPictureInPicture`, `buildCard`) | free; text shrinks and wraps, a long list scrolls | jumps to its console |
  | Safari, iOS | a canvas streamed into a video (`captureStream()`, `drawCanvas`) | scales the whole picture | not possible, it is a video frame |

  A change to the card's look has to be made in both functions.

## Setup on xero (the server)

```bash
systemctl --user daemon-reload
systemctl --user enable --now clawlight-server.service
systemctl --user enable --now clawlight-focus-agent.service
```

Then reload Caddy so `/clawlight` is proxied:

```bash
docker compose restart caddy
```

Hooks are wired in the **global** `~/.claude/settings.json` (not a
project-local one) so the light reflects whichever Claude Code session is
running, in whichever repo:

- `UserPromptSubmit` → `clawlight/set-status.sh active`
- `Stop` → `clawlight/set-status.sh waiting`
- `Notification` → `clawlight/set-status.sh input_needed`
- `PermissionRequest` → `clawlight/set-status.sh input_needed`
- `PostToolUse` → `clawlight/set-status.sh active`
- `SessionEnd` → `clawlight/set-status.sh end`
- `SubagentStart` → `clawlight/set-status.sh task_start`
- `SubagentStop` → `clawlight/set-status.sh task_end`
- `TaskCreated` → `clawlight/set-status.sh task_start`
- `TaskCompleted` → `clawlight/set-status.sh task_end`

`input_needed` is `waiting` plus "and it's a human it's waiting for" - same red
light, but the only state that can send a push.

`PostToolUse` exists specifically to close a gap: approving a permission
prompt (which set `input_needed` via `PermissionRequest`) has no dedicated
"resolved" hook, so nothing flipped the state back once Claude resumed - the
next tool call succeeding is the natural "I'm working again" signal instead.

(Written by `setup-clawlight-hooks.sh` - see "Setup on another machine", it
works here too and defaults to the local server - rather than hand-edited, so
the JSON schema stays correct and no event ends up sending the wrong state.
Hooks are read when a session starts, so changes generally take effect on the
*next* new session rather than the one that made them.)

## Setup on another machine (e.g. the MacBook)

1. `git clone` this repo on that machine and make sure `jq` and `curl` are
   installed. A clone, not copies: `git pull` is then the whole deploy, where
   scp'd copies made "committed on xero" and "running on the Mac" two
   different things (three debugging rounds went on stale copies, 2026-09-09).
2. Wire the ten hooks into that machine's global `~/.claude/settings.json`,
   from the clone, with the name you want this machine to show up as:
   ```bash
   bash ~/code/homelab/clawlight/setup-clawlight-hooks.sh --host mbp19 --dry-run
   bash ~/code/homelab/clawlight/setup-clawlight-hooks.sh --host mbp19 \
        --server https://xero.<your-tailnet-suffix>
   ```
   It writes all ten with the right state per event, embedding
   `CLAWLIGHT_SERVER_URL` and `CLAWLIGHT_HOST_NAME` in each command - hook
   commands don't source your shell profile, so exporting them in a profile is
   not enough. It backs `settings.json` up, leaves any non-clawlight hooks
   alone, and is re-runnable: it strips the old set-status.sh hooks before
   writing, so a second run re-points paths rather than duplicating hooks.
   `--server` defaults to whatever the existing hooks already use, so a re-run
   to rename the host needs only `--host`. On a machine that lives at home,
   add `--lan-url` so reporting survives Tailscale being stopped - see
   "Reporting over the LAN" below.

   **It checks the server is reachable before writing, and afterwards proves
   the report actually arrived** rather than saying "done". Both matter
   because every failure on this path is silent by design - `set-status.sh`
   swallows errors so a network hiccup can't break a Claude Code turn, so a
   wrong URL looks exactly like nothing happening. The same goes for the state
   per event: `Notification`/`PermissionRequest` → `input_needed`, not
   `waiting`. Getting that one wrong leaves the light working perfectly while
   the machine never sends a push, ever (hand-wired wrong on the MacBook,
   found 2026-09-10 - which is why this is a script now and not a list to copy
   by hand).

3. Pick a host label that says which machine it is. The light shows
   `host/label` per session, so short and distinct beats descriptive: `xero`, `mac` (the M2), `mbp19`
   (the 2019 Intel 16", onboarded 2026-09-19). `--host` defaults to
   `hostname`, which on a Mac is a DHCP-style
   `Pramods-MacBook-Pro.local` - worth overriding.

4. Install the focus agent, so the light can jump you to a console on this
   machine (see "Jumping to the console that needs you"). Run this **on the
   Mac**, from the clone, and **after step 2** - it reads the hooks step 2
   wrote rather than taking the server and host again, and refuses to run if
   they aren't there. It re-points every clawlight hook at the clone's
   `set-status.sh` (backing up `settings.json` first, and warning about any
   event whose hook is missing or sends the wrong state), detects the
   terminal's AppleScript name, then writes and loads the launchd plist for the
   clone's `focus-agent.sh`:
   ```bash
   bash ~/code/homelab/clawlight/setup-mac-focus-agent.sh --dry-run   # show what it would do
   bash ~/code/homelab/clawlight/setup-mac-focus-agent.sh
   ```
   Updating afterwards is `git pull`. `set-status.sh` changes apply on the
   next hook event; `focus-agent.sh` is long-running, so also
   `launchctl kickstart -k gui/$(id -u)/dev.clawlight.focus-agent`. Re-run
   the setup script only if `clawlight/` moves within the repo, since the
   hooks and plist hold its path.
   It reads `CLAWLIGHT_SERVER_URL`/`CLAWLIGHT_HOST_NAME` back out of the hook
   commands (and `CLAWLIGHT_LAN_URL`/`CLAWLIGHT_HOME_GATEWAY_MAC` with them,
   since a launchd agent has no shell profile to read them from) rather than
   taking them again, so the agent can't end up disagreeing with what the
   hooks report - the failure mode where clicks
   route to a host nobody is listening for. `clawlight/launchd/` holds the
   plist template if you'd rather do it by hand.

Both accounts on the MacBook share the same hook config (since only one is
logged in at a time), so no extra setup is needed per account.

## Mac menu bar app

[`menubar/`](menubar/README.md): the light as a dot in the menu bar, with the
card one click away. It shows this page's card-only view, `/clawlight/?card`.

## Usage limits on the page

Under the session list, and at the bottom of the floating card, the page shows how much of the Claude plan is used:

```
Session  11%  resets 6 PM
Week     52%  resets Thursday 2:30 PM
Fable     0%  resets Thursday 2:30 PM
```

- **Where it comes from:** `server.py` on xero runs `claude -p "/usage"` every 5
  minutes. That calls no model (0 tokens). Limits belong to the account, so use
  on any machine is included and nothing runs on the Macs for this.
- **Whose limits:** the account Claude Code on xero is logged in to.
- **Panel gone?** The server hides numbers older than 30 minutes. Usually xero's
  Claude login expired, or a Claude update changed the wording of `/usage` (the
  pattern is `USAGE_LINE_RE`). The reason is in
  `journalctl --user -u clawlight-server | grep usage`.
- **`–` with "reset"** means the window has just reset; the next poll fills it in.
- Tests: `scripts/clawlight/test_clawlight_usage.py`.

## Physical LED (wol-sender Pi)

A red/green bi-colour LED on the Pi's GPIO shows the same aggregate state as the web page,
without needing a browser tab open. It works here only because that Pi happens
to sit next to the desk - anywhere else this would need the ESP32 version
parked in `PROJECTS.md`.

```sh
scripts/clawlight/deploy_clawlight_led_pi.sh --dry-run   # --no-gpio, foreground, no LED needed
scripts/clawlight/deploy_clawlight_led_pi.sh             # install + enable clawlight-led.service
```

**State reaches the Pi over MQTT, not the SSE endpoint the web page uses.** A
hardware light has the opposite requirement to a web page: it has to be right
the moment it powers on, and clawlight only emits on hook events - so a
subscriber starting cold during a quiet stretch would sit wrong for as long as
the quiet lasted. `server.py` publishes the aggregate to `clawlight/state`
**retained**, so the broker replays it to the Pi the instant it connects.
Verified: the LED is correct within a second of process start.

Colours: green active (and `shells` - see "How it works"), red waiting, dim steady amber idle (dim rather than off,
so "nothing running" is distinguishable from "unplugged"), **amber pulse when
the state is unknown**. The LED has no blue die, so amber is red and green mixed;
the idle shade is the pulse's own amber held steady at low brightness, and only
the pulse ever moves.

That last one is the design's whole point. `server.py` sets an MQTT last-will
on `clawlight/availability`, so if it dies the broker announces `offline` on
its behalf and the light stops claiming to know anything. A light that keeps
showing a stale colour is worse than no light - see the 2026-09-07 MirAIe
outage, where something that looked healthy while reporting nothing went
unnoticed for 29 hours. Both paths are tested: killing `clawlight-server`
turns the LED amber within a second, and restarting it restores the real
colour.

Wiring diagram: `clawlight/led_wiring.html` (published at
https://claude.ai/artifact/UDgsMP8uYK5FkHFydLMwP9). Pin choice is in
`docs/gpio_pinout.md`. Set `COMMON_ANODE = True` in
`scripts/clawlight/clawlight-led.py` if the LED reads inverted (bright when idle).
`scripts/clawlight/test_clawlight_led.py` checks the pin output on gpiozero mock
pins, no Pi or LED needed.

## Mirroring onto the WLED strip

`wled-mirror.py` sets the aarti-lights WLED strip (192.168.1.127 since the Diwali 2026 board; .125 is now the bedroom voice satellite) to a solid
colour matching the clawlight state (same colours as the web page), polling
`/api/status` every 2s. It runs as `clawlight-wled-mirror.service`:

```bash
cp systemd/user/clawlight-wled-mirror.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user start clawlight-wled-mirror.service   # stops aarti-lights
systemctl --user start aarti-lights.service            # hands the strip back
```

The unit `Conflicts=` with `aarti-lights.service`, whose realtime UDP would
otherwise override it, so starting either stops the other. It is not enabled
at boot, since aarti-lights is. It turns WLED on at every state change, so
after Home Assistant's 23:00 off the strip comes back on at the next change.

## Jumping to the console that needs you

Clicking a session on the page switches that machine's terminal to the tmux
pane it's running in - the light stops being only an indicator and becomes the
way you get there. (Borrowed from `clawlight-cli`'s jump-to-terminal; see
`PROJECTS.md` for why the rest of that tool still isn't a fit.)

**Sessions are addressed by tmux pane.** `set-status.sh` reports `$TMUX`'s
socket and `$TMUX_PANE` along with the state. A session started outside tmux
has neither, and the page shows it as **unreachable** rather than offering a
jump that would quietly do nothing.

**The server never runs tmux itself.** Each host runs `focus-agent.sh`, which
holds an SSE connection to `/clawlight/api/focus-stream?host=<its host>` and
runs the tmux commands locally. This is the whole reason the feature works on
both machines: xero's server can reach xero's tmux but never the MacBook's, so
executing server-side would have meant two implementations of the same thing -
one of them the one that actually matters, since most sessions are on the Mac.
Routing instead means one code path, tested once.

A few consequences worth knowing:

- **A click at a host whose agent isn't running is refused, not accepted.**
  The server counts live `/api/focus-stream` subscribers per host, so the page
  can say "no focus agent running on mac" instead of flashing success at a
  jump that could never happen. A control that lies about having worked is
  worse than one that says it didn't.
- **An accepted request still expires after 15s** if the agent disconnects
  before collecting it, and is dropped outright when that host's last agent
  goes away. Either way you never get yanked somewhere you asked for minutes
  ago - the "never act on stale state" rule again.
- **Only the newest request per host is kept.** Clicking twice takes you to
  the second one, not through the first.
- **`CLAWLIGHT_HOST_NAME` must match what `set-status.sh` reports** on that
  machine. If they disagree, requests route to a host nobody is listening for
  and clicks silently do nothing.
- **On macOS, set `CLAWLIGHT_FOCUS_APP`** to the terminal app you run tmux in.
  Switching the tmux window is useless if the terminal is still behind the
  browser. For iTerm the agent goes further and selects the *tab* that owns
  the tmux client's tty - activating the app alone leaves it on whatever tab
  you were last on, which looks like the jump went to the wrong place.
- **A session reached over ssh needs both machines, and gets them.** Clicking
  a xero session that you are viewing through an ssh tab on the Mac is two
  jobs: xero switches its tmux, and the Mac surfaces the tab holding that ssh
  session. Neither agent can see into the other's world, and the tmux client's
  tty on xero is a pty there, not a local tab - so the link between them is
  the ssh connection's **source port**, which exactly one process on exactly
  one machine owns.

  After handling the tmux half, the agent reads `SSH_CONNECTION` out of the
  tmux client's environment and announces it. The server broadcasts that to
  every other host rather than addressing it, because the announcing host
  knows the connection but not which clawlight host label sits at the far end;
  each agent runs one `lsof` for that port and only the real owner finds
  anything. That agent then resolves the owning process to a tty - stepping
  through a local tmux pane first if the ssh is itself running inside tmux -
  and selects the terminal tab for it.

  Needs `lsof` on the far machine, and only announces from Linux (it reads
  `/proc/<pid>/environ`); a macOS client is local and already handled
  directly.
- **On the iPhone, Float can take two taps** - the page starts the hidden video
  playing on load, but iOS can refuse that autoplay (Low Power Mode, Safari's
  per-site Auto-Play setting, and Orion the same). The video then never gets a
  frame, and PiP needs one. So the first tap starts the video ("Tap again to
  float") and the second floats it. Before 2026-12-17 the button just stayed
  greyed out.
- **In Safari and iOS you can't click the PiP window** - it's a video frame, not
  a page (Chromium floats a real one, where you can). There, jumping
  happens from the actual page, which is also where an ntfy notification's
  click-through lands you, so "phone buzzes → tap → jump" is one path.

Tested by `scripts/clawlight/test_clawlight_focus.py` (routing, staleness, and rejection
of tmux coordinates that arrive malformed over the wire) and
`scripts/clawlight/test_clawlight_focus_e2e.sh`, which runs a throwaway tmux server with
a real attached client against the live server and checks the client actually
moves.

## Jumping to a console from the iPhone

On an iPhone or iPad, tapping a session opens it in Termius instead of moving a
desk terminal. The phone can't run a focus agent, and a desk-style jump from it
would move the Mac's terminal while you're looking at the phone.

**The target goes through the server, because Termius links can't carry a
command** (checked 2026-09-17: a link can open a host, nothing more). So:

1. The tap posts `/clawlight/api/phone-jump`, which records "the phone wants
   pane X" for that session's host.
2. The page opens that host's link from `CLAWLIGHT_PHONE_OPEN_URLS`, if one is
   set. Otherwise it tells you to open the host in Termius yourself.
3. The saved Termius host's startup command, `phone-attach.sh`, claims the
   request (`/clawlight/api/phone-claim`) and attaches to that pane.

**Setup, once per host** (xero and the Mac):

- In Termius, save a host for the machine and set its startup command to the
  script's path in that machine's checkout, e.g.
  `~/code/homelab/clawlight/phone-attach.sh`. It needs
  `CLAWLIGHT_SERVER_URL` and `CLAWLIGHT_HOST_NAME` from your shell profile, the
  same as `set-status.sh`. The Mac also needs Remote Login on.
- Optional, on xero: in `.env.clawlight` (gitignored), set
  `CLAWLIGHT_PHONE_OPEN_URLS=xero=<link>,mac=<link>` and restart
  `clawlight-server`. Whether an `ssh://` link opens the *saved* host (with its
  startup command) or a bare connection is untested. A Shortcut wrapping
  Termius's "Connect to a host" action, opened with
  `shortcuts://run-shortcut?name=<name>`, is the other candidate.

What to expect:

- **Only a request up to 60s old is used**, and only once. A plain Termius
  connect later says "no jump requested" and leaves you at the shell.
- **The phone gets its own grouped session** (`phone-<pid>`). It shares the
  windows, so switching to the tapped window doesn't switch the desk terminal.
  It is removed when the phone detaches.
- **Two things still change on the desk.** The tapped pane becomes the active
  pane of its window for every client. With `window-size latest`, the window
  shrinks to the phone's size until the desk terminal is used again.
- **The page can't confirm the attach.** "Opening Termius" means only that the
  request was recorded.

Tested by `scripts/clawlight/test_clawlight_phone_jump.py` (routing, claim-once
and expiry) and `scripts/clawlight/test_clawlight_phone_jump_e2e.sh`, which runs
`phone-attach.sh` in a pty against the live server and a throwaway tmux server.

## Push notifications

The server pushes to a self-hosted ntfy topic ("Claude needs you") when a
session is stuck on you. Two rules keep it a signal rather than a buzz per
message:

- **Only `input_needed` counts, never `Stop`.** `Stop` fires at the end of
  every message, so notifying on it means a notification per message. A push
  needs the session to be red *and* to have said it's waiting on a human -
  i.e. a permission prompt, or Claude Code's own "waiting for your input"
  notification after you leave a prompt unanswered.
- **It waits `NOTIFY_DELAY_SECONDS` (20s), then re-checks.** The light
  flickers red more often than you'd expect - a background shell finishing, a
  permission you answer as it appears - and anything that resolves inside the
  delay never sends. `NOTIFY_COOLDOWN_SECONDS` (60s) then keeps a run of
  prompts from becoming a run of notifications: by the second one you're
  already looking at the screen.

Notifications are edge-triggered per session, so a second console asking while
the first is still unanswered gets its own push (subject to the cooldown), and
a session sitting at a prompt never re-fires. A session whose light is green
because background work is still running doesn't push until that work ends and
the light actually goes red.

No `NTFY_CLAWLIGHT_TOKEN` in the environment = pushes silently disabled, which
is the right behaviour anywhere but xero.

Tested by `scripts/clawlight/test_clawlight_notify.py`, and end to end against the live
server and topic by `scripts/clawlight/verify_clawlight_notify.sh` (which does buzz the
phone once).

## How long a session stays on the light

Each session reports the pid of its Claude process, and each machine's
`focus-agent.sh` tells the server about twice a minute which of those are running
(`/clawlight/api/alive`).

| Session | Stays until |
|---|---|
| in tmux, Claude running | it ends, however quiet it is. One left waiting overnight keeps the light red. Closing a terminal tab only detaches tmux, so the session stays |
| in tmux, Claude killed | about a minute later (missing from two reports) |
| in tmux, but no reports (laptop asleep, agent stopped) | 30 minutes; it returns when the reports do, for up to 14 days |
| outside tmux | 30 minutes without activity |

- **Green but silent for 30 minutes turns red**, without a push: the turn was
  interrupted (Esc fires no hook) or its last report got lost.
- **Restart the focus agent** after changing `focus-agent.sh`; it is long-running.
- Tested by `scripts/clawlight/test_clawlight_sessions.py`.

## Hiding a single session

To keep one session off the light without dropping the hooks for every other
session on that machine, create a marker file named after its session id:

```sh
mkdir -p ~/.claude/clawlight-ignore
touch ~/.claude/clawlight-ignore/<session_id>
```

Delete the marker to unhide it. `CLAWLIGHT_IGNORE_DIR` overrides the location.

An ignored session reports `end` instead of its real state rather than just
going quiet. Going quiet would leave whatever it last reported sitting on the
light until the server's 30-minute staleness prune, so hiding a session that
was `waiting` would keep the light red for half an hour; reporting `end`
removes it on its very next hook event.

The marker is keyed by session id, so it only ever applies to one session and
is dead weight once that session is gone - `~/.claude/clawlight-ignore` is
worth emptying occasionally. `scripts/clawlight/test_clawlight_ignore.sh` exercises this
against the running server using a throwaway session id.

## Reporting over the LAN (when Tailscale is down)

**Reporting never needed Tailscale.** `server.py` binds `0.0.0.0:8126`, so xero
answers on the LAN directly; the tailnet URL is only Caddy terminating TLS in
front of the same port. That matters because Tailscale on the M2 keeps
stopping, and when it does `xero.<tailnet>` stops resolving and every hook on
that machine reports nowhere - silently, because `set-status.sh` swallows
network errors so a hiccup can never break a turn. The light simply stops
mentioning the Mac (`PROJECTS.md`, the DNS entry's "knock-on worth knowing";
seen again 2026-09-28, when a `travolutionary` session was missing and *no* Mac
session was on the light at all).

So a machine can be given a LAN shortcut that is used **only while it is
actually at home**:

```bash
bash ~/code/homelab/clawlight/setup-clawlight-hooks.sh \
     --lan-url http://192.168.1.123:8126
```

Run it at home: `--gateway-mac` defaults to whatever the default gateway's MAC
is right then. `--gateway-mac none` retires the shortcut again.

**Why a gateway MAC and not just the IP.** A bare LAN IP in the hooks is only
correct on the home LAN. Elsewhere `192.168.1.123` is somebody else's machine,
and the report payload carries the session id, the project path and the tmux
session name - `192.168.1.0/24` is the most common home range there is, so an
IP or subnet check would happily post all of that to a cafe router's `.123`.
And when nothing holds the address the POST burns the full `curl -m 3`, ten
hooks a turn, so every turn drags. The default gateway's MAC is the cheapest
honest answer to "am I home": local, instant, no round trip, nothing leaked -
and unlike a hostname it does not depend on DNS, which on this Mac is the very
thing that keeps breaking (gating on a name would reintroduce the silent stop
it is escaping). Anything unexpected - no gateway, a cold ARP cache, a MAC that
does not match - falls back to the tailnet URL rather than guessing. Failing
closed costs at most one dropped report, since the next hook event re-sends the
state; failing open sends your project paths to a stranger.

The decision lives in `server-url.sh`, sourced by both `set-status.sh` (per
report) and `focus-agent.sh` (per reconnect - it is long-lived and the laptop
gets carried out of the house, so a cached LAN URL would leave it retry-looping
against a foreign network). Four variables, and with none of them set the
behaviour is exactly as it was:

| variable | meaning |
| --- | --- |
| `CLAWLIGHT_SERVER_URL` | the fallback, used away from home. `http://localhost:8126` by default, which is right on xero and wrong everywhere else |
| `CLAWLIGHT_LAN_URL` | used instead, while at home |
| `CLAWLIGHT_HOME_GATEWAY_MAC` | the router MAC that defines "at home". Both LAN variables are needed; a lone one is ignored |
| `CLAWLIGHT_HOST_NAME` | unchanged - this machine's label on the light |

`scripts/clawlight/test_clawlight_server_url.sh` covers it, including two
end-to-end cases that run the real `set-status.sh` against a throwaway listener
with a stubbed gateway, so a wrong choice fails rather than passing quietly.

**This does not replace Tailscale.** Off the home LAN the fallback URL is used,
so a machine that is away still needs the tailnet up to report at all.

## Viewing it

Open on whatever device you want the light on:

- Same tailnet: `https://xero.<your-tailnet-suffix>/clawlight/`
- LAN only: `http://<xero-LAN-IP>:8126/clawlight/` - the `/clawlight` prefix
  is not optional, `server.py` 404s anything outside it even on the direct port.

Click **Float** to pop it into Picture-in-Picture so it stays on top of other
windows (desktop) or floats over other apps (iOS Safari).

### In the car (CarPlay, via Home Assistant)

CarPlay has no browser, so neither this page nor the Pi's clock screen can be
shown there. Instead `server.py` publishes one-line summaries as retained JSON and
announces them over MQTT discovery, so HA creates the sensors by itself:

| Sensor in HA | Topic | Sessions | Example |
|---|---|---|---|
| **Claude** | `clawlight/summary` | all, homelab ones last | `Needs you: postbooking, homelab:hardware` |
| **Claude work** | `clawlight/summary/work` | any directory but `homelab` | `Working: postbooking` |
| **Claude homelab** | `clawlight/summary/homelab` | the `homelab` directory | `Needs you: hardware` |

- **Work and homelab are apart** because a line names only the sessions in its most
  urgent state: a waiting homelab session would hide the work.
- **The car's tile shows only the start of the line.** The full list is in the
  `sessions` attribute, which HA shows and CarPlay does not.
- **They go unavailable with the server**, via the same `clawlight/availability`
  last-will the LED uses. `clawlight/state` is separate, for the LED.
- **To show one:** HA app -> Settings -> Companion App -> CarPlay, turn CarPlay on,
  and add the sensor to the Quick Access list.

## Known limitations

- One global aggregate light, not per-session - though it does show *which*
  session is driving the current color, and clicking it jumps you there (see
  "Jumping to the console that needs you").
- A session started outside tmux can't be jumped to. It still shows on the
  light, marked unreachable.
- No auth beyond Tailscale/LAN reachability - matches the trust model already
  used by `projects-ui` and other services in this repo.
- **Outside tmux, listed doesn't mean alive.** `SessionEnd` only fires on a clean
  exit, so a closed terminal stays listed for up to 30 minutes.
- **Remote Control / desktop-app sessions** (from `claude-rc`) are outside tmux and
  show as `xero/homelab` with no tmux name, unreachable. Red there usually just
  means the turn ended (`waiting`). **Deleting or archiving** the session in the
  app ends its process cleanly, fires `SessionEnd` and takes it off the light within
  seconds (both tested 2026-12-17). A `/rename` name shows as `homelab:<name>`. Leaving it open keeps it until the 30-minute prune.
