# Immich upkeep after the v4 upgrade
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (3-4h, most of it the Smart Search re-run on the MacBook)

#### Open items
- [ ] **Together, when immich#33286 closes:** move ML to the v2 models and re-run Smart Search on all assets via remote ML on the 2019 MacBook
- [ ] **Claude, at the next Immich upgrade:** copy upstream's new valkey digest into the `redis:` service
- [ ] **Claude, when a release starts using `/cache`:** add the `/cache` mount to `immich-server` on datapool

**Why:** three follow-ups left over from the 2026-12-21 upgrade (Immich v3.4.3 -> v4.0.0 with `services/immich/upgrade.sh`, Postgres 14 -> 19 with `upgrade_pg.sh`). Recorded so they show on the dashboard; nothing to build now.
**State:** decided, each waiting on its trigger. How the upgrades were done: [`services/immich/README.md`](../services/immich/README.md), sections "Upgrading" and "Postgres 14 -> 19".

#### 1. v2 ML models

| | |
|---|---|
| **Now** | `MACHINE_LEARNING_MODEL_REVISION=main` pinned in the root `.env`; `services/immich/remote_ml_mac.sh` passes the same (`MODEL_REVISION:-main`) |
| **v4 default** | `v2` |
| **Gain** | faster ML, less memory, same models - no accuracy gain |
| **Blocker** | [immich#33286](https://github.com/immich-app/immich/issues/33286) (open): v2 CLIP embeddings differ from v1 for `ViT-B-32__openai`, our Smart Search model, so switching needs a full Smart Search re-run. Also [immich#33380](https://github.com/immich-app/immich/issues/33380): Postgres vector errors with v2 (single report) |
| **Trigger** | #33286 closed or explained upstream |

- **Why do it at all:** the user prefers latest versions (everything but the OS), so this happens once unblocked, not "if it becomes a problem".
- **Steps once unblocked:**
  1. Test v2 on a few photos (smart search results still sensible, no vector errors in the Postgres log - #33380).
  2. Switch `.env` and `remote_ml_mac.sh` to `v2`.
  3. Re-run Smart Search on **all** assets via remote ML on the 2019 MacBook: ~42k assets at ~830/min is ~30-60 min. On xero alone it takes days, throttled by the load guard.
  4. Face detection/recognition only if upstream says v2 changes those embeddings too.
- **Trap:** mixing v1 and v2 embeddings silently degrades search - never switch the revision without the full re-run.

#### 2. valkey digest

- **What:** upstream v4 compose moved to `docker.io/valkey/valkey:9@sha256:3add1a336a920ea54770a001ab6feb3da5fceea96a40373a3a2cd469b815f0b7`; ours is still `@sha256:418652cf...` (`docker-compose.yml`, `redis:` service).
- **How:** copy the digest, `docker compose up -d redis`.
- **When:** at or before the next Immich upgrade - `upgrade.sh` restarts redis anyway, so it costs nothing then.

#### 3. Optional `/cache` mount on immich-server

- **What:** v4 recommends mounting `/cache` on `immich-server`: ephemeral, re-downloadable data (first user likely reverse geocoding). Nothing uses it yet.
- **Where:** datapool, as a plain folder like the existing `/datapool/immich-ml-cache` (the pattern for re-downloadable data). Not the boot disk: 71% full (78G of 116G, 2026-12-21).
- **When:** when a release starts using it; `upgrade.sh --check` diffs upstream compose, which is where it will show.

#### Overlaps

- Done history: [Immich re-enablement](immich-reenable.md), [Immich ML backlog](immich-ml-backlog.md) (the remote-ML-on-MacBook route item 1 reuses).
