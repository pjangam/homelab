# Clock light (light the analog wall clock so it reads at night)
**Status:** Active
**Priority:** P3
**Cost:** ₹0-600
**Effort:** ~1-3 evenings (2-8h)

#### Open items
- [ ] **Pramod:** tonight, brightness only: the bicolour LED at the clock in the dark, 4.3V adapter, start red 470 / green 220, step up toward 1k-2.2k until the dial reads without glare; note the resistor
- [ ] **Together, after the brightness test:** colour - yellow looks out of reach with this weak green die; amber/orange by raising red's resistor, or a warm-white/yellow LED instead
- [ ] **Pramod:** decide if HA dimming/scheduling is worth an ESP32, or a plain LED with the LDR/timer is enough
- [ ] **Pramod:** buy the parts for the option picked (local shop)
- [ ] **Claude:** if the ESP32 option is picked: ESPHome config (PWM `monochromatic` light, or 2-4 px WS2812), HA schedule, Home dashboard tile in its room, `docs/hardware.md` entry

**Why:** the analog wall clock cannot be read in the dark; Pramod wants a small light on it for night visibility (2026-11-30). Pramod is tinkering on the bench now, hence Active rather than Backlog.
**Decided (user, 2026-11-30):** the clock is in the **bedroom** (so warm white or red, dim), and the final build is **switched by an LDR**, not a timer - it follows actual darkness rather than a set time. **Not lit in a power cut:** nice to have but not practical - even a whole-home UPS would likely skip the clock's nearest socket (the AC's); no battery variant. The current bench test skips the LDR on purpose, to judge single-LED brightness first.

**State:** bench experiment in progress (2026-11-30). An RGB/bicolour LED on a 5V USB phone charger, +5V -> 1k -> each colour leg, long leg (common cathode) -> GND, from a ChatGPT diagram. Reviewed the same day:
- **Safe, but dim:** ~2-3 mA per channel, and every channel is always on (no way to pick a colour).
- **For a fixed, brighter light:** ~330R on red, ~220R on green/blue (~10 mA each). Never below ~150R red / ~100R green-blue (the 20 mA limit).
- **Drop the legs you do not want lit:** for a clock light, wire only one die (red, or a separate white LED) instead of mixing.
- **Power bank trap:** many auto-switch-off under ~50-100 mA, so a few-mA LED gets cut after ~30s. A wall charger is fine.
- **The spare LED is probably clawlight's batch:** a 3-leg **red/green bicolour**, common cathode, no blue, sold as RGB (`docs/hardware.md` Parts on hand: 1 spare). Clawlight used 220R per channel at 3.3V (100R for a pure-green die) - [clawlight/led_wiring.html](../clawlight/led_wiring.html).

#### Resistors and colour (bicolour red/green LED at 5V)

| Leg | Minimum (~20 mA, LED limit) | Bright | Comfortable night glow | Faint, still visible in a dark room |
|---|---|---|---|---|
| Red (~2.0V) | **150Ω** | 220-330Ω | 1k-2.2k | 4.7k-10k |
| Green, pure (~3.0V) | **100Ω** | 150-220Ω | 680Ω-1.5k | 3.3k-10k |
| Green, yellow-green (~2.1V) | **150Ω** | 220-330Ω | 1k-2.2k | 4.7k-10k |

- **No electrical maximum:** a bigger resistor only dims it (10k is ~0.3 mA, still visible in a dark bedroom). Bedroom use will likely land at 1k-4.7k.
- **Same values with the LDR circuit:** the transistor adds only ~0.1-0.2V drop.
- **Colour is the red:green current ratio, no blue needed** - the eye is far more sensitive to green, so a little green goes a long way (in theory - this batch's green die is weak, see the bench note below the table); "more red, less green" = a higher resistor on green:

| Red : green current | Looks |
|---|---|
| Red only | deep red (kindest to sleep) |
| Mostly red, a little green | red-orange |
| Red ~2x green | orange / amber |
| About equal | amber / yellow-orange (equal resistors - not liked, 2026-11-30) |
| Green ~2x red | yellow |
| Mostly green | yellow-green |

- **Bench, 2026-12-01: this batch's green die is weak** (same as clawlight, `tracker/clawlight-pi-led.md`): red 470 + green 220 still looks red; green alone lights fine. The ratio table above is optimistic for this LED - get yellow by raising red's resistor (470+330, then +100, then 2.2k), not by dropping green below its minimum.
- **Tuning without swapping parts:**
  1. Red leg fixed at 1k (night-level brightness).
  2. Green leg: **220Ω fixed + 10k pot** in series - the 220Ω keeps it above the minimum at pot zero.
  3. Turn the pot in the dark until the colour is right; measure pot + 220Ω and fit the nearest fixed resistor.
  4. For brightness, scale both resistors by the same factor (e.g. x2): colour stays, brightness changes.
  - The 100k LDR-threshold pot works too, but only its first few k matter, so a 10k pot is easier.

#### Feasibility
**Yes - trivially; the only real questions are aim, glare and power.**
- Reading an analog dial with dark-adapted eyes takes very little light, single-digit lux. One 5mm LED at ~10 mA (a few lumens, 20-30° beam) 15-25cm from the dial is enough; a 0.5W LED (~40-60 lm) is plenty and risks being too bright in a bedroom.
- ESP32 + WS2812 clocks with day/night brightness and night-off schedules are a well-worn build ([merlinschumacher/esp8266-clock](https://github.com/merlinschumacher/esp8266-clock) runs a separate backlight strip with day/night colours; [TIDILE](https://github.com/mt32net/TIDILE) lights the wall behind; [HA linear LED clock](https://community.home-assistant.io/t/my-diy-linear-led-clock-now-integrated-with-esphome-home-assistant/874338) with an ESPHome sleep toggle). Here only the "light" half is needed - the hands stay mechanical.
- **A halo behind the clock does not light the dial.** Light has to reach the face from the front: a grazing light from just above (or below) the top edge, angled down across the glass.

#### Options compared

| | Cost (est.) | Night visibility | Glare | Power | Control | On only when dark: LDR | ...or timer | Effort |
|---|---|---|---|---|---|---|---|---|
| **1. 5V USB "focus lamp" (mini spot)** | ₹150-350 local; imported ones ₹3,400+ | good, a real beam, aimable | medium-high: hard to keep off the glass/eyes; most are cool white | ~0.5-1W, USB charger | on/off, some have a dimmer | LDR + transistor in its 5V lead (a small MOSFET for ~100-200 mA) | timer socket on the charger | ~1h: mount + cable |
| **2. 0.5W focus lamp** | ₹100-300 local (estimate) | very good, probably too bright for a bedroom | high unless aimed to graze | 0.5W; check if it is 230V/12V or USB | on/off only | USB/12V: as 1. 230V: a ready-made dusk-to-dawn switch, no DIY on mains | timer socket | ~1-2h; mains wiring if 230V |
| **3. Few WS2812 + ESP32 (ESPHome/WLED)** | ₹0-200 (board free, 2-4 px) | good, tunable | low if dimmed; warm white from RGB looks pinkish | ~60 mA per px at full, ~10-20 mA dimmed, plus ESP32 ~80 mA | dim, colour, schedule | LDR + 10k on an ADC pin (ESPHome `adc` sensor) | HA sun elevation or a time schedule, **no extra part** | ~1 weekend evening + mounting |
| **4. Single LED + resistor off a USB charger** (bicolour red die, or a pure white/warm-white) | ₹0-30 | enough at 10 mA close in | low with a small hood | ~50 mW | always on unless switched | **dark-activated LDR + BC547 circuit, ~₹20 of parts** | timer socket on the charger | ~1-2h (+1h for the LDR circuit) |
| **4b. Variant: same LED, ESP32 PWM** (ESPHome `monochromatic` light via a transistor) | ₹0-30 + free board | same as 4 | low | as 4 + ESP32 | dim and schedule from HA | LDR on an ADC pin | HA sun/time schedule, no extra part | ~1 evening |

**Recommended path:**
1. **Option 4 first, warm white (or the red die).** It costs nothing, is what is on the bench now, and answers the real question - where to put it so it lights the dial without glare. Then add the **LDR dark switch** (~₹20, no network, survives power cuts and needs no clock) - likely the end of it.
2. **If it should only be on at night, or dimmer at bedtime: 4b, not 3.** The same LED on an ESP32 PWM pin gives HA-scheduled dimming with no strip, no colour-mixing and none of the claimed WS2812 pixels.
3. **Option 3 only if colour is actually wanted** (e.g. a red bedtime light that turns warm white otherwise).
4. **Options 1-2 rejected as the default:** brighter than needed, harder to keep glare off the glass, and a 0.5W mains spot means 230V wiring at the clock. Fine if a ready-made mini spot turns up cheap locally and the bench test shows the LED is too weak.

#### Design notes
- **Colour: warm white or red.** Red preserves night vision and disturbs sleep least; warm white (2700-3000K) reads the dial better. Cool white and blue are the worst choice for a bedroom. Room: bedroom (decided 2026-11-30), so keep it warm/red and dim.
- **Resistors at 5V** (Vf: red ~2.0V, white/warm-white ~3.0V): red 330R ≈ 9 mA; white 220R ≈ 9 mA. Start at 10 mA and go down - at night, dimmer is better. A 1k pot or a second resistor value on the bench finds the level fast.
- **ESP32 (4b) wiring trap:** a white LED (Vf ~3V) off a 3.3V GPIO through a resistor leaves almost no headroom - dim and inconsistent. Drive it from 5V through a low-side NPN (2N2222/BC547, 1k base) or a logic-level MOSFET (AO3400), GPIO as PWM. Red works directly off 3.3V GPIO (as clawlight does).
- **WS2812 (3) traps:** RGB "white" is cold/pinkish; SK6812 RGBW warm-white is the better pixel if it is bought. Cap brightness in firmware. Data line needs the usual ~330R series resistor.
- **LDR dark-activated switch (options 1, 2-USB, 4):** the classic two-part circuit. Drawn in [`projects/clock-light/wiring.md`](../projects/clock-light/wiring.md) (with and without the LDR): LDR from the divider node to GND, **100k** pot from +5V to that node, then ~1k to the base; BC547 (B/C grade) emitter to GND, collector to the LED's common cathode. A 10k pot is too small: it would switch only below ~1.4k LDR, i.e. brighter than lamp light, so the LED would stay on all evening. Light: LDR low (~1-5k), base pulled down, LED off. Dark: LDR high (100k-1M), base current flows, LED on. The pot sets the threshold.
  - **Trap - the LED sees itself:** if the clock light falls on the LDR, it turns itself off, then on again - flicker at dusk. Point the LDR away from the clock (at the window or the room light), or shield it in a tube.
  - **Trap - soft switching:** a bare transistor fades on gradually through dusk. Fine for a clock; a second transistor stage or an LM393 comparator module (~₹40-60, "LDR sensor module" sold locally) gives a clean on/off if the fade annoys.
  - **The room light switching on turns it off** - which is what is wanted.
- **Timer option:** a plug-in timer socket on the charger (mechanical ~₹200-350, digital with battery backup ~₹350-600, estimates). **Trap: a mechanical timer stops during a power cut and is wrong afterwards**, and power cuts are frequent; a digital one with a backup cell keeps time. The LDR has neither problem, so it is the better default. On the ESP32 options a timer is free (HA `sun.sun` elevation, or a time window), but it needs WiFi and HA to be up when the evening starts - set ESPHome to fall back to an on-board time/LDR rule if HA is unreachable.
- **Mounting (wall by default):** a small hood or a short tube (a pen barrel, heat-shrink, a 3D-printed or card shroud) over the LED stops it shining into the eyes. Mount 3-8cm above the clock's top edge on the wall, angled down so the light grazes the dial; glass reflects straight-on light back at the viewer. **This phase overruns** - aiming and cable dressing, not the circuit.
- **Cable to the clock:** a thin 2-core from a USB-A breakout (2 free in Parts on hand) to the nearest socket's charger. Hide it along the wall with clips.
- **Power cuts:** mains-charger options go dark in a night power cut, exactly when the room is darkest; the clock itself keeps ticking on its AA. If that matters:
  - a power bank with a low-current/always-on mode (many cut out below ~50-100 mA, so test it), or
  - 3xAA (4.5V) + resistor on a white LED: ~10 mA lasts roughly 8 days continuous on 2000 mAh - too short to leave on; with an LDR/darkness switch, a few weeks. Not worth it unless outages at night are a real annoyance.
- **Never lie about state:** n/a for a fixed light. For the ESP32 options, boot state after a power cut should be the night setting if it is night (ESPHome `restore_mode` plus an HA automation on reconnect), so the clock is not dark after an outage.
- **When built with an ESP32:** `docs/hardware.md` entry, HA name/area/tile in its room on the Home dashboard, `projects/endpoints/endpoints.toml` if it gets a LAN address - CLAUDE.md rules. A charger-only LED needs none of that.

#### Readymade alternatives
- **Clock with luminous (radium-paint) or light-up hands/dial:** "night glow" / "glow in the dark" wall clocks and sensor-light clocks are sold in India (Amazon.in/Flipkart, local clock shops), roughly ₹400-1,200 (estimate, not fetched). Zero wiring - but means replacing the clock, and glow paint fades within hours of the room going dark.
- **Luminous paint on the existing hands:** ~₹100-300 for a small pot (estimate). Fades after a few hours; good for "glance at 11pm", poor at 4am.
- **USB mini spots online:** the 5V dimmable warm-white cabinet spots on Cart2India are imported, ~₹3,400-3,500 ([Mumusuki](https://www.cart2india.com/spotlights/mumusuki-adjustable-led-mini-spotlight-usb-powered-5v-dimmable-accent-light-with-66ft-cord-for-art-displays-under-cabinet-plant-shelves-jewelry-showcase-lighting/00000000004398187225), [CYTGOUPER](https://www.cart2india.com/spotlights/cytgouper-5v-mini-spot-lightsbright-usb-dimmable-small-led-spotlight-spot-lights-indoor-for-display-cabinets/00000000004398188113), checked 2026-11-30). **Rejected** - 10x a local LED for the same job. Cheap USB stick lights ([Flipkart DVH 2-pack ₹69](https://www.flipkart.com/dvh-mini-usb-led-light-atmosphere/p/itmb137a8211d9ef), [Speeqo warm white 2-pack ₹165](https://www.flipkart.com/speeqo-usb-mini-led-night-light-warm-white-pack-2-warm-white/p/itm01b948ffff96f)) are diffuse night lights, not aimable - they light the room, not the dial.
- **Projection clock** (projects the time on the ceiling): a different clock, not a light for this one. Noted only so it is not re-researched.

#### Overlaps
- [wifi-analog-clock.md](wifi-analog-clock.md) - ESP32 retrofit of a quartz movement, **Closed 2026-11-28 (not needed)**. If it is ever reopened, the same ESP32 can drive this light; until then nothing to share.
- [pi-clock-screensaver.md](pi-clock-screensaver.md) (Done, retired) and [hub75-wall-display.md](hub75-wall-display.md) / [clawlight-small-display.md](clawlight-small-display.md) - lit digital clocks. A self-lit display clock makes this project moot in the room it hangs in; this one keeps the analog clock.
- **WS2812B pixels are all claimed** by the Diwali door outline (`docs/hardware.md`, Parts on hand) and eyed by [weather-cloud.md](weather-cloud.md); option 3 buys its own 2-4 px rather than cutting the strip.
- **Spare ESP32s:** "a couple" spare (count unrecorded), and the smart-switch bench board (`192.168.1.128`, ESPHome) is packed in the akash kandil until next Diwali but free in between. The wled-diwali board is claimed by several entries; do not take it for this.

#### Parts
```parts
qty | item | est | note
1 | USB phone charger 5V | 0 | owned (on the bench now); not a power bank - many auto-off at a few mA
1 | USB-A male breakout | 0 | owned, 2 free in Parts on hand
1 | 2-core thin wire, 2-3m + wall clips | 50-100 | local; length depends on socket-to-clock distance
1 | Resistor assortment 100R-1k | 0-20 | probably owned; 220R and 330R are the ones needed
# Dark switch - LDR (any option; for 3/4b only the LDR + 10k)
1 | LDR (photoresistor, 5mm) | 5-10 | local; buy 2-3, they are ~₹5
1 | NPN transistor BC547 or 2N2222 | 5-10 | local; for option 1's ~100-200 mA spot use 2N2222 or an AO3400 MOSFET
1 | 100k trimpot (threshold) + 1k base resistor | 10-20 | local; 100k, not 10k (see the wiring guide); a fixed resistor works once the threshold is found
1 | Small perfboard piece | 0-10 | owned (Parts on hand)
# Dark switch - timer (instead of the LDR)
1 | Plug-in timer socket, digital with battery backup | 350-600 | local electrical shop, estimate; a mechanical one (~₹200-350) loses time in every power cut
# Option 4 - single LED, always on
3 | 5mm warm-white LED (2700-3000K) | 15-30 | local; buy 3, they are cheap. Skip if the spare bicolour's red die is enough
# Option 4b - single LED, dimmable from HA (ESP32 PWM)
3 | 5mm warm-white LED | 15-30 | local
1 | ESP32 dev board | 0 | a spare one ("a couple" spare) or the smart-switch bench board until Diwali 2027; buy one ~₹350-450 only if none is free
1 | NPN transistor (BC547/2N2222) or AO3400 MOSFET + 1k | 5-20 | local; the LED runs on 5V, the GPIO only switches it
# Option 3 - WS2812 pixels on ESP32
1 | WS2812B/SK6812 4-8 px stick or short strip | 80-200 | local; SK6812 RGBW warm-white is the nicer light if the shop has it. Do not cut the claimed Diwali strip
1 | ESP32 dev board | 0 | as above
# Option 1 - USB mini spot (only if the LED test is too weak)
1 | 5V USB mini spotlight, warm white, aimable | 150-350 | local electrical/lighting shop, estimate; imported dimmable ones (~₹3,400) rejected
```

**Cost detail:** ₹0-600 covers any light option plus a dark switch: single LED + LDR circuit is ~₹50-150 realistic (wire, clips, LEDs, LDR, BC547, trimpot); the top end is a USB mini spot or a digital timer socket. An ESP32 bought new (~₹350-450) would sit on top only if no spare is free. Cheapest: ₹0 - the bench circuit, re-wired to one die at 330R.

#### Effort
**~3-4h for option 4 with the LDR, ~6-8h for 4b/3**, cheapest and most decisive first:
- **Night bench test - 30-60 min:** LED and resistor held at the mount spot, judged in the dark from where the clock is read. Decides colour, current and whether anything more is needed.
- **LDR dark switch - ~1h:** breadboard it, set the threshold at dusk, then move to perfboard. (Timer instead: minutes.)
- **Mount, hood and cable - 1-2h, the phase that overruns:** angle, glare off the glass, hiding the wire. Same lesson as every other build here: the mechanical part, not the circuit.
- **ESP32 option only - 2-4h:** ESPHome YAML (PWM light or WS2812), transistor on perfboard, flash, HA schedule/automation, then the CLAUDE.md finish (hardware.md, dashboard tile in its room).

#### Log
- 2026-12-01: user: yellow probably not feasible with this LED; colour later, tonight's test is brightness only.
- 2026-12-01: bench on a 4.3V/70mA adapter (5.0V unloaded): red 470 + green 220 looks red; green alone works. Weak green die, as in clawlight; next try red 800 (470+330) with green 220.
- 2026-11-30: resistor and colour table added (min/max per leg, red:green ratio -> colour, pot-tuning steps). Equal resistors gave amber, which the user may not like; wants to try more red, less green.
- 2026-11-30: wiring diagrams drawn, `projects/clock-light/wiring.md` (always-on and LDR dark-activated, BC547). The threshold pot is **100k**, not the 10k first assumed. Still to check on the bench: whether the green die is pure green or yellow-green (yellow-green must not go below 150R).
- 2026-11-30: power cuts: the light may go dark in a cut (user: would like it lit, but not practical; the nearest socket is the AC's, which a whole-home UPS would likely not cover).
- 2026-11-30: user decided: clock is in the bedroom; final build uses an LDR ("more accurate than timer"). Circuit diagrams with and without the LDR are being drawn in `projects/clock-light/`.
- 2026-11-30: recorded as Active while Pramod bench-tests a common-cathode LED on a USB charger (1k per leg, reviewed: safe but dim). Options compared: 5V USB focus lamp, 0.5W focus lamp, WS2812 + ESP32, single LED; recommended single warm-white/red LED first, ESP32 PWM if scheduling is wanted. Imported USB spots (~₹3,400) rejected. User: every option is switched on only when dark, by an LDR or a timer; the bench test skips the LDR to judge brightness first.
