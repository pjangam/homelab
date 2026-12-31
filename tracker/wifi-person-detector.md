# WiFi-based person detector (ESPectre: WiFi signal changes read by an ESP32)
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0-1,000 (₹0 to test on the spare Diwali ESP32; up to ₹1,000 for a board, charger and box of its own)
**Effort:** ~2 evenings (4-6h) for the test; ~2 more (3-5h) to place and tune it if it passes

#### Open items
- [ ] **Pramod:** say what it is for: lights **on** when someone walks in, or "something moved at home while we are out" (this one fits both); lights/AC **off** in an empty room needs the radar in `presence-sensor.md` instead
- [ ] **Pramod:** pick the room to test in; living room assumed
- [ ] **Pramod:** OK to borrow the packed-away Diwali ESP32 for the test? Its WLED presets get saved first and put back after
- [ ] **Together, once the board is agreed:** bench test with the ceiling fan off, then on: empty room for 30 minutes, someone walking, someone sitting still for 10 minutes
- [ ] **Pramod:** only if it passes and stays, buy the parts below

**Why:** the idea arrived 2026-12-12 through the Discord idea bot as just "wifi based person detector"; no purpose was given. The appeal is real: no camera, no lens, no extra sensor, only a bare ESP32 on a charger. He sent the same idea again on 2026-12-31 as a [709 Lab reel](https://www.instagram.com/reel/DhkPF0nvvb_/), with no comment.
**State:** idea only, researched 2026-12-12, reel checked against it 2026-12-31. Nothing bought, flashed or tested.

#### Assumptions made (the message was four words)
- **Detecting anybody by how they disturb WiFi**, with nothing to carry. The other meaning, "whose phone is at home", is covered under Options.
- **The result should reach HA** as an on/off sensor.
- **Living room**, because the router's signal is strongest there. The bedroom hangs off the extender.

#### Feasibility
**Yes, it works, but it detects movement, not people. Someone sitting still or asleep reads as "no motion".**

- **How:** a body moving through a room changes the WiFi signal between the router and an ESP32. The chip exposes those changes as CSI (channel state information), and software on the board scores them.
- **Software:** [ESPectre](https://github.com/francescopace/espectre), open source (GPLv3), latest release [v3.2.3 of 2026-12-19](https://github.com/francescopace/espectre/releases). It is a [built-in ESPHome component](https://esphome.io/components/espectre/) since [ESPHome 2026.10](https://esphome.io/changelog/2026.10.0/), so this is YAML, not a firmware project.
- **Local:** everything runs on the board; no cloud.

| Question | Answer | Source |
|---|---|---|
| Sees a still person? | **No.** The author: "If you sit perfectly still, it will eventually report 'no motion' (like a PIR sensor would)" | [HA forum](https://community.home-assistant.io/t/espectre-wi-fi-motion-detection-for-home-assistant/961251) |
| Counts or identifies people? | No. The README also says it does not "prove that a room is empty" | [README](https://github.com/francescopace/espectre) |
| Stays in one room? | No. Movement registers from front and back, "even through drywall". Brick walls here: untested | HA forum |
| Works on our plain ESP32 boards? | Yes, the README lists "classic ESP32". Older articles say S3/C3/C6 only; that is out of date | README |
| Accuracy | 99%+ recall claimed, on the author's own recordings, which were looked at during development | [performance report](https://github.com/francescopace/espectre/blob/main/docs/performance/README.md) |
| What owners say | mixed: false positives, and one unresolved case of regular spikes at night with nobody near | HA forum |

**Not claimed:** "see people through walls" projects. [RuView](https://www.techtimes.com/articles/316748/20260517/ruview-passes-55000-github-stars-wifi-sensing-law-it-outran-has-not-arrived.htm) went viral for body poses from ESP32s, but nobody outside the project has reproduced that. Its [own README](https://raw.githubusercontent.com/ruvnet/RuView/main/README.md) (read 2026-12-31) gives 3.0% PCK@20 (roughly, the share of body points placed about right) for its on-device pose model, against a target of 35%. Do not plan on it.

#### The reel (709 Lab, 2026-12-30)
Only the caption was read, not the video or its speech. It does not name its software; the links go only to people who comment "sensor". ESPectre is **our** match for it, not confirmed.

| Reel says | Checked against this file |
|---|---|
| One $6 ESP32, no sensor on it | agrees: a bare board is enough; ~₹400-600 here (estimate) |
| 10-25 feet from the router, away from fans and curtains | agrees: that is 3-7.6m, against 3-8m under Placement below |
| "If you sit really still, it thinks you left" | agrees: movement only |
| "Use it for your lights, not as your alarm" | half agrees: good for lights **on**; lights **off** would leave a still reader in the dark |
| The viral skeleton project gets about 3 in 100 body points right on these boards | matches RuView's own 3.0%, if RuView is the one meant (the caption does not name it) |

**What it changes:** nothing in the recommendation. It adds a likely purpose (lights), so the first open item now separates on from off.

#### Options
| Option | Cost | Good for | Weak at |
|---|---|---|---|
| **1. ESPectre on a spare ESP32 (recommended as the test)** | ₹0 | movement anywhere near the board, hidden, no lens | still people; room boundaries; fans |
| 2. LD2410C radar ([`presence-sensor.md`](presence-sensor.md)) | ₹500-700 | **a still person**, one room, distance limits | needs a module, wiring and aiming |
| 3. PIR module on an ESP32 | not priced | simple, proven movement sensing in line of sight | still people |
| 4. Phones on WiFi (HA device tracker) | ₹0 | who is home, house-wide | guests, the toddler, which room; sleeping iPhones drop off |

**Recommendation:**
- **Anything that switches off when a room is empty:** build option 2, not this. This sensor would turn the lights off on someone reading.
- **An "is anything moving at home" signal, or curiosity:** option 1, since the test costs nothing.
- **Do not build both for the same room** until the fan test says which one wins.

#### Design notes (option 1)
- **Board for the test:** the Diwali ESP32 (D0WD-V3, 4MB), packed away and free. [`wol-to-esp32.md`](wol-to-esp32.md), `wifi-analog-clock.md` and [`hub75-wall-display.md`](hub75-wall-display.md) also count on it, and [`kitchen-exhaust-fan.md`](kitchen-exhaust-fan.md) may take it, so this is a **loan, not a claim**.
- **Save its WLED files first.** `presets.json` and `cfg.json` exist only on that board; there is no copy in the repo (`projects/diwali-lights/README.md`). Flashing ESPHome erases them. `cfg.json` goes in a gitignored place.
- **Not on a voice satellite.** ESPectre turns WiFi power saving off, adds steady traffic and can slow audio streaming. Its author could not confirm it runs beside voice features on HA's own voice hardware. A fault would also take voice control down.
- **Not beside a Bluetooth proxy:** both share the radio, and usable readings fell to about half in the author's test.
- **The ceiling fan decides this here.** The author's fix is filter tuning (low-pass from 11 Hz down to 8-10 Hz at higher fan speeds), not a distance limit as on the radar. The built-in version has it too: `lowpass_filter` with `cutoff`, 5-20 Hz, default 11, **off unless enabled** ([ESPHome page](https://esphome.io/components/espectre/), read through a summary 2026-12-31; confirm when writing the YAML).
- **Placement:** about 3-8m from the router, away from metal, fans, moving curtains and vibrating appliances ([placement guide](https://espectre.dev/guides/placement/), [setup doc](https://github.com/francescopace/espectre/blob/main/docs/SETUP.md)). Right beside the router is too close.
- **Pin it to the router, not the extender.** Roaming between the two makes detection unstable. The router's 2.4GHz channel is already fixed, which helps.
- **Set its gateway to the router (`192.168.1.1`).** It sends ~100 small packets a second to its gateway, and DHCP here hands out xero as the gateway. Left alone, the traffic would go through xero, and sensing would stop whenever xero is off.
- **Watch the 2.4GHz band.** It has had evening drops (`docs/wifi.md`), and 100 packets/s is steady extra load. Compare the living-room satellite and the extender before and after; take it out if either suffers. Neighbours' networks also add noise to the readings.
- **Calibrate with the room empty:** ~10 seconds, up to 30 if someone moves. There is a Recalibrate button in HA.
- **Never lie about state:**
  - name it "movement", not "person" or "occupied";
  - the board dropping off shows as *unavailable*: automations do nothing on that, and never read it as "empty".
- **Power cuts:** board and router are both off the UPS now, so it goes unknown in a cut. It is **not a burglar alarm**.
- **Firmware:** needs an ESPHome image of 2026.10 or newer; xero's `esphome:stable` version was not checked (the satellites were built on 2026.9.1). Build on the 2019 MacBook, not xero, because of heat.
- **Privacy:** it can reveal when people are home or asleep, and may pick up movement next door. Keep it inside HA.

#### Readymade alternatives
| Product | Price | Verdict |
|---|---|---|
| Philips WiZ bulbs with [SpaceSense](https://www.wizconnected.com/en-us/explore-wiz/spacesense) | ~₹3,000-3,600 for two ([a review site's](https://smarthousegears.com/reviews/philips-wiz-9w) ₹1,500-1,800 each, not checked at a shop) | same idea in a bulb, sold in India. Needs two lights in the room, 2m+ apart, always powered. HA's [WiZ integration](https://www.home-assistant.io/integrations/wiz/) is local, but its page does not say SpaceSense reaches HA. Rejected unless smart bulbs are wanted anyway |
| ThirdReality R2, Zigbee radars | ₹6,600-11,000 with a coordinator | see [`presence-sensor.md`](presence-sensor.md); rejected there on price |

#### Overlaps
- **[`presence-sensor.md`](presence-sensor.md)** came in the same batch and asks nearly the same question. Decide the two together. The fan and sit-still test is the same for both, so run them side by side if the radar gets bought.
- **[`hub75-wall-display.md`](hub75-wall-display.md)** wants something to light the display when a person is near. Movement alone is enough there, so this could serve it.

#### Parts
Nothing to buy for the test. This is only for a permanent one:

```parts
qty | item | est | note
1 | ESP32 dev board with USB | 400-600 | local; estimate. Skip if the Diwali board stays free. An ESP32-S3 also works but is not needed (Robu ₹849, Graylogix ₹515, search results 2026-12-12)
1 | 5V 1A USB charger + cable | 100-300 | household first; estimate. Not a shared multi-port GaN charger
1 | Small ABS box (plastic, not metal) | 60-100 | local; estimate. Metal blocks the signal
```

#### Cost detail
- **₹0:** the test, on a borrowed board and a charger from home.
- **₹560-1,000:** a permanent one with everything bought. ₹60-100 if the Diwali board and a household charger stay with it.

#### Effort detail
| Phase | Time |
|---|---|
| Save the WLED files, write the YAML, build on the Mac, flash | 2-3h |
| Fan, empty-room and sit-still test (**decides whether to go on**) | 1-2h |
| A few days of watching for false positives, and the WiFi check | 1h in short looks |
| Placement and filter tuning | 2-4h |
| Box, HA name, area, tile, first automation | 1h |

**Placement and tuning will overrun**, not the firmware.

**When built:** ask which room, name it and add its tile in `home.yaml`, and add the board to `docs/hardware.md`.

#### Log
- 2026-12-12: noted from the Discord idea bot. ESPectre is now built into ESPHome and supports the plain ESP32, so a test is free; it cannot see a still person, so the radar in `presence-sensor.md` stays the pick for room occupancy. Purpose and room still to come from Pramod.
- 2026-12-31: Pramod sent a 709 Lab reel of the same idea through the idea bot; added here instead of a second file. Its caption agrees with the research. Also found: ESPectre v3.2.3 is out, and the built-in ESPHome version has the fan filter setting.
