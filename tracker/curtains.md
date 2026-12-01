# Remote controlled curtains
**Status:** Backlog
**Priority:** P1
**Cost:** ₹1,800-8,200
**Effort:** ~2 weekends (10-14h)

#### Open items
- [ ] **Pramod:** measure the rod (diameter, round or square), count the windows and their rooms, estimate each curtain's weight, note where the rod brackets sit and whether there is a socket near the window
- [ ] **Pramod:** say whether a black rubber belt running along the rod is acceptable to look at - decides belt (option 2) or cord (option 3) for the DIY build
- [ ] **Pramod:** pick an option once measured, then buy the parts
- [ ] **Claude:** check whether SwitchBot or an authorised Indian seller lists the Curtain Rod robot cheaper than the ₹8,199 reseller listing (or wait for a sale)
- [ ] **Claude:** read the Instructables build in a real browser to confirm its motor and driver (the fetch got only the page title; the comparison below rests on search snippets)

**Why:** long-standing idea (2026-09-04) - open and close curtains from HA, on a schedule or a scene, instead of by hand. On 2026-11-30 the user asked to compare [Automatic Curtain With Arduino (Instructables)](https://www.instructables.com/Automatic-Curtain-With-Arduino/) against this plan.

**State:** researched, parked on price. Nothing bought, nothing measured.
- **Wanted:** a clip-on "curtain robot" on the existing rod - no new track, no wiring, battery-powered. Reference product (user, 2026-09-25): [SwitchBot Curtain, Rod 2.0 on Amazon.in](https://www.amazon.in/dp/B0FLQ46BQW).
- **Stuck between two bad options:** readymade robots are expensive, and DIY is hard for this kind of curtain.
- **Decided 2026-09-25:** one-side opening (one motor per window); DIY end-stop switches both at the motor end (option B).
- **Already true:** xero's Bluetooth works (Intel `hci0`, driving the Apollo One speaker since 2026-11-14), so a robot in the living room needs no proxy.

#### Feasibility
- **Yes, both routes are known builds.** Rod robots are a retail product category, and belt- or cord-loop curtain drives are a common maker build (the Instructables one, [Arduino Project Hub NEMA-17 + belt](https://projecthub.arduino.cc/wedgehacker/window-curtain-automation-c788af), [siddhantkumar.in build guide](https://siddhantkumar.in/projects/docs/automated-curtain-system)).
- **HA fit:** the robot works locally over BLE through HA's SwitchBot integration. The DIY build is an ESPHome `cover` on an ESP32 over WiFi/MQTT. Both are local-first.

#### The Instructables build compared with this plan (2026-11-30)
**Assumption:** the page body could not be fetched (JavaScript stub). These are its details as shown in search snippets: a **GT2-style reinforced timing belt** cut to about **2x the curtain length**, a **20-tooth pulley** on a **motor rig mounted on the wall beside the window**, a second wheel on the far side, and the belt ends clamped together into a loop that also clamps to the curtain. An ethernet cable runs to the motor rig (probably the motor wiring). Its motor and driver were not visible.

| | Instructables | Our option 3 (cord loop, `cord-loop.html`) | Verdict |
|---|---|---|---|
| **Drive** | GT2 toothed belt on a 20T pulley | Braided cord on a grooved pulley | Belt wins: no slip, which was our plan's biggest risk |
| **Layout** | Motor rig at one end, idler at the other, lead curtain clamped to the loop | Same | Identical idea - the classic traverse-rod loop |
| **Looks** | Black rubber belt visible along the rod | Thin cord, can match the curtain | Cord wins; Pramod decides (Open items) |
| **Position** | With a stepper, the step count gives % open | DC motor knows only open/closed (time-based) | Belt + stepper gives a real position slider in HA |
| **Ends** | Not visible in the snippets | Two microswitches at the motor end | Keep at least one home switch either way |
| **Control** | Arduino, local only | ESP32 + ESPHome, in HA | Ours: an Arduino alone does not reach HA |
| **Mains** | Needs a supply at the window | Same | Same - no battery, no charging |

- **What to take from it:** swap the cord for a **GT2 belt** and the DC motor for a **NEMA 17 stepper on a TMC2209** (quiet, and position from steps). That becomes option 2 below. Our plan already listed "GT2 pulley pair plus belt" as the fallback if the cord slipped; this build suggests making it the default.
- **What not to take:** the Arduino. An ESP32 running ESPHome does the same job and appears in HA.

#### Design notes
- **The curtains are fabric on a rod with rings.** That is what the "Rod" robots are for: they ride on the rod and push the rings along. The listing says it does **not** fit square rods, so the rod's shape and diameter decide option 1.
- **Price is the blocker for option 1.** ₹8,199 **per motor** from a reseller (brand "Generic", 3 reviews) - the same import markup seen for Flic and Shelly. A buyer's guide puts the Curtain 3 at ₹7,000-10,000 in India ([smartify](https://smartify-website.pages.dev/blog/best-smart-curtain-motors-india-2026/), unverified); abroad it is about €65 / AU$149.
- **One motor per window.** The whole curtain rides on one robot or one loop, so check its weight (SwitchBot quotes ~8kg max).
- **Robot radio:** BLE locally via HA's SwitchBot integration, no SwitchBot hub or cloud. xero covers the living room. For another room, add an ESP32 with ESPHome `bluetooth_proxy` (a spare board). Do not add the proxy to a voice-satellite ESP32: both want the radio and memory.
- **DIY loop mechanics:** a closed loop runs between a motor pulley at the stack end and a sprung idler at the far end, with only the lead ring clamped to it. Drawn in `projects/curtains/cord-loop.html` ([artifact](https://claude.ai/artifact/QwLF6BaaWgt55EFHwKPZqu)); part sizes there are proposals, not checked against the real rod. The same drawing works for a belt.
- **Trap: rod brackets.** Middle brackets sit in the loop's path. The loop has to run above or in front of them, which is what decides the bracket design. **This is the phase that will overrun.**
- **Never lie about state:** the ESPHome cover publishes to HA with the API/MQTT availability, so an offline board reads "unavailable", not "closed". A stepper build must **home on boot** (drive to the home switch) before reporting a position, because power cuts are frequent and steps are lost when power drops.
- **Power cuts:** the DIY build is mains-only and stops during a cut. That is acceptable for curtains; the robot runs on battery and is unaffected.
- **Zigbee synergy:** Aqara E1 Rod (~US$100) and Tuya Zigbee rod robots (~US$60) only make sense if a Zigbee coordinator gets bought anyway - see [`door-status.md`](door-status.md) and the smart-switch project, which are parked partly on the same missing coordinator.
- **Overlaps:** [`speaker-power-servo.md`](speaker-power-servo.md) shares the BLE-proxy question; [`mosquito-net.md`](mosquito-net.md) shares only the ring-on-rod idea, no hardware.

#### Readymade alternatives
| Product | Radio | Price | Fit |
|---|---|---|---|
| SwitchBot Curtain Rod 2.0 / Curtain 3 Rod | BLE (HA local) | ₹8,199 reseller; ₹7,000-10,000 guide estimate | Best fit; round rods only |
| Aqara Curtain Driver E1 Rod | Zigbee | ~US$100, India availability unchecked | Needs a coordinator |
| Tuya Zigbee rod robot | Zigbee | ~US$60 (estimate) | Needs a coordinator; quality varies |
| Motorised track (replaces the rod) | Mostly WiFi/Tuya cloud | not priced | Rejected: new track, and cloud-bound like Tinxy |

#### Parts
Per window. Three options; tick one option's lines, do not total the block. Option 2 is the recommended DIY build since 2026-11-30. DIY prices are estimates for local electronics and hardware shops; the robot price is the Amazon.in listing seen 2026-09-25.

```parts
qty | item | est | note
# Option 1 - clip-on robot (SwitchBot Curtain Rod class)
1 | Robot: clip-on rod curtain robot | 6000-8200 | online - ₹8,199 reseller listing; an authorised seller or a sale may be lower
1 | Robot: ESP32 dev board, as ESPHome Bluetooth proxy | 0-600 | local - only for a room xero's Bluetooth does not reach; a spare board costs nothing
1 | Robot: 5V USB charger + cable for the proxy | 0-300 | household - likely already on hand
# Option 2 - DIY GT2 belt + stepper (Instructables pattern, recommended DIY)
1 | Belt: NEMA 17 stepper motor, 40-48mm body | 600-900 | local/Robu - 40Ncm+ class; check against the curtain weight
1 | Belt: TMC2209 stepper driver module | 300-500 | local/Robu - silent; A4988 is cheaper but whines
1 | Belt: ESP32 dev board with USB | 0-600 | local - spare board if one is still free
1 | Belt: 12V 2A DC adapter | 250-400 | local - needs a socket near the window
1 | Belt: buck converter 12V to 5V (LM2596 class) | 60-120 | local - powers the ESP32 from the same adapter
6 | Belt: GT2 6mm reinforced timing belt, per metre | 150-300 | local/Robu - about 2x the rod length plus spare
1 | Belt: GT2 20T pulley (5mm bore) + GT2 idler pulley | 150-300 | local/Robu
1 | Belt: lever microswitch (home end stop) | 20-40 | local
1 | Belt: belt clamp for the lead ring, L-bracket, idler plate, screws and anchors | 150-300 | local hardware shop
1 | Belt: small ABS project box + hookup wire | 100-200 | local
# Option 3 - DIY cord loop + DC motor (projects/curtains/cord-loop.html)
1 | Cord: 12V geared DC motor, JGA25-370 class, 60-100 RPM | 350-600 | local/Robu - check torque against the curtain weight
1 | Cord: DRV8871 motor driver (or L298N) | 150-300 | local
1 | Cord: ESP32 dev board with USB | 0-600 | local - spare board if one is still free
1 | Cord: 12V 2A DC adapter | 250-400 | local - needs a socket near the window
1 | Cord: buck converter 12V to 5V (LM2596 class) | 60-120 | local
2 | Cord: lever microswitch (end stops) | 40-80 | local - both at the motor end, tripped by beads on the cord
1 | Cord: grooved drive pulley + idler pulley/bearing | 150-350 | local/Robu
5 | Cord: braided non-stretch cord, per metre | 50-150 | local - hardware or sailing-cord shop
1 | Cord: cord lock + crimp beads | 30-80 | local
1 | Cord: L-bracket, idler plate, extension spring, screws and anchors | 150-300 | local hardware shop
1 | Cord: small ABS project box + hookup wire | 100-200 | local
```

- **On hand:** ESP32 boards - "a couple" spare per `docs/hardware.md`, but the freed Diwali board is already counted on by three other ideas (WoL-ESP32, wifi clock, HUB75 display). Budget one unless a board is confirmed free. Nothing else on the list is in Parts on hand.

#### Cost detail
- **Header ₹1,800-8,200 is one window:** the low end is option 2 or 3 reusing a spare ESP32; the high end is the robot at the reseller price.
- **Option 1, robot:** ₹6,000-8,200, plus ₹0-900 once for a proxy outside the living room.
- **Option 2, belt + stepper:** about ₹1,800-3,700 (₹1,800-3,100 with a spare ESP32).
- **Option 3, cord + DC motor:** about ₹1,300-3,200 - the cheapest, but with the slip risk.
- **The window count multiplies all of these.** It is still to be taken.

#### Effort detail
Header is the DIY build for the first window (option 2).
- **Option 1: ~2-3h for the first window, ~30min for each extra.**
  - **Bluetooth path - 0-1.5h.** None in the living room (xero reaches). Elsewhere, flash a spare ESP32 as `bluetooth_proxy`.
  - **Mount and calibrate - 0.5h.** Clip it on, set the ends once in SwitchBot's app; HA drives it locally after that.
  - **HA - 1h.** SwitchBot integration, sunrise/bedtime automations, a tile in the room's dashboard view.
  - **Ongoing:** charge by USB every few months, or add SwitchBot's solar panel.
- **Option 2: ~10-14h for the first window, ~3-5h for each extra.**
  - **Bench test - 1-2h, first and decisive:** stepper + TMC2209 + ESP32 pulling the real curtain with a belt held by hand. Shows whether NEMA 17 torque is enough before anything is drilled.
  - **Mechanics - 5-8h.** Motor bracket, idler plate, belt routing past the rod brackets, lead-ring clamp, home switch. **This overruns.**
  - **Firmware - 2h.** ESPHome `stepper` + template `cover` with homing on boot.
  - **Tuning and HA - 1-2h.** Speed, acceleration, end positions, automations, dashboard tile.
- **Option 3: ~10-15h first window.** Same as option 2 but with more tuning time for cord slip and tension.
- **Done means:** `docs/hardware.md` gets the new ESP32 entry, and the cover gets an HA name, area and tile in its room on the Home dashboard.

#### Rejected
- **An Arduino controller** (as in the Instructables build): no network, so no HA. ESP32 + ESPHome instead.
- **A friction drive gripping the ring rod:** fiddly and unreliable on rings.
- **A motorised track replacing the rod:** new installation, and the common ones are Tuya cloud - the Tinxy lesson.

#### Log
- 2026-09-04: noted.
- 2026-09-25: user picked the SwitchBot Curtain Rod 2.0 listing as the reference product; decided one-side opening (one motor per window) and end-of-travel switch option B for the DIY build.
- 2026-11-30: compared with the Instructables "Automatic Curtain With Arduino" (GT2 belt loop). Added it as DIY option 2 (belt + stepper, recommended over the cord loop); the cord build is now option 3. Noted xero's Bluetooth works, so the proxy is needed only outside the living room. Set the Cost and Effort budget and brought the file to house format.
- 2026-12-01: user: curtains and the bedroom media remote are the top priorities now (already P1).
