# wifi-person-detector - living room lights on at entry, off when empty

One spare ESP32 that tells HA when someone comes into the living room and when
the room is empty, so the tubelight follows. Why, options and history:
[`tracker/wifi-person-detector.md`](../../tracker/wifi-person-detector.md).

**Stage now: in use since 2026-12-31 on WiFi sensing alone: on at entry, off after 10 minutes without movement (30 until 2027-01-02). Radar not bought.**

| Sensor | How | Turns the light | Cannot |
|---|---|---|---|
| `Movement` (now) | WiFi sensing: [ESPectre](https://esphome.io/components/espectre/), built into ESPHome; no extra parts | **on** at entry, **off** after 10 minutes without movement; ignored once the radar works | see a still person; tell this room from the next |
| `Presence` (once bought) | LD2410C radar, same board | **on** at entry, **off** after 10 minutes empty | ignore the ceiling fan without tuning |

| | |
|---|---|
| Runs on | the former Diwali WLED ESP32 (MAC `30:76:f5:e7:5e:54`), static `192.168.1.129`, `room-sensor-living.local` |
| Started by | power; a USB charger of its own, not a shared multi-port GaN one |
| Talks to | HA's ESPHome integration, API `:6053` (encrypted), OTA `:3232` |
| Automation | [`room_lights.yaml`](../voice-assistant/packages/room_lights.yaml) in HA's packages folder; switches `switch.living_room_tubelight` (Tinxy, so not in an ISP outage) |
| Off switch | `input_boolean.living_room_auto_lights`; on since 2026-12-31 |
| Secrets | `esphome/secrets.yaml`, gitignored; made on xero, the Mac copies it |
| State | none, except `results/` on xero (gitignored: it shows when the room was empty) |

| File | What |
|---|---|
| `esphome/room-sensor-living.yaml` | the firmware |
| `esphome/radar.yaml` | the radar half; switched on by two lines in the file above |
| `esphome/build_on_xero.sh` | build on xero, held to 2 CPU cores, stops if it gets hot |
| `esphome/flash_from_xero.sh` | flash over xero's USB; without a MAC it only lists the boards |
| `esphome/flash_from_mac.sh` | the same from the 2019 MacBook (not tried) |
| `esphome/esphome.sh` | on xero: check the YAML, watch logs |
| `movement_test.sh` / `.py` | on xero: record a test from the board, score all of them |

## 1. Build and flash (xero)

```sh
cd projects/wifi-person-detector/esphome
./build_on_xero.sh                              # peaked at 69C on 2026-12-31
./esphome.sh upload --device 192.168.1.129      # over WiFi, the normal way

# only for a new or dead board, plugged into xero:
./flash_from_xero.sh                            # lists boards, writes nothing
./flash_from_xero.sh <mac>                      # erases that one
```

## 2. Add to HA (xero, repo root)

```sh
set -a; . ./.env.healthcheck; set +a
ESPHOME_SECRETS=projects/wifi-person-detector/esphome/secrets.yaml \
  projects/voice-assistant/add_satellite_ha.py 192.168.1.129 api_key living_room
```

Done 2026-12-31. The automation expects `binary_sensor.living_room_sensor_movement`
(matches) and `..._presence`; check the second once the radar is in.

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

Turn on **Living room auto lights** in HA. After editing `room_lights.yaml`,
reload automations and helpers in HA; no restart needed.

## Adding the radar

1. Wire it: module TX -> GPIO27, RX -> GPIO26, VCC -> VIN (5V), GND -> GND. Check the module's datasheet first.
2. Uncomment the two `packages:` lines in `room-sensor-living.yaml`, build and upload again.
3. Set the max distance gates to the room's size, then repeat the tests.

From then on the automation ignores WiFi movement by itself.

## Traps

- **WiFi reads someone sitting still as nobody,** so the light can go off on a still person after 10 minutes (delay in `room_lights.yaml`). Any movement brings it back in the lights-on hours; if it happens often, lengthen the delay or add the radar.
- **Its gateway is the router, not xero.** It pings the gateway ~100 times a second.
- **Router SSID only, no extender fallback.** Roaming spoils the readings.
- **After adding it, watch the other 2.4GHz devices** (the satellite, the extender): it is steady extra traffic.
- **It calibrates at every power-up.** If someone is moving then, the threshold comes out too high (0.85 against 0.44 on 2026-12-31) and it may miss people. After a power cut, press **Recalibrate** with the room empty.
- **Not a burglar alarm.** It goes unknown in a power cut.
