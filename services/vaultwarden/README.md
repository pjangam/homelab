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

- **`DOMAIN` is still `https://xero.<tailnet>`** - `/api/config` hands clients
  that base for API, identity and notifications, so a client set to `vault.`
  still calls `xero.` for some requests until `DOMAIN` moves.
- **The old "never move it" reason no longer holds:** it was that changing
  `DOMAIN` invalidates WebAuthn/passkey 2FA, but no two-step login is set up
  (checked 2026-11-30). Passkeys stored *in* the vault for other sites do not
  depend on this hostname. Add 2FA only after the move, so it binds the final
  name.

## Signups


Signups are currently **disabled** (`SIGNUPS_ALLOWED: "false"` in `docker-compose.yml`). To allow a new account, temporarily set it to `"true"`, run `sudo docker compose up -d vaultwarden`, create the account, then set it back to `"false"`.
