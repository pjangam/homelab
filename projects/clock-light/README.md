# clock-light - a small LED that lights the analog wall clock at night

The analog wall clock cannot be read in the dark. This is one LED and a resistor on
a 5V USB phone charger, aimed down across the dial, with an LDR + NPN transistor
dark switch so it is on only when the room is dark.

**Stage now:** bench test, always-on LED (2026-11-30). Plan, options and decisions:
[`tracker/clock-light.md`](../../tracker/clock-light.md).

| | |
|---|---|
| Runs on | nothing networked: a USB phone charger in the wall socket nearest the clock |
| Starts | plugging the charger in |
| State / secrets | none |
| After a change | nothing to re-run |

| File | What |
|---|---|
| `wiring.md` | bench guide: both circuits, leg identification, parts, check order, the numbers |
| `wiring-svg/01-always-on.svg` | +5V → resistor → each colour leg, long leg to GND |
| `wiring-svg/02-dark-activated-ldr.svg` | same LED switched by a BC547, 100k pot + LDR divider on the base |

## Traps

- **Use a wall charger, not a power bank:** many power banks switch off below ~50-100 mA, and this draws 3-20 mA.
- **Long leg means different things:** on the 3-leg bicolour it is the common cathode (to GND / Q1); on a plain 2-leg LED it is the anode (to the resistor).
- **10k pot in the dark switch** switches only in bright light (LDR under ~1.4k): use 100k. See `wiring.md`.
- **LDR seeing the clock light** makes it flicker at dusk: point it away from the clock.
- If it ever moves to an ESP32 (HA dimming/schedule), it then needs a `docs/hardware.md` entry and a Home dashboard tile (CLAUDE.md).
