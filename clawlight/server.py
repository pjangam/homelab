#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["paho-mqtt"]
# ///
"""Serves the clawlight status page and status API under /clawlight/*.

Sessions POST their state here (see set-status.sh, called from Claude Code hooks)
rather than each host writing a local file - this lets sessions on multiple
machines (xero, the MacBook) all contribute to one aggregate light. State lives
in memory only; a server restart just waits for the next hook event per session
to repopulate, which is fine since UserPromptSubmit/Stop fire constantly.
"""
import json
import os
import re
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HOST = "0.0.0.0"
PORT = 8126
PREFIX = "/clawlight"
WEB_DIR = Path(__file__).parent / "web"
STALE_AFTER_SECONDS = 30 * 60
# `input_needed` is `waiting` as far as the light is concerned; what sets it
# apart is that it comes only from the hooks that mean Claude is actually
# blocked on a human (a permission prompt, the idle nudge) rather than merely
# done talking, and it is the only state that sends a push. See
# maybe_notify_locked().
#
# `shells` is what `Stop` becomes when the turn ended with the session's own
# background shells still running (set-status.sh checks the process table).
# Claude gets re-invoked when they finish, so it is not waiting on you: amber,
# never a push, and ranked below `active` in the aggregate.
FOREGROUND_STATES = {"active", "waiting", "input_needed", "shells"}
BACKGROUND_STATES = {"task_start", "task_end"}

# --- push notifications (self-hosted ntfy) -----------------------------------
# Published over loopback rather than the tailnet URL: no TLS dependency, the
# publish token never leaves the host, and it still works if the tailnet is
# having a moment. The token is write-only on this topic (see
# tools/notify/setup_ntfy_users.sh), so a leak cannot read notification history.
#
# Credentials come from .env.ntfy via the systemd unit's EnvironmentFile.
# Unset token = notifications silently disabled, which is the correct
# behaviour on any machine that isn't xero.
NTFY_URL = os.environ.get("NTFY_URL", "http://127.0.0.1:8127/clawlight")
NTFY_TOKEN = os.environ.get("NTFY_CLAWLIGHT_TOKEN", "")
# Where the notification should take you when tapped. Optional.
NTFY_CLICK_URL = os.environ.get("CLAWLIGHT_PUBLIC_URL", "")
# Don't re-alert for this long after alerting. A session that asks again right
# away (e.g. several permission prompts in a row) is one interruption, not
# several - you are already looking at the screen by then.
NOTIFY_COOLDOWN_SECONDS = 60
# Wait this long before pushing, then check the session is *still* asking. The
# light flickers red for a moment more often than you'd think - a background
# shell finishing, a permission you answer as it appears - and none of those
# are worth a phone buzz. Anything you clear within the delay never sends.
NOTIFY_DELAY_SECONDS = 20

# --- MQTT state publishing (for the physical GPIO light on the Pi) ---------
# The web page reads state over SSE, but a hardware light wants the opposite
# contract: it must be correct the moment it powers on, not once something
# next happens. clawlight only emits on hook events, so a subscriber starting
# cold during an idle stretch would know nothing for as long as the idle lasts.
# A retained MQTT topic solves exactly that - the broker replays the current
# state to any subscriber the instant it connects.
#
# An LWT on the availability topic covers the other half: if this server dies,
# the broker publishes `offline` for us, so the light can show "I don't know"
# instead of confidently displaying a colour that stopped being true.
#
# Credentials come from .env.mqtt via the systemd unit's EnvironmentFile.
# Unset password = publishing silently disabled, matching the ntfy contract
# above (correct on any machine that isn't xero).
MQTT_HOST = os.environ.get("MQTT_HOST", "127.0.0.1")
MQTT_PORT = int(os.environ.get("MQTT_PORT", "1883"))
MQTT_USERNAME = os.environ.get("MQTT_USERNAME", "")
MQTT_PASSWORD = os.environ.get("MQTT_PASSWORD", "")
MQTT_STATE_TOPIC = os.environ.get("MQTT_STATE_TOPIC", "clawlight/state")
MQTT_AVAILABILITY_TOPIC = os.environ.get("MQTT_AVAILABILITY_TOPIC", "clawlight/availability")

# --- Home Assistant sensor (for CarPlay) -------------------------------------
# CarPlay has no browser, so neither the page nor the Pi's clock screen can be
# shown there - but the HA app can put a sensor on its CarPlay Quick Access
# tab. clawlight/state is a bare colour word the LED depends on, so the
# richer, human-readable version goes on its own retained topic and the LED's
# contract stays untouched. Discovery makes HA create the entity by itself.
MQTT_SUMMARY_TOPIC = os.environ.get("MQTT_SUMMARY_TOPIC", "clawlight/summary")
HA_DISCOVERY_TOPIC = "homeassistant/sensor/clawlight/config"
HA_DISCOVERY = {
    # No entity name of its own: HA then shows just the device's name, so
    # the CarPlay tile reads "Claude" rather than "Claude Claude".
    "name": None,
    "unique_id": "clawlight_summary",
    "icon": "mdi:robot-outline",
    "state_topic": MQTT_SUMMARY_TOPIC,
    "value_template": "{{ value_json.text }}",
    "json_attributes_topic": MQTT_SUMMARY_TOPIC,
    "availability_topic": MQTT_AVAILABILITY_TOPIC,
    "device": {"identifiers": ["clawlight"], "name": "Claude", "manufacturer": "homelab"},
}
# What the sensor's state says per aggregate. Short on purpose: a CarPlay tile
# has room for a few words, and HA caps a state at 255 characters.
SUMMARY_PREFIX = {"waiting": "Needs you", "active": "Working", "shells": "Shells running"}

mqtt_client = None
# Set to None to force a republish - used on (re)connect so a broker that lost
# its retained store gets repopulated rather than staying blank until the next
# state change, which during a quiet stretch could be hours away.
last_published: str | None = None
last_summary: str | None = None


# --- jump-to-console (focus) -----------------------------------------------
# Clicking a session on the light should take you to the terminal that needs
# you. This server deliberately does NOT run tmux itself, not even for sessions
# on its own host: it can only reach xero's tmux, never the MacBook's, so doing
# it here would mean two implementations of the same thing. Instead every host
# runs focus-agent.sh, which holds open an SSE connection to
# /api/focus-stream?host=<its own host> and executes the tmux commands locally.
# The server just routes, and one code path serves both machines.
#
# A request is held for at most this long. If the agent on that host is down,
# a click does nothing rather than queueing up a jump that yanks you somewhere
# unexpected minutes later. Acting on a stale request is worse than dropping
# it: the terminal moves at a moment you have no reason to expect it to.
FOCUS_REQUEST_TTL_SECONDS = 15

# A pane id is always %<digits>; a socket is always an absolute path. Both
# arrive over the network from another machine and end up as arguments to
# `tmux`, so they are validated on the way in and never trusted from the wire.
PANE_RE = re.compile(r"^%\d+$")

# A tmux client that reached its session over ssh is only half the journey: the
# pane lives here, but the window you look at it through is a terminal tab on
# another machine, and neither agent can see into the other's world. The one
# thing that identifies that tab uniquely is the ssh connection's source port -
# exactly one process on exactly one machine owns it. So the agent that handled
# the tmux half announces that connection, the server hands it to every other
# host, and only the machine that actually owns the port finds anything. No
# address-to-host mapping to maintain, and the wrong machine simply no-ops.
SSH_PEER_RE = re.compile(r"^[0-9a-fA-F.:]{3,45}:\d{1,5}$")

# host -> request dict, tagged by "kind": "tmux" carries tmux_socket/tmux_pane,
# "raise_ssh" carries source_port/peer. Only the newest per host is kept:
# focusing is a "take me there now" action, so a backlog is never what you want.
pending_focus: dict[str, dict] = {}

# host -> number of focus agents currently holding the SSE stream open. Used
# to refuse a jump outright when nothing is listening, rather than accepting
# it and letting the page flash success at a click that cannot possibly work.
# A control that lies about having worked is worse than one that says it
# didn't - you stop trusting the honest cases too.
focus_listeners: dict[str, int] = {}

# --- jump-to-console from the phone ------------------------------------------
# The iPhone can't run a focus agent, and no Claude runs on it, so its jump is
# the reverse of the desk one: the phone opens a new ssh connection to the host,
# and the host pulls the target instead of having it pushed. The page records
# the request here, opens Termius, and the saved Termius host's startup command
# (phone-attach.sh) claims it and attaches to that pane.
#
# It has to go through the server because Termius links can only open a host,
# not pass a command (checked 2026-09-17, see PROJECTS.md).
#
# Longer than a desk jump's TTL: between the tap and the claim there is an app
# switch, a Tailscale wake-up and an ssh handshake. It still expires, so a
# plain Termius connect an hour later doesn't land in a pane you asked for then.
PHONE_REQUEST_TTL_SECONDS = 60

# host -> {tmux_socket, tmux_pane, ts}. Newest per host wins, claimed once.
phone_requests: dict[str, dict] = {}


def parse_open_urls(raw: str) -> dict[str, str]:
    """`xero=ssh://me@xero,mac=ssh://me@mac` -> {host: url}.

    What opens Termius at the right saved host is not settled (an ssh:// link,
    or a Shortcut wrapping Termius's "Connect to a host" action), so it is
    config rather than code. A host with no URL still works: the page tells
    you to open it in Termius yourself.
    """
    urls = {}
    for part in raw.split(","):
        host, sep, url = part.strip().partition("=")
        if sep and host and url:
            urls[host.strip()] = url.strip()
    return urls


PHONE_OPEN_URLS = parse_open_urls(os.environ.get("CLAWLIGHT_PHONE_OPEN_URLS", ""))


MIME_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
}

lock = threading.Lock()
# session_id -> {foreground: active|waiting|shells, needs_input: bool,
#                background: int, host, ts}
#
# `foreground` tracks the main turn (UserPromptSubmit/Stop/Notification).
# `needs_input` answers the narrower question a push cares about: is this
# session blocked on a human right now? `Stop` fires at the end of every
# message, so it cannot mean that; only `Notification`/`PermissionRequest` do.
# The light reads `foreground` (both look red), the push reads `needs_input`.
# `background` counts running subagents/forked tasks (SubagentStart+TaskCreated
# increment, SubagentStop+TaskCompleted decrement) - these run independently of
# the main turn (e.g. a forked background agent), so Stop firing while one is
# still working must not read as "waiting", or the light lies about needing
# your input when Claude is still actually working.
sessions: dict[str, dict] = {}

# Sessions that were asking for input as of the last report, so notifications
# are EDGE-triggered on a session newly asking rather than fired on every hook
# event while it sits at a prompt. Per-session rather than one aggregate flag,
# so a second console asking while the first is still unanswered still alerts.
# Guarded by `lock` along with `sessions`.
last_needing: set[str] = set()
last_notify_ts = 0.0


# --- usage limits ------------------------------------------------------------
# How much of the 5-hour, 7-day and 7-day Fable limits is used, reported by report-usage.sh
# from the Claude Code status line (hooks don't carry it). Limits belong to an
# account, not a session or a host, so this is keyed by a hash of the account.
# account -> {"host": str, "windows": {name: {used_percentage, resets_at, at, first}}}
USAGE_WINDOWS = {"five_hour": 5 * 3600, "seven_day": 7 * 86400, "seven_day_fable": 7 * 86400}
# Two reports this close in reset time are describing the same window.
SAME_WINDOW_SECONDS = 120
# Forget an account this long after its last window reset (e.g. logged out).
USAGE_KEEP_SECONDS = 86400
usage: dict[str, dict] = {}


def merge_usage(account: str, host: str, at: float, first: bool, windows: dict):
    """Fold one session's view of the limits into the account's.

    Idle sessions keep re-reporting old numbers, so this can't be last-write-wins:
    a later window always replaces an earlier one, and within a window the newest
    observation wins. `first` means the session can't say how old its numbers are,
    so its `at` counts for nothing: it may only raise the figure, and is itself
    beaten by any higher one. Otherwise the figure may go down too, which is what
    a limit being reset early looks like. A window missing from a report is left
    alone.
    """
    now = time.time()
    at = min(at, now)
    with lock:
        entry = usage.setdefault(account, {"host": host, "windows": {}})
        for name, new in windows.items():
            old = entry["windows"].get(name)
            if old is not None:
                later = new["resets_at"] - old["resets_at"]
                if later < -SAME_WINDOW_SECONDS:
                    continue
                if later <= SAME_WINDOW_SECONDS:
                    if new["used_percentage"] == old["used_percentage"]:
                        continue
                    higher = new["used_percentage"] > old["used_percentage"]
                    newer = not first and at >= old["at"]
                    if not newer and not (higher and (first or old["first"])):
                        continue
            entry["windows"][name] = {**new, "at": at, "first": first}
            entry["host"] = host


def parse_usage(data: dict) -> dict:
    """Validate a usage report's windows. Raises ValueError on anything odd."""
    now = time.time()
    windows = {}
    for name, length in USAGE_WINDOWS.items():
        raw = data["windows"].get(name)
        if raw is None:
            continue
        used, resets_at = float(raw["used_percentage"]), float(raw["resets_at"])
        if not 0 <= used <= 1000 or not 0 < resets_at <= now + length + 3600:
            raise ValueError(name)
        windows[name] = {"used_percentage": used, "resets_at": int(resets_at)}
    if not windows:
        raise ValueError("no windows")
    return windows


def usage_locked() -> list[dict]:
    """Accounts with limits to show, most recently updated first. Holds `lock`.

    Reported values only, nothing derived from the clock: /api/events re-sends
    whenever the snapshot changes, so an age here would push every second.
    """
    cutoff = time.time() - USAGE_KEEP_SECONDS
    for account in [a for a, e in usage.items()
                    if all(w["resets_at"] < cutoff for w in e["windows"].values())]:
        del usage[account]
    entries = [{"host": e["host"], "windows": dict(e["windows"])} for e in usage.values()]
    return sorted(entries, key=lambda e: -max(w["at"] for w in e["windows"].values()))


def prune_locked():
    now = time.time()
    stale = [sid for sid, s in sessions.items() if now - s["ts"] > STALE_AFTER_SECONDS]
    for sid in stale:
        del sessions[sid]


def push_notification(labels: list[str]):
    """Best-effort ntfy push. Runs on its own thread; never raises into a hook."""
    body = ", ".join(labels) if labels else "a session"
    req = urllib.request.Request(
        NTFY_URL,
        data=body.encode(),
        method="POST",
        headers={
            "Authorization": f"Bearer {NTFY_TOKEN}",
            "Title": "Claude needs you",
            "Tags": "bell",
            "Priority": "4",
            **({"Click": NTFY_CLICK_URL} if NTFY_CLICK_URL else {}),
        },
    )
    try:
        urllib.request.urlopen(req, timeout=5).close()
    except (urllib.error.URLError, OSError):
        pass  # same contract as set-status.sh: a push must never break a turn


def needing_input_locked() -> dict[str, str]:
    """session id -> label, for every session the light is red for and blocked on you.

    Caller must hold `lock`. Both halves matter: `needs_input` rules out `Stop`
    (which fires at the end of every message, hence a push per message), and
    effective_state() rules out a session whose light is green because
    background work is still running.
    """
    return {
        sid: f"{entry['host']}/{label_for(entry, sid)}"
        for sid, entry in sessions.items()
        if entry["needs_input"] and effective_state(entry) == "waiting"
    }


def schedule(delay: float, fn):
    """Run fn after `delay` seconds. Seam for the tests, which run it inline."""
    threading.Timer(delay, fn).start()


def maybe_notify_locked():
    """Arm a delayed push for any session that just started asking. Holds `lock`."""
    global last_needing

    needing = needing_input_locked()
    new = set(needing) - last_needing
    last_needing = set(needing)

    if not NTFY_TOKEN or not new:
        return
    schedule(NOTIFY_DELAY_SECONDS, lambda: confirm_and_push(new))


def confirm_and_push(session_ids: set[str]):
    """Push those sessions, if they are still waiting on you once the delay is up."""
    global last_notify_ts

    with lock:
        prune_locked()
        needing = needing_input_locked()
        labels = [needing[sid] for sid in session_ids if sid in needing]
        if not labels:
            return  # answered, or the light went green again - stay quiet
        now = time.time()
        if now - last_notify_ts < NOTIFY_COOLDOWN_SECONDS:
            return
        last_notify_ts = now
    push_notification(labels)  # network call: never under the lock


def valid_tmux(tmux_socket: str, tmux_pane: str) -> bool:
    """Are these usable as `tmux -S <socket> ... -t <pane>` arguments?

    Both come off the wire from another machine, so anything not matching the
    shapes tmux actually produces is dropped rather than passed to the agent.
    """
    return bool(
        PANE_RE.match(tmux_pane)
        and tmux_socket.startswith("/")
        and "\n" not in tmux_socket
        and "\x00" not in tmux_socket
        and len(tmux_socket) < 256
    )


def report(session_id: str, host: str, state: str, cwd: str = "",
           tmux_socket: str = "", tmux_pane: str = "", tmux_session: str = ""):
    with lock:
        prune_locked()
        if state == "end":
            sessions.pop(session_id, None)
            maybe_notify_locked()
            return

        entry = sessions.get(session_id)
        if entry is None:
            entry = {"foreground": "active", "needs_input": False, "background": 0,
                     "host": host, "cwd": "", "tmux_socket": "", "tmux_pane": "",
                     "tmux_session": "", "ts": 0.0}
            sessions[session_id] = entry

        entry["host"] = host
        entry["ts"] = time.time()
        if cwd:  # not every hook event necessarily carries cwd - don't clobber a known value with blank
            entry["cwd"] = cwd
        # Same rule as cwd, plus: a session outside tmux reports these blank
        # forever, which is exactly how it ends up shown as unreachable.
        if valid_tmux(tmux_socket, tmux_pane):
            entry["tmux_socket"] = tmux_socket
            entry["tmux_pane"] = tmux_pane
        # Display only, so it just needs to be short and printable.
        tmux_session = "".join(c for c in tmux_session if c.isprintable())[:40].strip()
        if tmux_session:
            entry["tmux_session"] = tmux_session

        if state in FOREGROUND_STATES:
            # `input_needed` is a red light exactly like `waiting`; what it adds
            # is the push. Anything meaning work resumed - a prompt sent, a
            # permission answered, both of which report `active` - clears it.
            entry["foreground"] = "waiting" if state == "input_needed" else state
            if state == "input_needed":
                entry["needs_input"] = True
            elif state == "active":
                entry["needs_input"] = False
        elif state == "task_start":
            entry["background"] += 1
        elif state == "task_end":
            entry["background"] = max(0, entry["background"] - 1)

        maybe_notify_locked()


def effective_state(entry: dict) -> str:
    if entry["background"] > 0:
        return "active"
    return entry["foreground"]


def label_for(entry: dict, session_id: str) -> str:
    # Prefer the session's project directory (last path segment of cwd) to
    # identify which console this is - falls back to a short session id when
    # a hook event didn't carry cwd (e.g. it fired before the first one that does).
    if entry["cwd"]:
        return entry["cwd"].rstrip("/").rsplit("/", 1)[-1] or entry["cwd"]
    return session_id[:8]


def snapshot() -> dict:
    with lock:
        prune_locked()
        items = list(sessions.items())
        limits = usage_locked()

    states = [effective_state(s) for _, s in items]

    # Most urgent first. `shells` sits below `active` because it asks less of
    # you: both mean "not you", but active is Claude thinking right now.
    if "waiting" in states:
        agg = "waiting"
    elif "active" in states:
        agg = "active"
    elif "shells" in states:
        agg = "shells"
    else:
        agg = "idle"

    return {
        "state": agg,
        "usage": limits,
        "sessions": [
            {
                "id": sid,
                "host": s["host"],
                "state": st,
                "label": label_for(s, sid),
                # The tmux session name, blank outside tmux or from a host
                # whose set-status.sh predates reporting it.
                "session": s.get("tmux_session", ""),
                # False for a session started outside tmux - the page shows it
                # as unreachable rather than offering a jump that can't work.
                "reachable": bool(s.get("tmux_pane")),
            }
            for (sid, s), st in zip(items, states)
        ],
    }


def request_focus(session_id: str) -> tuple[bool, str]:
    """Queue a jump-to-console request for whichever host owns this session.

    Returns (ok, reason). The work itself happens on that host's focus agent -
    see the FOCUS_REQUEST_TTL_SECONDS comment for why this doesn't block on it.
    """
    with lock:
        prune_locked()
        entry = sessions.get(session_id)
        if entry is None:
            return False, "no such session"
        if not entry.get("tmux_pane"):
            return False, "session is not running under tmux"
        if not focus_listeners.get(entry["host"]):
            return False, f"no focus agent running on {entry['host']}"
        pending_focus[entry["host"]] = {
            "kind": "tmux",
            "tmux_socket": entry["tmux_socket"],
            "tmux_pane": entry["tmux_pane"],
            "ts": time.time(),
        }
    return True, "queued"


def request_raise_ssh(source_port: int, peer: str, from_host: str) -> int:
    """Ask every other host to surface the terminal tab owning this ssh link.

    Broadcast rather than addressed, because the announcing host knows the
    connection but not which clawlight host label sits at the other end of it.
    Only the machine that actually holds that source port will match, so the
    others cost nothing.
    """
    with lock:
        targets = [h for h in focus_listeners if h != from_host]
        for host in targets:
            pending_focus[host] = {
                "kind": "raise_ssh",
                "source_port": source_port,
                "peer": peer,
                "ts": time.time(),
            }
    return len(targets)


def take_focus(host: str) -> dict | None:
    """Pop this host's pending focus request, if there is a fresh one."""
    with lock:
        req = pending_focus.pop(host, None)
    if req is None or time.time() - req["ts"] > FOCUS_REQUEST_TTL_SECONDS:
        return None
    return {k: v for k, v in req.items() if k != "ts"}


def request_phone_jump(session_id: str) -> dict:
    """Record that the phone wants this session's pane, for phone-attach.sh.

    Unlike request_focus() this can't check that anything will collect it -
    the collector is an ssh connection that doesn't exist yet.
    """
    with lock:
        prune_locked()
        entry = sessions.get(session_id)
        if entry is None:
            return {"ok": False, "reason": "no such session"}
        if not entry.get("tmux_pane"):
            return {"ok": False, "reason": "session is not running under tmux"}
        host = entry["host"]
        phone_requests[host] = {
            "tmux_socket": entry["tmux_socket"],
            "tmux_pane": entry["tmux_pane"],
            "ts": time.time(),
        }
    return {"ok": True, "host": host, "open_url": PHONE_OPEN_URLS.get(host, "")}


def claim_phone_jump(host: str) -> dict | None:
    """Pop this host's phone request, if there is a fresh one."""
    with lock:
        req = phone_requests.pop(host, None)
    if req is None or time.time() - req["ts"] > PHONE_REQUEST_TTL_SECONDS:
        return None
    return {"tmux_socket": req["tmux_socket"], "tmux_pane": req["tmux_pane"]}


def start_mqtt():
    """Connect to Mosquitto in the background. Never fatal - the web UI is the
    primary interface and must keep working with the broker down."""
    global mqtt_client
    if not MQTT_PASSWORD:
        print("MQTT publishing disabled (no MQTT_PASSWORD set)")
        return

    import paho.mqtt.client as mqtt

    def on_connect(client, userdata, flags, reason_code, properties):
        global last_published, last_summary
        print(f"mqtt connected: {reason_code}")
        client.publish(HA_DISCOVERY_TOPIC, json.dumps(HA_DISCOVERY), retain=True)
        client.publish(MQTT_AVAILABILITY_TOPIC, "online", retain=True)
        last_published = last_summary = None  # force a republish of the current state

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="clawlight-server")
    client.username_pw_set(MQTT_USERNAME, MQTT_PASSWORD)
    client.will_set(MQTT_AVAILABILITY_TOPIC, "offline", retain=True)
    client.on_connect = on_connect
    client.connect_async(MQTT_HOST, MQTT_PORT, keepalive=30)
    client.loop_start()  # background thread - a hook POST must never wait on the broker
    mqtt_client = client


def session_name(s: dict) -> str:
    # Same naming as the Pi's clock screen: directory, plus the tmux session
    # when there is one, so the car and the wall read alike.
    return f"{s['label']}:{s['session']}" if s["session"] else s["label"]


def summary(snap: dict) -> dict:
    agg = snap["state"]
    sessions = [
        {"name": session_name(s), "host": s["host"], "state": s["state"]}
        for s in snap["sessions"]
    ]
    if agg in SUMMARY_PREFIX:
        # Only the sessions in the aggregate's own state are named: when one
        # needs you, that is the one to see, not the ones working fine.
        names = sorted(s["name"] for s in sessions if s["state"] == agg)
        text = f"{SUMMARY_PREFIX[agg]}: {', '.join(names)}"
    else:
        text = "Idle" if sessions else "No sessions"
    return {"text": text[:255], "state": agg, "sessions": sessions}


def publish_state_loop():
    """Publish the aggregate whenever it changes.

    Polls snapshot() rather than hooking report(), because the aggregate can
    also change with no report at all - a force-closed terminal's session only
    disappears when prune_locked() ages it out. Polling catches both causes
    through one code path, and keeps MQTT work off the request threads.
    """
    global last_published, last_summary
    while True:
        try:
            snap = snapshot()
            state = snap["state"]
            if state != last_published and mqtt_client is not None:
                mqtt_client.publish(MQTT_STATE_TOPIC, state, retain=True)
                last_published = state
            summary_json = json.dumps(summary(snap))
            if summary_json != last_summary and mqtt_client is not None:
                mqtt_client.publish(MQTT_SUMMARY_TOPIC, summary_json, retain=True)
                last_summary = summary_json
        except OSError as exc:
            print(f"mqtt publish failed: {exc}")  # transient; the loop retries
        time.sleep(1)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass  # keep the systemd journal quiet; status is low-value log noise

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if not path.startswith(PREFIX):
            self.send_error(404)
            return
        path = path[len(PREFIX):] or "/"

        if path == "/api/status":
            self._send_json(snapshot())
        elif path == "/api/events":
            self._stream_events()
        elif path == "/api/focus-stream":
            host = parse_qs(urlparse(self.path).query).get("host", [""])[0]
            if not host:
                self.send_error(400)
                return
            self._stream_focus(host)
        else:
            self._send_static(path)

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == f"{PREFIX}/api/focus":
            self._handle_focus()
            return
        if path == f"{PREFIX}/api/raise-ssh":
            self._handle_raise_ssh()
            return
        if path == f"{PREFIX}/api/phone-jump":
            self._handle_phone_jump()
            return
        if path == f"{PREFIX}/api/phone-claim":
            self._handle_phone_claim()
            return
        if path == f"{PREFIX}/api/usage":
            self._handle_usage()
            return
        if path != f"{PREFIX}/api/report":
            self.send_error(404)
            return

        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            session_id = str(data["session_id"])
            host = str(data.get("host", "unknown"))
            state = str(data["state"])
            cwd = str(data.get("cwd", ""))
            tmux_socket = str(data.get("tmux_socket", ""))
            tmux_pane = str(data.get("tmux_pane", ""))
            tmux_session = str(data.get("tmux_session", ""))
        except (KeyError, ValueError, json.JSONDecodeError):
            self.send_error(400)
            return

        if state != "end" and state not in FOREGROUND_STATES and state not in BACKGROUND_STATES:
            self.send_error(400)
            return

        report(session_id, host, state, cwd, tmux_socket, tmux_pane, tmux_session)
        self._send_json({"ok": True})

    def _handle_usage(self):
        """Posted by report-usage.sh from the status line."""
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            windows = parse_usage(data)
            at = float(data["at"])
            account = str(data.get("account", ""))[:16]
            host = str(data.get("host", "unknown"))[:40]
            first = bool(data.get("first", True))
        except (KeyError, ValueError, TypeError, AttributeError):
            self.send_error(400)
            return
        merge_usage(account, host, at, first, windows)
        self._send_json({"ok": True})

    def _handle_focus(self):
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            session_id = str(data["session_id"])
        except (KeyError, ValueError, json.JSONDecodeError):
            self.send_error(400)
            return
        ok, reason = request_focus(session_id)
        self._send_json({"ok": ok, "reason": reason})

    def _handle_phone_jump(self):
        """Posted by the page on a phone, before it opens Termius."""
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            session_id = str(data["session_id"])
        except (KeyError, ValueError, json.JSONDecodeError):
            self.send_error(400)
            return
        self._send_json(request_phone_jump(session_id))

    def _handle_phone_claim(self):
        """Posted by phone-attach.sh on the host the phone just ssh'd into.

        A POST even though it mostly reads, because it consumes the request.
        """
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            host = str(data["host"])
        except (KeyError, ValueError, json.JSONDecodeError):
            self.send_error(400)
            return
        req = claim_phone_jump(host)
        self._send_json({"ok": req is not None, **(req or {})})

    def _handle_raise_ssh(self):
        """Posted by a focus agent after it handled the tmux half of a jump."""
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
            source_port = int(data["source_port"])
            peer = str(data["peer"])
            from_host = str(data.get("from_host", ""))
        except (KeyError, ValueError, TypeError, json.JSONDecodeError):
            self.send_error(400)
            return
        # Both become arguments to lsof/awk on whichever machine picks this up.
        if not (0 < source_port < 65536) or not SSH_PEER_RE.match(peer):
            self.send_error(400)
            return
        sent = request_raise_ssh(source_port, peer, from_host)
        self._send_json({"ok": True, "hosts": sent})

    def _send_json(self, data: dict):
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_static(self, path: str):
        if path == "/":
            path = "/index.html"
        file_path = (WEB_DIR / path.lstrip("/")).resolve()
        if WEB_DIR not in file_path.parents or not file_path.is_file():
            self.send_error(404)
            return
        body = file_path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", MIME_TYPES.get(file_path.suffix, "application/octet-stream"))
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _stream_events(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "keep-alive")
        self.end_headers()

        last_sent = None
        last_keepalive = time.time()
        try:
            while True:
                payload = json.dumps(snapshot())
                if payload != last_sent:
                    self.wfile.write(f"data: {payload}\n\n".encode())
                    self.wfile.flush()
                    last_sent = payload
                    last_keepalive = time.time()
                elif time.time() - last_keepalive > 15:
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
                    last_keepalive = time.time()
                time.sleep(1)
        except (BrokenPipeError, ConnectionResetError):
            pass


    def _stream_focus(self, host: str):
        """SSE of focus requests for one host, consumed by its focus-agent.sh.

        Polled rather than event-driven: one small loop is easier to reason
        about than waking condition variables from request threads, and the
        cost is a quarter-second of latency on a human keypress.
        """
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "keep-alive")
        self.end_headers()

        with lock:
            focus_listeners[host] = focus_listeners.get(host, 0) + 1

        last_keepalive = time.time()
        try:
            while True:
                req = take_focus(host)
                if req is not None:
                    self.wfile.write(f"data: {json.dumps(req)}\n\n".encode())
                    self.wfile.flush()
                    last_keepalive = time.time()
                elif time.time() - last_keepalive > 10:
                    # Also how the agent notices a dead connection: this is a
                    # steady ~1.3 bytes/sec, and the agent's curl aborts below
                    # 1 byte/sec, so a silently dropped link reconnects instead
                    # of sitting there looking connected forever.
                    self.wfile.write(b": keepalive\n\n")
                    self.wfile.flush()
                    last_keepalive = time.time()
                time.sleep(0.25)
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            with lock:
                focus_listeners[host] = max(0, focus_listeners.get(host, 0) - 1)
                if not focus_listeners[host]:
                    del focus_listeners[host]
                    # Whatever was queued for this host can no longer be
                    # delivered, and holding it would mean the next agent to
                    # connect gets yanked somewhere the user asked for long ago.
                    pending_focus.pop(host, None)


if __name__ == "__main__":
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    start_mqtt()
    threading.Thread(target=publish_state_loop, daemon=True).start()
    print(f"clawlight server on {HOST}:{PORT}{PREFIX}")
    server.serve_forever()
