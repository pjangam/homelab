# Clock light wiring: one LED on a USB charger, with an LDR dark switch

One small LED that lights the analog wall clock at night, powered from a 5V USB
phone charger. Two stages:

- **Drawing 1, always on:** what is on the bench now, to judge brightness and where to mount it.
- **Drawing 2, dark-activated:** the same LED switched by an LDR and one NPN transistor, so it is on only when the room is dark.

The one thing that matters most: **a resistor on every colour leg, never an LED straight across 5V.**
Everything else here is safe to get wrong and try again.

Plan, options and decisions: [`tracker/clock-light.md`](../../tracker/clock-light.md).

## 1. Always on (bench test)

![Always-on LED: +5V through R1 and R2 to the red and green legs, long leg to GND](wiring-svg/01-always-on.svg)

| From | To | Why it matters |
|---|---|---|
| USB **VBUS / +5V** (cut cable: red) | R1 and R2, one end each | The 5V rail. A breakout says `VCC`, `5V` or `VBUS`; on a cut cable check red with a meter before trusting it. |
| R1 (**1k** for testing, **330R** brighter) | red leg | 3.0 mA on 1k, 9.1 mA on 330R. Never below 150R (20 mA). |
| R2 (**1k** for testing, **220R** brighter) | green leg | 2-3 mA on 1k. On 220R: 9 mA for a pure-green die (~3.0V), 13 mA for a yellow-green one (~2.1V). Never below 100R (pure green) / 150R (yellow-green). |
| long (middle) leg, common cathode | USB **GND** (cut cable: black) | No resistor on this leg. A shared resistor here lets red hog the current when both are on. |
| USB D+ / D− | nothing | Data lines, not used. |

**For the clock, one die is enough:** wire only red (or swap in a white LED, below) and leave the
other leg unwired. Red keeps night vision best; warm white reads the dial best.

### Other LEDs in the same circuit

| LED | Which leg is which | Wiring |
|---|---|---|
| **3-leg red/green, common cathode** (yours, clawlight batch) | longest (middle) = cathode, confirmed on the bench for clawlight; which outer leg is red is **not marked** | as drawn |
| **4-leg RGB, common cathode** | longest = cathode; R/G/B order varies by maker | add R3 (1k testing / 220R brighter) from +5V to the blue leg |
| **2-leg white / warm white** | **long leg = anode**, the opposite of the 3-leg part. Short leg and the flat on the rim = cathode | one 220R (~9 mA) from +5V to the long leg; short leg to GND (or to Q1's C in drawing 2) |

### Wiring steps, always on

1. Charger unplugged. Breakout (or cut cable) +5V and GND onto the breadboard's two rails.
2. Long leg of the LED into the GND rail.
3. 1k from the +5V rail to each outer leg.
4. Plug the charger into the wall socket.

## 2. Dark-activated with an LDR

![Dark-activated: LED cathode switched by a BC547, base driven by a 100k pot and an LDR](wiring-svg/02-dark-activated-ldr.svg)

| From | To | Why it matters |
|---|---|---|
| +5V | R1 / R2 to the LED's colour legs | Unchanged from drawing 1. |
| LED long leg (common cathode) | **Q1 collector (C)** | Moved off GND: the transistor is now the switch in the LED's return. |
| **Q1 emitter (E)** | GND | Low-side switch. Q1 drops ~0.1V when on, so the LED is ~0.3 mA dimmer than in drawing 1. |
| +5V | **100k pot** (wiper + one outer pin) → divider node | Top half of the divider. Turning it sets how dark the room must be. |
| divider node | **LDR** → GND | Bottom half. Lit ~1-5k, dark 100k-1M (typical GL5528-type; measure yours). |
| divider node | **Rb 1k** → Q1 base (B) | Caps base current at 4.3 mA if the pot is turned to 0, so nothing cooks at any pot position. |

**Why these values:**
- Q1 starts to conduct when the base node reaches ~0.6V, about 1/7 of 5V. So it switches when **pot ≈ 7 × LDR**.
- **100k pot:** switches anywhere up to an LDR reading of ~14k, which covers the step from "room lamp on" (a few k) to "lights off" (100k+).
- **Why not the 10k pot first suggested:** at full turn it switches at an LDR of only ~1.4k. In lamp light the LDR reads more than that, so the LED would stay on all evening and only go off in daylight. A 10k pot works only if your LDR reads under ~1.4k with the room lights on: measure it (check 5) before buying anything.
- **Rb 1k:** low enough not to starve the base, high enough to protect it at pot = 0.
- **BC547B or BC547C** (the letter after the number is the gain grade): in the dark the divider gives ~85 µA of base current at pot = 50k, so ~17 mA of LED current at a gain of 200. Plenty for one die at 9 mA; both dies at 330R/220R (18-22 mA) may come out slightly dimmer at high pot settings.

**Transistor legs:** BC547, flat face toward you, legs down: **C B E**. A plastic (TO-92) 2N2222 / PN2222A is
**E B C**, the other way round, and a metal-can 2N2222 is different again. Check the part you have: meter on diode
test, red probe on the middle leg (B), black on each outer leg: ~0.6-0.7V both ways for an NPN, slightly higher
to E than to C.

**Known weakness:** no hysteresis. The LED fades in gradually through dusk, and if its own light (or its glow off
the clock) reaches the LDR it can flicker at the threshold. Point the LDR away from the clock (at the room or the
window), or put it in a short tube. If the fade or flicker bothers you, the fix is a Schmitt-trigger stage (an
LM393 "LDR sensor module") or an LDR on an ESP32 ADC pin. Not drawn here.

### Wiring steps, dark-activated

1. Charger unplugged. Keep the rails and R1/R2 from drawing 1.
2. Pull the LED's long leg out of the GND rail and put it in its own row.
3. Q1 into three free rows, flat face toward you: C to the long leg's row, E to the GND rail.
4. Rb 1k from Q1's B row to a free row: the divider node.
5. LDR from the divider node to the GND rail (either way round, it has no polarity).
6. Pot: one outer pin to +5V, wiper (middle) to the divider node. Leave the other outer pin unwired.
7. Turn the pot to mid-way, plug the charger in.

## 3. Safety

- **Never an LED without its resistor.** 5V straight across a red LED is hundreds of mA for a moment, and the LED is gone.
- **Wall charger, not a power bank.** Many power banks switch themselves off below ~50-100 mA; this circuit draws 3-20 mA, so a bank cuts it after ~30 seconds.
- **Charger unplugged while moving wires.** Nothing here is dangerous, but a slipped jumper from +5V to GND shorts the charger.
- **Pot at full one way is fine:** Rb limits base current to 4.3 mA, and the LDR sees at most 25 mW in room light (rated ~100 mW). Keep it out of direct sun with the pot at 0.
- **Every bench test here goes through a resistor.** A wrong guess about a leg leaves the LED dark, never damaged.

## 4. Parts

Local shop prices, rough.

```parts
qty | item | est | note
1 | USB phone charger 5V | 0 | owned; wall charger, not a power bank
1 | USB-A male breakout (or an old USB cable, cut) | 0 | owned, 2 free in Parts on hand
1 | Red/green bicolour LED, 3-leg, common cathode | 0 | owned, the clawlight spare
1 | Resistors 1k x3, 330R, 220R | 0-10 | probably owned (assortment); 1k for testing and for Rb
2 | LDR (photoresistor, 5mm, GL5528-type) | 5-10 | local; buy 2-3, they are cheap
1 | NPN transistor BC547B or BC547C | 2-5 | local; a 2N2222 also works, check its leg order
1 | 100k preset / trimpot | 10-20 | local; not 10k (see drawing 2 notes)
1 | Breadboard + male-male jumpers | 0 | owned; perfboard once it works
```

## 5. Check in this order

Each step adds one thing, so a failure points at that thing.

1. **Charger and breakout, nothing attached.** Meter DC volts between VBUS and GND. *Expected:* 4.8-5.2V. 0V = charger, cable or wrong pins; −5V = the probes (or the cut cable's colours) are the other way round.
2. **Drawing 1 on 1k, both legs.** *Expected:* both dies lit, dimly, a mixed orange-yellow. Dark = check the long leg is in the GND rail and each resistor is in the same row as its leg. Only one colour = the other resistor is not making contact.
3. **Find the red leg.** Pull R2 out. *Expected:* one colour stays lit; that leg is the one R1 feeds. Mark the red leg (bend it, or a dab of marker) before trimming anything: leg lengths are the only marking.
4. **Judge brightness at night, in a dark room.** Hold the LED where it would mount, 3-8cm above the clock, angled down. Swap red's 1k for 330R (~9 mA). *Expected:* the dial readable from the bed or sofa without glare. Too bright = go back up (470R, 680R, 1k). Too dim at 330R = a white LED at 220R, not a smaller resistor.
5. **Measure the LDR on its own.** Meter on ohms across its legs: room lights on, then cupped in your hand. *Expected:* a few k lit, 100k+ dark. Note the lit reading: the pot must end up below ~7 × that value, so a lit reading over ~14k needs a bigger pot (220k).
6. **Test Q1's legs** with the meter's diode test (drawing 2, inset). *Expected:* ~0.6-0.7V from B to C and from B to E, open the other way. Readings on other legs = it is not C B E: rewire to match what you measured.
7. **Build drawing 2, pot mid-way, room lights on.** *Expected:* LED off. Cover the LDR with a finger or cup. *Expected:* LED on within a second. Always on = pot too high (turn it down) or the LDR not in its rows. Never on = pot too low, Rb not reaching B, or C and E swapped (a reversed transistor lights the LED very faintly).
8. **Set the threshold at the real light level.** Lights off as at bedtime; turn the pot slowly until the LED just comes on, then a little further. Lights back on: *expected* LED off. If it flickers at the edge, its own light is reaching the LDR: point it away.
9. **Compare brightness with step 4.** *Expected:* the same. Noticeably dimmer = Q1 not fully on: turn the pot down a little, light one die only, or use a BC547C.

## The numbers

| Case | Current |
|---|---|
| red (2.0V) at 1k / 330R / 150R minimum | 3.0 / 9.1 / 20 mA |
| green, pure (3.0V) at 1k / 220R / 100R minimum | 2.0 / 9.1 / 20 mA |
| green, yellow-green (2.1V) at 1k / 220R / 150R minimum | 2.9 / 13.2 / 19 mA |
| white (3.0V) at 220R | 9.1 mA |
| drawing 2: same, minus ~0.1V across Q1 | red 330R: 8.8 mA |
| Q1 base, dark, pot at 50k: (5 − 0.65) / (50k + 1k) | ~85 µA |
| Q1 base, pot at 0 (worst case) | 4.3 mA |
| divider standby, room lit (pot 50k + LDR 3k) | ~0.1 mA |
| switch point | pot ≈ 7.3 × LDR (base node at 0.6V of 5V) |

- **USB budget:** at most ~22 mA, about 0.1W. Any phone charger.
- **The clawlight green die looked weak** on 220R at 3.3V (`tracker/clawlight-pi-led.md`), which suggests the ~3.0V pure-green kind: 220R at 5V gives it ~9 mA.
