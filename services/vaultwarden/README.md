# Vaultwarden

The password manager, and the store every other secret in this repo points at
("check Vaultwarden" in a setup doc means here). It is a container defined in
`docker-compose.yml` with no config file of its own - its settings are the
environment there, and its data is the gitignored `vw-data/` at the repo root,
backed up encrypted by
[`projects/certs-backup/backup_vaultwarden.sh`](../../projects/certs-backup/README.md).

Served at **`https://vault.<tailnet>/`** only (the `vault-tailscale` sidecar, own
auto-renewing cert; `DOMAIN` matches it), plus plain `http://192.168.1.123:8080`
on the LAN. The old `https://xero.<tailnet>/` was retired on 2026-12-29: its root
now opens the endpoint index and `/api`, `/identity` 404. A client that stops
syncing is probably still set to it - log out, set the self-hosted server URL to
the new name, log in. History:
[`tracker/vaultwarden-own-hostname.md`](../../tracker/vaultwarden-own-hostname.md).

- **The old "never move it" reason no longer holds:** it was that changing
  `DOMAIN` invalidates WebAuthn/passkey 2FA, but no two-step login is set up
  (checked 2026-11-30). Passkeys stored *in* the vault for other sites do not
  depend on this hostname. The move is finished, so 2FA can be added now.

## Signups


Signups are currently **disabled** (`SIGNUPS_ALLOWED: "false"` in `docker-compose.yml`). To allow a new account, temporarily set it to `"true"`, run `sudo docker compose up -d vaultwarden`, create the account, then set it back to `"false"`.
