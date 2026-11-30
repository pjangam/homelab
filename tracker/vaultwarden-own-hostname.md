# Vaultwarden on its own hostname (vault.<tailnet>)
**Status:** Active
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening left (DOMAIN switch, re-point clients, retire the old name)

#### Open items
- [ ] **Claude:** phase 2a - switch `DOMAIN` to `https://vault.<tailnet>` (fresh backup first; both names keep serving)
- [ ] **Pramod:** phase 2b - re-point each Bitwarden client to `https://vault.<tailnet>`: iOS app, browser extensions, Mac desktop app, CLI; tell Claude when all are done
- [ ] **Claude:** phase 3 - once every client is moved: remove Caddy's catch-all, make the root of `xero.<tailnet>` the endpoints page, update `endpoints.toml`, READMEs and the certs-backup notes
- [ ] **Pramod:** after phase 3, turn on two-step login in Vaultwarden (none today), so it binds the final hostname

**Why:** Vaultwarden takes the root of `xero.<tailnet>` (Caddy's catch-all), so everything else there needs a path, and `http://192.168.1.123/endpoints` vs `https://xero.<tailnet>/` = Vaultwarden felt backwards (user, 2026-11-29). Moving it in place was a risk, so: add a new name first, retire the old one later (user, 2026-11-30).
**State:** phase 1 done 2026-11-30 - both names serve the same Vaultwarden; `DOMAIN` is still the old name.

#### Plan
| Phase | What | Risk |
|---|---|---|
| 1. Add `vault.<tailnet>` | `vault-tailscale` sidecar (`services/tailscale/vault/`), own auto-renewing cert, proxies `vaultwarden:80` | none - old URL untouched |
| 2a. Move `DOMAIN` | `DOMAIN: https://vault.${TAILNET_SUFFIX}` in `docker-compose.yml`, recreate `vaultwarden` | low - both names still serve; the old-name web vault may stop logging in (it then calls the new name cross-origin), apps are unaffected |
| 2b. Re-point clients | server URL in each app / extension, one at a time | low - unmoved clients keep working on the old name |
| 3. Retire the old name | drop the catch-all; root of `xero.<tailnet>` -> endpoints page | only after 2b is complete |

- **Clients the database lists (2026-11-30):** 9 device records - iOS app, 3 browser extensions, Mac desktop app, a CLI, 3 web-vault sessions.
- **Why the order is 2a then 2b:** `/api/config` returns `DOMAIN` as the base URL for API, identity and notifications, so clients follow it; with `DOMAIN` on the new name a not-yet-moved client still works through the old one.
- **The old reason for never moving it** (WebAuthn/passkey 2FA tied to the hostname) does not apply: no 2FA is set up.

#### Log
- 2026-11-30: **phase 1 done.** Fresh encrypted backup first (`vaultwarden_20261130_130821.tar.gz.gpg`, Dropbox). Sidecar `vault-tailscale` (key `TS_AUTHKEY_VAULT` in `.env`, added by the user; untagged like `ha`/`photos`), tailnet IP `100.94.252.13`. Checked on `https://vault.<tailnet>`: `/`, `/alive`, `/api/config` 200, cert `CN=vault.<tailnet>` to 2027-02-28, websocket upgrade 101; old URL still 200. Found that `/api/config` still advertises the old name (DOMAIN), which set the phase 2 order.
