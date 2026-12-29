# Clawlight: review what a message can do, then decide on sender tokens
**Status:** Backlog
**Priority:** P2
**Cost:** ₹0
**Effort:** ~2 evenings (4-6h); ~1 weekend more (6-10h) only if tokens are wanted

#### Open items
- [ ] **Claude, when picked up:** list what each POST endpoint can make xero or a Mac do, from the code and a separate test copy; the result decides the rest
- [ ] **Together, after that:** decide: accept as is, or fix and require a token per sender

**Why:** user, 2026-12-29: "add this to backlog for now. let's fix this later". Clawlight takes messages without a login, runs under the user's own account on xero, and agents on the Macs act on what it sends. A routine hardening review should confirm how far a message can reach.
**State:** postponed on purpose, not blocked. Only the two checks below are done; nothing in clawlight was changed. P2 rather than P3 because of the account it runs under.

#### What is in place
- **No login, on purpose:** the server listens on the LAN and the tailnet, because the Macs report over the LAN when Tailscale is down ([README](../clawlight/README.md#reporting-over-the-lan-when-tailscale-is-down), [`server-url.sh`](../clawlight/server-url.sh)). Tailnet-only is therefore not wanted.
- **The server never runs tmux itself:** it only passes requests on; each machine's [`focus-agent.sh`](../clawlight/focus-agent.sh) switches the window or pane.

| Checked 2026-12-29 | Result |
|---|---|
| File requests outside the web folder | 404 |
| Incoming tmux details | go through `valid_tmux()` in [`server.py`](../clawlight/server.py); the agent checks their shape again |

#### To review
| Area | Question |
|---|---|
| Each POST endpoint: `report`, `alive`, `focus`, `phone-jump`, `phone-claim`, `raise-ssh` | What is the most it can make xero, a Mac or the phone do? |
| Text from a message | Can any of it reach a shell or be run as a command? Follow it through the server, `focus-agent.sh`, `phone-attach.sh` and the [menu bar app](../clawlight/menubar/README.md) |
| Text shown to people | Is it always plain text on the page, in the menu bar and in notifications? |
| Limits | Request size, number of sessions, open streams, notifications |
| Requests from a web page | What happens if a page open in a browser at home sends one? |
| What can be read | Which folder, project and session names do the status page and API show, and to whom? |

- **Method:** read the code, then test a separate copy on another port with its own state file, no notification token, no MQTT and a throwaway tmux server. **Never the live one:** it moves real windows, lights and notifications.
- **Starting point:** `scripts/clawlight/test_clawlight_focus.py` already covers malformed tmux details. Keep new checks as tests beside it.

#### Decision after the review
| If a message can... | Then |
|---|---|
| only show a wrong status or switch a window | accept as is, write down why, close this |
| do anything more | fix that first, then require a token per sender |

#### If tokens are wanted
**Feasible:** every sender is our own script or page. All of these need it:

| Sender | Change |
|---|---|
| Claude Code hooks on the Macs and xero (`set-status.sh`) | header on its `curl` |
| Focus agents (`focus-agent.sh`) | header on the stream, `alive` and `raise-ssh` |
| Phone (`phone-attach.sh`) | header on `phone-claim` |
| Status page, on phone and desktop | its clicks send `focus` and `phone-jump`, so it needs a sign-in or cookie |

- **Check it in `server.py`, not Caddy:** LAN reports do not pass through Caddy.
- **The page's live updates cannot carry a token header:** the browser's [`EventSource`](https://developer.mozilla.org/en-US/docs/Web/API/EventSource/EventSource) has no option for one. Use a cookie, or leave reading open and protect only sending.
- **LAN reports are plain HTTP,** so a token would travel unencrypted at home. Decide whether that is acceptable.
- **Readers also need a decision:** the Pi clock, the WLED mirror and the menu bar app read the status API.
- **A missing token fails silently:** `set-status.sh` hides errors so it cannot break a turn. Accept both old and new senders while rolling out, and log refusals.
- **An unset token must refuse everyone.** Never put one in git.

#### Rejected
- **Tailnet-only:** the Macs' reports would stop whenever Tailscale does.
- **Tokens first, review later:** a token limits who can send, not what a message can do.
- **Ready-made replacement:** the official `clawlight-cli` is local-only, see [`clawlight.md`](clawlight.md).

#### Related
- [`clawlight.md`](clawlight.md): the project itself.
- [`clawlight-iphone-console.md`](clawlight-iphone-console.md): the phone jump covered by this review.
- [`claude-usage-sender-check.md`](claude-usage-sender-check.md): the same token-per-Mac idea. If both go ahead, store the tokens on the Macs the same way.

**Cost detail:** ₹0, code and settings only; nothing to buy.

**Effort detail (estimate):**
| Phase | Hours |
|---|---|
| Read the code, list what each endpoint can do | 1.5-2h |
| Test copy and checks | 2-3h |
| Write up and decide | 0.5-1h |
| Only if wanted: tokens in the server, scripts and page | 4-6h |
| Only if wanted: roll out to each Mac, xero and the phone | 2-4h |
- **Will overrun:** the rollout; it needs every device at hand.

#### Log
- 2026-12-29: recorded and postponed by the user.
