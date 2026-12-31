"""Record the room sensor straight from the board and score each test.

Run through movement_test.sh, on xero:
    ./movement_test.sh record <label> <minutes>   # Ctrl-C ends it early
    ./movement_test.sh report                     # every recording, one row each

Writes results/<label>-<time>.csv: one row per change, value empty = unknown
or disconnected. Unknown is counted on its own, never as "no movement".
"""
import asyncio
import csv
import datetime as dt
import math
import pathlib
import re
import sys

HOST = "192.168.1.129"
HERE = pathlib.Path(__file__).resolve().parent
RESULTS = HERE / "results"
NAMES = {"Movement": "movement", "Movement score": "score", "Presence": "presence"}


def api_key():
    for line in (HERE / "esphome/secrets.yaml").read_text().splitlines():
        k, _, v = line.partition(":")
        if k.strip() == "api_key":
            return v.strip().strip("\"'")
    raise SystemExit("api_key not found in esphome/secrets.yaml")


async def record(label, minutes):
    from aioesphomeapi import APIClient, ReconnectLogic

    if not re.fullmatch(r"[a-z0-9-]+", label):
        raise SystemExit("label: small letters, digits and dashes only")
    path = RESULTS / f"{label}-{dt.datetime.now():%Y-%m-%d-%H%M%S}.csv"
    client = APIClient(HOST, 6053, None, noise_psk=api_key())
    loop = asyncio.get_running_loop()
    start = loop.time()
    keys, seen = {}, asyncio.Event()

    with path.open("w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["seconds", "what", "value"])

        def write(what, value):
            out.writerow([f"{loop.time() - start:.2f}", what, value])
            f.flush()
            if what != "score":
                print(f"{loop.time() - start:7.1f}s  {what}: {value if value != '' else 'unknown'}")

        def on_state(s):
            what = keys.get((type(s).__name__, s.key))
            if what:
                missing = s.missing_state or (isinstance(s.state, float) and math.isnan(s.state))
                write(what, "" if missing else float(s.state))

        async def on_connect():
            entities, _ = await client.list_entities_services()
            keys.clear()
            for e in entities:
                if e.name in NAMES:
                    keys[(type(e).__name__.replace("Info", "State"), e.key)] = NAMES[e.name]
            client.subscribe_states(on_state)
            seen.set()

        async def on_disconnect(expected):
            if expected:  # our own goodbye, after "end"
                return
            for what in set(keys.values()):
                write(what, "")

        logic = ReconnectLogic(client=client, on_connect=on_connect,
                               on_disconnect=on_disconnect, name="room-sensor-living")
        await logic.start()
        try:
            await asyncio.wait_for(seen.wait(), 20)
            print(f"recording '{label}' for {minutes:g} min to {path.name}")
            await asyncio.sleep(max(0, minutes * 60 - (loop.time() - start)))
        except asyncio.TimeoutError:
            path.unlink()
            raise SystemExit(f"no answer from {HOST}:6053")
        finally:
            if path.exists():
                write("end", "")
            keys.clear()  # nothing may be written after "end"
            await logic.stop()
            await client.disconnect(force=True)


def summarise(rows):
    """rows: (seconds, what, value or None), in time order, last one 'end'."""
    end = rows[-1][0]
    res = {}
    for what in ("movement", "presence"):
        mine = [(t, v) for t, w, v in rows if w == what]
        if not mine:
            continue
        on = off = 0.0
        starts, last = 0, None
        for (t, v), (t2, _) in zip(mine, mine[1:] + [(end, None)]):
            if v == 1:
                on += t2 - t
                starts += last != 1  # on -> unknown -> on is still one start
            elif v == 0:
                off += t2 - t
            if v is not None:
                last = v
        res[what] = {"starts": starts, "on": on, "unknown": end - on - off}
    scores = sorted(v for _, w, v in rows if w == "score" and v is not None)
    if scores:
        res["p95"] = scores[math.ceil(0.95 * len(scores)) - 1]
        res["max"] = scores[-1]
    res["end"] = end
    return res


def load(path):
    with path.open() as f:
        rows = [(float(r["seconds"]), r["what"], float(r["value"]) if r["value"] else None)
                for r in csv.DictReader(f)]
    return rows if rows and rows[-1][1] == "end" else None


def report():
    print(f"{'recording':44}{'min':>6} {'sensor':10}{'turned on':>10}{'on %':>7}{'unknown %':>11}{'score p95':>11}{'max':>6}")
    for path in sorted(RESULTS.glob("*.csv")):
        rows = load(path)
        if not rows:
            print(f"{path.stem:44} incomplete, skipped")
            continue
        r = summarise(rows)
        for what in ("movement", "presence"):
            if what not in r:
                continue
            s, total = r[what], r["end"] or 1
            score = f"{r['p95']:11.2f}{r['max']:6.2f}" if what == "movement" and "p95" in r else ""
            print(f"{path.stem:44}{r['end'] / 60:6.1f} {what:10}{s['starts']:10}"
                  f"{100 * s['on'] / total:7.1f}{100 * s['unknown'] / total:11.1f}{score}")


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "record":
        try:
            asyncio.run(record(a[1], float(a[2])))
        except KeyboardInterrupt:
            print("stopped")
    elif a == ["report"]:
        report()
    else:
        raise SystemExit(__doc__)
