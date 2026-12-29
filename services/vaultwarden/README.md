# Vaultwarden

The password manager, and the store every other secret in this repo points at
("check Vaultwarden" in a setup doc means here). It is a container defined in
`docker-compose.yml` with no config file of its own - its settings are the
environment there, and its data is the gitignored `vw-data/` at the repo root,
backed up encrypted by
[`projects/certs-backup/backup_vaultwarden.sh`](../../projects/certs-backup/README.md).

Served at **`https://vault.<tailnet>/`** only (the `vault-tailscale` sidecar, own
auto-renewing cert; `DOMAIN` matches it), plus plain
`http://127.0.0.1:8080` on xero itself (closed to the LAN since 2026-12-29: no TLS).
If Tailscale is down: `ssh -L 8080:127.0.0.1:8080 xero`, then open
`http://localhost:8080`. The old `https://xero.<tailnet>/` was retired on 2026-12-29: its root
now opens the endpoint index and `/api`, `/identity` 404. A client that stops
syncing is probably still set to it - log out, set the self-hosted server URL to
the new name, log in. History:
[`tracker/vaultwarden-own-hostname.md`](../../tracker/vaultwarden-own-hostname.md).

- **Two-step login is on since 2026-12-29** (authenticator app), bound to the
  final hostname. Passkeys stored *in* the vault for other sites do not depend
  on this hostname.
- **`bw` (Bitwarden's command-line client) on xero** is used only by hand and by
  `new_machine_setup.sh`; no scheduled job needs it. It is still set to the
  retired name, so before its next use:
  `bw logout && bw config server https://vault.<tailnet> && bw login`

## Signups


Signups are currently **disabled** (`SIGNUPS_ALLOWED: "false"` in `docker-compose.yml`). To allow a new account, temporarily set it to `"true"`, run `sudo docker compose up -d vaultwarden`, create the account, then set it back to `"false"`.
