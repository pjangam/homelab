# Vaultwarden on its own hostname (vault.<tailnet>)
**Status:** Done
**Priority:** P3
**Cost:** ₹0
**Effort:** done

**Why:** Vaultwarden takes the root of `xero.<tailnet>` (Caddy's catch-all), so everything else there needs a path, and `http://192.168.1.123/endpoints` vs `https://xero.<tailnet>/` = Vaultwarden felt backwards (user, 2026-11-29). Moving it in place was a risk, so: add a new name first, retire the old one later (user, 2026-11-30).
**Outcome:** old name retired 2026-12-29 - Vaultwarden is only at `https://vault.<tailnet>`; the root of `xero.<tailnet>` opens the endpoints page. Two-step login (authenticator app) is on.

#### Plan
| Phase | What | Risk |
|---|---|---|
| 1. Add `vault.<tailnet>` | `vault-tailscale` sidecar (`services/tailscale/vault/`), own auto-renewing cert, proxies `vaultwarden:80` | none - old URL untouched |
| 2a. Move `DOMAIN` | `DOMAIN: https://vault.${TAILNET_SUFFIX}` in `docker-compose.yml`, recreate `vaultwarden` | low - both names still serve; the old-name web vault may stop logging in (it then calls the new name cross-origin), apps are unaffected |
| 2b. Re-point clients | server URL in each app / extension, one at a time | low - unmoved clients keep working on the old name |
| 3. Retire the old name | drop the catch-all; root of `xero.<tailnet>` -> endpoints page | only after 2b is complete |

- **Clients the database lists (2026-11-30):** 9 device records - iOS app, 3 browser extensions, Mac desktop app, a CLI, 3 web-vault sessions.
- **Why the order is 2a then 2b:** `/api/config` returns `DOMAIN` as the base URL for API, identity and notifications, so clients follow it; with `DOMAIN` on the new name a not-yet-moved client still works through the old one.
- **The old reason for never moving it** (WebAuthn/passkey 2FA tied to the hostname) did not apply: no 2FA was set up until after the move.

#### Log
- 2026-12-29: two-step login turned on (user; authenticator app, checked in the database). Project done. xero's `bw` CLI is still set to the old name; nothing scheduled uses it, so the fix is a note in `services/vaultwarden/README.md`, not a task.
- 2026-12-29: **phase 3 done, old name retired** (user asked, without the 7 quiet days). Last client on it was the iPhone app; it logged in on the new name at 13:34, last old-name request 13:32. Caddy's catch-all to Vaultwarden removed (root redirects to `/endpoints/`, other unmatched paths 404), and the usage log, `old_host_usage.py` and its daily job deleted. Docs, `endpoints.toml` and `new_machine_setup.sh` name the new URL.
- 2026-11-30: **phase 2a done** after the user logged in on the new name. `DOMAIN` -> `https://vault.${TAILNET_SUFFIX}`, vaultwarden recreated: `/api/config` now advertises the new name; `/alive` 200 and websocket 101 on both names. **Usage watcher** (user's idea: retire the old name after ~7 quiet days rather than waiting for a full client list): Caddy logs only the old name's Vaultwarden requests (`log_skip` on every other handle, `access_token` query deleted - checked with a fake token), `services/vaultwarden/old_host_usage.py` lists device/client/last use, daily timer `job-vault-old-host-usage` 09:00 pushes ntfy once quiet for 7 days. First run: only xero's own test requests.
- 2026-11-30: **phase 1 done.** Fresh encrypted backup first (`vaultwarden_20261130_130821.tar.gz.gpg`, Dropbox). Sidecar `vault-tailscale` (key `TS_AUTHKEY_VAULT` in `.env`, added by the user; untagged like `ha`/`photos`), tailnet IP `100.94.252.13`. Checked on `https://vault.<tailnet>`: `/`, `/alive`, `/api/config` 200, cert `CN=vault.<tailnet>` to 2027-02-28, websocket upgrade 101; old URL still 200. Found that `/api/config` still advertises the old name (DOMAIN), which set the phase 2 order.
