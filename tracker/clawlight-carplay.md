# Clawlight in CarPlay (HA sensor)
**Status:** Done

#### Open items
- [ ] **Pramod:** add "Claude work" and "Claude homelab" in the HA app (Settings > Companion App > CarPlay), work first, and look at them in the car

**Why:** to see clawlight in the car. CarPlay has no browser, so neither the clawlight page nor the Pi's clock screen can go there. iOS 26 CarPlay widgets would have allowed a clock-style widget, but the user's iPhone is not on iOS 26 (2026-10-23), so it goes through the HA app's CarPlay support.
**Outcome:** done 2026-10-26, confirmed in the car by the user: the HA app's CarPlay Quick Access tile shows `sensor.clawlight_claude` ("Claude"), which `server.py` publishes over MQTT discovery (`clawlight/README.md`, "In the car").
- **Limitation:** a tile shows only the start of one line, so a second or third session may not be readable. Work and homelab have a sensor each since 2026-12-15, so one cannot hide the other.

#### Log
- 2026-10-23: sensor shipped and verified in HA. Considered and not pursued: a Scriptable widget like the clock's clawlight column (needs iOS 26 for CarPlay widgets, and widgets refresh only every 5-15 min anyway).
- 2026-10-26: seen working in the car; closed with the one-session limitation documented.
- 2026-12-15: homelab sessions are named last in the line, so work ones are what the tile shows (user).
- 2026-12-15: two more sensors, for work and homelab sessions apart, and shorter names.
