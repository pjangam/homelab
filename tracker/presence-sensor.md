# Room presence sensor (ThirdReality R2, or an LD2410C radar on a voice satellite)
**Status:** Backlog
**Priority:** P3
**Cost:** ₹500-700 (LD2410C on a satellite already in the room; the R2 itself would be ~₹8,500-11,000 with import and a Zigbee coordinator)
**Effort:** ~3 evenings (5-8h)

#### Open items
- [ ] **Pramod:** say what it should do and in which room (AC or lights off when empty? lights on when someone walks in?); that decides whether it is worth building
- [ ] **Pramod:** confirm the message meant ThirdReality's "Smart Presence Sensor R2", and whether it must be battery-powered with no wire
- [ ] **Pramod:** once the room is settled, buy the LD2410C (parts below)
- [ ] **Together, once it arrives:** bench test with the ceiling fan running: does it read empty in an empty room, and stay occupied while someone sits still for 10 minutes?

**Why:** the idea arrived 2026-12-12 through the Discord idea bot as just "smart presence sensor r2"; no purpose was given. The usual reason to want one: a PIR motion sensor loses a person who sits still, a radar does not.
**State:** idea only, researched 2026-12-12, nothing bought. HA has no room presence sensor today.

#### Assumptions made (the message was five words)
- **"R2" is the ThirdReality product.** It is an exact name match, launched 2026-05-21.
- **The goal is "is anyone in this room" in HA**, not counting or identifying people.
- **Living room or bedroom**, because both already have an always-on ESP32 (the voice satellites).

#### Feasibility
**Yes, the R2 works with HA, but it is a poor buy here. The same kind of 24GHz radar for ~₹500 on a board we already own is the better route.**

| R2 fact | Value | Source |
|---|---|---|
| Model | 3RPS01083Z | [Zigbee2MQTT](https://www.zigbee2mqtt.io/devices/3RPS01083Z.html) |
| Radio | Zigbee 3.0 only; no WiFi, Thread or Matter | [review](https://smarthomecompared.com/presence-sensors/third-reality-smart-presence-sensor-r2) |
| HA support | ZHA or Zigbee2MQTT, fully local | [press release](https://www.thirdreality.com/blogs/news/thirdreality-battery-powered-presence-sensor-r2) |
| Gives HA | occupied yes/no, battery %, sensitivity 1-5, calibrate button | Zigbee2MQTT |
| Power | 3x AA; "up to 3 years" in the review, "up to 1 year" in another listing | conflicting |
| Range | rated 5m; the same review says many owners get only ~1m reliably | review |
| Price | US$39.99 | press release, review |
| India | no listing found; review lists Amazon US, DE, UK, CA only | search 2026-12-12 |

**Why not the R2:**
- **No Zigbee coordinator here**, so it needs a second purchase before it does anything.
- **Not sold in India** as far as found: import shipping, duty, and no easy return.
- **Early owner reports are mixed:** stuck on "detected", flipping, losing a seated person (review). On Hubitat it paired but [did nothing until someone wrote a driver](https://community.hubitat.com/t/thirdreality-smart-presence-sensor-r2/164313).
- **Little to tune:** one sensitivity number. Zigbee2MQTT exposes no distance limit and no absence delay.

**Not verified:** ThirdReality's own product page refused automated reads (HTTP 429). A search summary of it says strong repetitive motion **such as fans may still trigger detection**; read that page by hand before buying.

#### Options
| Option | Cost | For | Against |
|---|---|---|---|
| **1. LD2410C on a voice satellite (recommended)** | ₹500-700 | no new board, charger or radio; distance and per-distance thresholds, so a fan can be tuned out | wired; tied to where the satellite sits; shares its firmware |
| 2. LD2410C on its own ESP32 | ₹1,000-1,500, less if a spare is free | goes anywhere with a socket | one more charger and board |
| 3. ThirdReality R2 + coordinator | ~₹8,500-11,000 | no wires, AA cells, works through a power cut if xero is up | all of the above |
| 4. Zigbee/Tuya radar from Amazon.in + coordinator | ₹6,600-8,400 | in India | 5.8GHz generics, uneven quality; still needs the coordinator |

#### Design notes (option 1)
- **How it connects:** ESPHome has a first-class [`ld2410` component](https://esphome.io/components/sensor/ld2410/). It gives moving target, still target and distance, with a timeout and thresholds for each distance band ("gate").
- **Pins:** it needs a hardware UART at 256000 baud, no parity, 1 stop bit. Use **GPIO26/27**: free on both satellites since the speaker plan was dropped ([`voice-assistant.md`](voice-assistant.md)), and an ESP32 can route a hardware UART to them. **Not GPIO16**: `scene-remote.md` has claimed it for white noise. Module supply is 5V, its data pins are 3.3V; check the datasheet of the one bought.
- **Living room board first:** the bedroom one is filling up with the SHT40 ([`humidity-dry-mode.md`](humidity-dry-mode.md)) and buttons ([`scene-remote.md`](scene-remote.md)), and has weak WiFi.
- **The ceiling fan is what decides this.** Radar sees blades as movement. One owner's fan showed up [as a steady 348-352cm target](https://community.home-assistant.io/t/ld21410-ceiling-fan-how-to-exclude-detection-distance-range/696688), and excluding that distance fixed it for another user. Mount at chest height on a wall facing the seating, never on the ceiling by the fan.
- **Threshold direction:** a **lower** number is **more** sensitive. Raise the gate that sees the fan.
- **It sees through thin walls, wood and glass.** Cap the maximum distance to the room, or a person next door counts as present.
- **Off slowly, on quickly:** require several minutes of "empty" before switching anything off. Never switch off the AC on a sleeping toddler from this sensor alone.
- **Never lie about state:** ESPHome marks the entity *unavailable* when the board drops off. Automations must treat `unavailable` as unknown and do nothing, not as "empty".
- **Power cuts:** satellites are mains-only, so presence goes unknown in a cut. The lights and AC it would control are off then too.
- **What it can act on:** the AC is in HA through MirAIe, and lights through Tinxy. Both use the cloud, so those actions fail in an ISP outage even though the sensor is local.
- **Firmware:** build on the 2019 MacBook, not xero, then OTA. A bad flash also takes voice control down in that room.

#### Overlaps
- **"wifi person detector"** was sent to the idea bot in the same batch. It likely wants the same answer (is someone in the room) by another method. Decide the two together and build one.
- **Zigbee coordinator:** [`door-status.md`](door-status.md), [`curtains.md`](curtains.md) and the in-wall switch have all considered one. If one of them buys it, the R2's extra cost drops by ~₹3,000-3,500 and it deserves a second look. The ₹1,500-2,500 in `door-status.md` looks low against the prices found here.
- **Lit-only-when-someone-is-there:** [`hub75-wall-display.md`](hub75-wall-display.md) wants a PIR or HA presence to switch its display lamp; this sensor would serve it if it is in the same room.

#### Readymade alternatives
| Product | Price found | Verdict |
|---|---|---|
| WenzhiIoT Zigbee 5.8GHz ([Amazon.in](https://www.amazon.in/MmWave-Presence-Sensor-Millimeter-Detection/dp/B0D8Y63LGN)) | ₹3,539 | needs the coordinator; generic Tuya |
| Generic Zigbee 5.8GHz ([Amazon.in](https://www.amazon.in/Presence-Detector-Zigbee-Millimeter-Detection/dp/B0D94MZZP4)) | ₹4,913 | same, dearer |
| [Smartify](https://smartify.in/product-category/sensors/motion-sensors/) Aware Wave / Wave Pro | ₹9,297 / ₹13,050 | rejected on price |
| Sonoff SNZB-06P, Aqara FP1E / FP300 | on Amazon.in, price not seen | known brands; check these before any generic if going Zigbee |

Prices are from search results on 2026-12-12; the shop pages blocked direct reads, so re-check before buying.

#### Parts
Use one option. Nothing else is needed for option 1: the board and its charger are already running.

```parts
qty | item | est | note
# Option 1 - LD2410C on a voice satellite (recommended)
1 | HLK-LD2410C 24GHz radar module | 440-500 | try the local shop, else online. Probots ₹495 incl GST but out of stock 2026-12-12; Robu lists the plain LD2410 at ₹439 (works too, different pin spacing)
1 | 4-core lead + header pins, ~50cm | 30-80 | local; estimate. Skip if jumpers at home reach
1 | Small ABS box (plastic, not metal) | 60-100 | local; estimate. Radar sees through plastic, not metal
# Option 2 - LD2410C on its own ESP32
1 | HLK-LD2410C 24GHz radar module | 440-500 | as above
1 | ESP32 dev board with USB | 400-600 | skip if a spare is free: the packed-away Diwali board is claimed by other ideas first
1 | 5V USB charger + cable | 100-300 | household first; estimate
1 | Small ABS box (plastic, not metal) | 60-100 | local; estimate
# Option 3 - ThirdReality R2
1 | ThirdReality Smart Presence Sensor R2 (3RPS01083Z) | 5500-7500 | order from abroad; US$39.99 plus shipping and duty, landed cost is an estimate
1 | Sonoff ZBDongle-E Zigbee USB coordinator | 3057-3499 | online; Robu ₹3,057, Amazon.in ₹3,499 (2026-12-12). Skip if another project has bought one
```

#### Cost detail
- **₹500-700** covers option 1 complete: radar, lead and box.
- **Cheapest test:** the radar alone on household jumpers, ~₹440-500. Do that before buying a box.
- **The R2 route's ~₹8,500-11,000** is about a third coordinator; the import share is an estimate, not a quote.

#### Effort detail
| Phase | Time |
|---|---|
| Bench: wire the radar, add the ESPHome block, build on the Mac, flash | 1.5-2h |
| Fan and sit-still test in the real room (**decides whether to go on**) | 1h |
| Mounting and aiming | 1-2h |
| Threshold tuning over a few days, in short sittings | 1-2h |
| HA name, area, tile and the first automation | 0.5-1h |

**Placement and tuning will overrun**, not the firmware: the fan, curtains and the next room each need a pass.

**When built:** ask which room, name it and add its tile in `home.yaml`, and update that satellite's entry in `docs/hardware.md` (new sensor, GPIO26/27).

#### Log
- 2026-12-12: noted from the Discord idea bot. Identified as the ThirdReality R2; found no India listing and no coordinator here, so an LD2410C on an existing voice satellite is recommended. Purpose and room still to come from Pramod.
