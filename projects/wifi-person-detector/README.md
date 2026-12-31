# wifi-person-detector - living room lights on at entry, off when empty

One spare ESP32 that tells HA when someone comes into the living room and when
the room is empty, so the tubelight follows. Why, options and history:
[`tracker/wifi-person-detector.md`](../../tracker/wifi-person-detector.md).

**Stage now: firmware and automation written, nothing flashed or tested.**

| Sensor | How | Turns the light | Cannot |
|---|---|---|---|
| `Movement` (now) | WiFi sensing: [ESPectre](https://esphome.io/components/espectre/), built into ESPHome; no extra parts | **on**, only until the radar is wired | see a still person; tell this room from the next |
| `Presence` (once bought) | LD2410C radar, same board | **on** and **off** | ignore the ceiling fan without tuning |

| | |
|---|---|
| Runs on | a spare classic ESP32, static `192.168.1.129`, `room-sensor-living.local` |
| Started by | power; a USB charger of its own, not a shared multi-port GaN one |
| Talks to | HA's ESPHome integration, API `:6053` (encrypted), OTA `:3232` |
| Automation | [`room_lights.yaml`](../voice-assistant/packages/room_lights.yaml) in HA's packages folder; switches `switch.living_room_tubelight` (Tinxy, so not in an ISP outage) |
| Off switch | `input_boolean.living_room_auto_lights`; **starts off** |
| Secrets | `esphome/secrets.yaml`, gitignored; made on xero, the Mac copies it |
| State | none, except `results/` on xero (gitignored: it shows when the room was empty) |

| File | What |
|---|---|
| `esphome/room-sensor-living.yaml` | the firmware |
| `esphome/radar.yaml` | the radar half; switched on by two lines in the file above |
| `esphome/flash_from_mac.sh` | build on the 2019 MacBook and flash, USB or WiFi |
| `esphome/esphome.sh` | on xero: check the YAML, watch logs |
| `movement_test.sh` / `.py` | on xero: record a test from the board, score all of them |

## 1. Flash (2019 MacBook, spare ESP32 plugged in)

From the repo's clone on the Mac:

```sh
git pull
./projects/wifi-person-detector/esphome/flash_from_mac.sh
```

The first build downloads a toolchain. If GitHub is crawling (7-9 KB/s from this
ISP on 2026-10-24), stop it and ask Claude for another way to build.

## 2. Add to HA (xero, repo root)

```sh
set -a; . ./.env.healthcheck; set +a
ESPHOME_SECRETS=projects/wifi-person-detector/esphome/secrets.yaml \
  projects/voice-assistant/add_satellite_ha.py 192.168.1.129 api_key living_room
```

**Then check the entity ids.** The automation expects
`binary_sensor.living_room_sensor_movement` and `..._presence`; HA may add a
prefix. Rename them in HA to match.

## 3. Test (xero)

Board 3-8m from the router, away from the fan, metal and curtains. Press
**Recalibrate** in HA with the room empty and still, then:

```sh
cd projects/wifi-person-detector
./movement_test.sh record fan-off-empty 30
./movement_test.sh record fan-on-empty 30
./movement_test.sh record fan-on-next-room 5    # walk about next door
./movement_test.sh record fan-on-entries 10     # come in 10 times, about a minute apart
./movement_test.sh record fan-on-sit-still 10
./movement_test.sh report
```

| Test | Pass for "on" (`movement`) | Pass for "off" (`presence`, radar) |
|---|---|---|
| empty, fan off and on | turned on 0 times | on 0% |
| next room | turned on 0 times | on 0% |
| 10 entries | turned on 10 times | turned on 10 times |
| sit still | expected to fail | on 100% |
| all | unknown under 1% | unknown under 1% |

False movement: raise **Movement threshold** or **Movement on hits**, then the
`lowpass_filter` in the YAML, then try the other **Detection method**.

## 4. Switch it on

1. Restart HA so it loads `room_lights.yaml`. Afterwards reload Tinxy and check the voice satellites.
2. Turn on **Living room auto lights** in HA.

## Adding the radar

1. Wire it: module TX -> GPIO27, RX -> GPIO26, VCC -> VIN (5V), GND -> GND. Check the module's datasheet first.
2. Uncomment the two `packages:` lines in `room-sensor-living.yaml` and flash again.
3. Set the max distance gates to the room's size, then repeat the tests.

From then on the automation ignores WiFi movement by itself.

## Traps

- **WiFi movement never turns a light off.** It reads someone sitting still as nobody.
- **Its gateway is the router, not xero.** It pings the gateway ~100 times a second.
- **Router SSID only, no extender fallback.** Roaming spoils the readings.
- **After adding it, watch the other 2.4GHz devices** (the satellite, the extender): it is steady extra traffic.
- **Not a burglar alarm.** It goes unknown in a power cut.
