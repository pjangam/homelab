# Tailscale sidecars

Services that get their **own tailnet hostname** instead of a path under
`xero.<tailnet>`, each as a `tailscale/tailscale` sidecar container sharing the
`x-tailscale-sidecar` anchor in `docker-compose.yml`.

Why a sidecar rather than a Caddy handle: these sidecars **provision and
auto-renew their own certificates**, unlike the static files in `certs/` that
[`projects/certs-backup/renew_certs.sh`](../../projects/certs-backup/README.md)
has to keep alive. And some apps cannot run under a sub-path at all - ntfy
being the one that forced the pattern (upstream declined sub-path support,
binwiederhier/ntfy#1009).

- [`serve-config.template.json`](serve-config.template.json) - the shape they
  all share: terminate HTTPS on :443 with a Tailscale cert, proxy `/` to one
  upstream. The upstream is the only thing that differs, so it is the only
  parameter. Render with
  [`tools/network/render_ts_serve_config.sh`](../../tools/network/README.md).
- `ha/`, `ntfy/`, `photos/`, `vault/` (Vaultwarden, since 2026-11-30), `openclaw/` (2026-12-05) - the rendered configs in use. `albums/` is
  gitignored: it carries the secret album path.

**Version: pinned to the stable minor tag (`v1.106`), not `latest`** (2026-12-21).
- **Why:** Tailscale's Docker `latest`/`stable` tags lag. On 2026-12-21 they were still 1.104.7 (last moved 2026-11-12) with v1.106.6 out, so Watchtower kept re-pulling an old image.
- **Patches:** Watchtower follows `v1.106.x` on Sundays.
- **Next minor:** Diun alerts on ntfy `homelab-updates` when the next even (stable) minor tag appears. Odd minors are `unstable-*` tags. Then change the anchor's `image:` and its Diun regex, and recreate the sidecars **by name**: `docker compose up -d albums-tailscale ha-tailscale ntfy-tailscale photos-tailscale vault-tailscale`. Never a bare `docker compose up -d`, which also starts `openclaw-tailscale` before its auth key exists.
- **Recreating a sidecar recreates its app:** `ntfy`, `albums-gallery` and `wishlist` restart with theirs.
- **Tailscale SSH stays off:** it lives in each sidecar's state volume, not the image. Check after a bump: `docker exec <sidecar> tailscale debug prefs | grep RunSSH`.
- **Not ours, deprecated:** `hp-cruisebound-webhook-tailscale` (and `hp-cruisebound-webhook-receiver`) belong to `~/code/hotelplanner-cruisebound-webhook-test`, a HotelPlanner UAT webhook capture with its own compose file. Not in use since 2026-10-14; marked deprecated and stopped 2026-12-21 (`docker compose down`, state volume kept, so `docker compose up -d` there brings it back). Bring-back and teardown steps are in that folder's `README.md`.

**Gotchas that have bitten:** these need `TS_AUTHKEY`, because `containerboot`
hard-deadlines `tailscale up` at 60s and an interactive login loses that race,
restarts, and leaves an orphan machine record squatting the DNS name. And a
sidecar's `hostname:` **shadows the service of the same name in Docker DNS** -
which is why ntfy's container is reached as `ntfy-server`. Do not "simplify"
that back.
