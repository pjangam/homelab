# Vaultwarden

The password manager, and the store every other secret in this repo points at
("check Vaultwarden" in a setup doc means here). It is a container defined in
`docker-compose.yml` with no config file of its own - its settings are the
environment there, and its data is the gitignored `vw-data/` at the repo root,
backed up encrypted by
[`projects/certs-backup/backup_vaultwarden.sh`](../../projects/certs-backup/README.md).

Served at `https://xero.<tailnet>/` (the Caddyfile's catch-all handle) and,
since 2026-11-30, also at **`https://vault.<tailnet>/`** (the `vault-tailscale`
sidecar, own auto-renewing cert). Moving to the new name in phases:
[`tracker/vaultwarden-own-hostname.md`](../../tracker/vaultwarden-own-hostname.md).

- **`DOMAIN` is `https://vault.<tailnet>` since 2026-11-30** - `/api/config`
  hands clients that base for API, identity and notifications. Clients still
  set to the old name keep working through it until phase 3.
- **Who still uses the old name:** `services/vaultwarden/old_host_usage.py`
  (device, Bitwarden client, request count, last use). Caddy logs only the
  old name's Vaultwarden requests to `/data/vault-old-host.log` in the `caddy`
  container (access tokens stripped, auth headers redacted). Timer
  `job-vault-old-host-usage` runs it daily at 09:00 with `--notify`: one ntfy
  push once no client has used the old name for 7 days. Latest report:
  `tail -20 vault-old-host-usage.log` (repo root). Requests from xero
  itself are shown as "xero (tests)" and do not count. Not covered: the LAN's
  plain `http://192.168.1.123:8080`, which skips Caddy.
- **The old "never move it" reason no longer holds:** it was that changing
  `DOMAIN` invalidates WebAuthn/passkey 2FA, but no two-step login is set up
  (checked 2026-11-30). Passkeys stored *in* the vault for other sites do not
  depend on this hostname. Add 2FA only after the move, so it binds the final
  name.

## Signups


Signups are currently **disabled** (`SIGNUPS_ALLOWED: "false"` in `docker-compose.yml`). To allow a new account, temporarily set it to `"true"`, run `sudo docker compose up -d vaultwarden`, create the account, then set it back to `"false"`.
