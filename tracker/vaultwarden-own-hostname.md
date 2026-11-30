# Vaultwarden on its own hostname (vault.<tailnet>)
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening left (re-point clients, retire the old name)

#### Open items
- [ ] **Pramod:** phase 2b - re-point each Bitwarden client to `https://vault.<tailnet>` as each device gets used (iOS app, browser extensions, Mac desktop app, CLI)
- [ ] **Claude:** phase 3 - when `job-vault-old-host-usage` pushes "old name quiet" (no client for 7 days; `services/vaultwarden/old_host_usage.py` shows who is left): remove Caddy's catch-all, make the root of `xero.<tailnet>` the endpoints page, update `endpoints.toml`, READMEs and the certs-backup notes
- [ ] **Pramod:** after phase 3, turn on two-step login in Vaultwarden (none today), so it binds the final hostname

**Why:** Vaultwarden takes the root of `xero.<tailnet>` (Caddy's catch-all), so everything else there needs a path, and `http://192.168.1.123/endpoints` vs `https://xero.<tailnet>/` = Vaultwarden felt backwards (user, 2026-11-29). Moving it in place was a risk, so: add a new name first, retire the old one later (user, 2026-11-30).
**State:** phases 1 and 2a done 2026-11-30 - both names serve the same Vaultwarden, `DOMAIN` is the new name, and a daily job watches who still uses the old one.

#### Plan
| Phase | What | Risk |
|---|---|---|
| 1. Add `vault.<tailnet>` | `vault-tailscale` sidecar (`services/tailscale/vault/`), own auto-renewing cert, proxies `vaultwarden:80` | none - old URL untouched |
| 2a. Move `DOMAIN` | `DOMAIN: https://vault.${TAILNET_SUFFIX}` in `docker-compose.yml`, recreate `vaultwarden` | low - both names still serve; the old-name web vault may stop logging in (it then calls the new name cross-origin), apps are unaffected |
| 2b. Re-point clients | server URL in each app / extension, one at a time | low - unmoved clients keep working on the old name |
| 3. Retire the old name | drop the catch-all; root of `xero.<tailnet>` -> endpoints page | only after 2b is complete |

- **Who is left on the old name:** nothing to run - the daily 09:00 job writes the report; read the latest with `tail -20 vault-old-host-usage.log` (repo root, on xero), or run `services/vaultwarden/old_host_usage.py` for a fresh one. An ntfy push "Vaultwarden old name quiet" means 7 days with no client: time for phase 3.
- **Clients the database lists (2026-11-30):** 9 device records - iOS app, 3 browser extensions, Mac desktop app, a CLI, 3 web-vault sessions.
- **Why the order is 2a then 2b:** `/api/config` returns `DOMAIN` as the base URL for API, identity and notifications, so clients follow it; with `DOMAIN` on the new name a not-yet-moved client still works through the old one.
- **The old reason for never moving it** (WebAuthn/passkey 2FA tied to the hostname) does not apply: no 2FA is set up.

#### Log
- 2026-11-30: **phase 2a done** after the user logged in on the new name. `DOMAIN` -> `https://vault.${TAILNET_SUFFIX}`, vaultwarden recreated: `/api/config` now advertises the new name; `/alive` 200 and websocket 101 on both names. **Usage watcher** (user's idea: retire the old name after ~7 quiet days rather than waiting for a full client list): Caddy logs only the old name's Vaultwarden requests (`log_skip` on every other handle, `access_token` query deleted - checked with a fake token), `services/vaultwarden/old_host_usage.py` lists device/client/last use, daily timer `job-vault-old-host-usage` 09:00 pushes ntfy once quiet for 7 days. First run: only xero's own test requests.
- 2026-11-30: **phase 1 done.** Fresh encrypted backup first (`vaultwarden_20261130_130821.tar.gz.gpg`, Dropbox). Sidecar `vault-tailscale` (key `TS_AUTHKEY_VAULT` in `.env`, added by the user; untagged like `ha`/`photos`), tailnet IP `100.94.252.13`. Checked on `https://vault.<tailnet>`: `/`, `/alive`, `/api/config` 200, cert `CN=vault.<tailnet>` to 2027-02-28, websocket upgrade 101; old URL still 200. Found that `/api/config` still advertises the old name (DOMAIN), which set the phase 2 order.
