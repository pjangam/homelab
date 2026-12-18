# Pigeon deterrent: camera that recognises pigeons and squirts water (balcony railing/parapet)
**Status:** Backlog
**Priority:** P3
**Cost:** ₹4,400-8,600
**Effort:** ~3-4 weekends (20-30h)

#### Open items
- [ ] **Pramod:** take 20-30 phone photos of pigeons on the railing, from where a camera could be mounted, in morning, noon and evening light - they decide whether a stock model is good enough
- [ ] **Pramod:** say what is below the railing: can a little water fall there? (a no kills the water version)
- [ ] **Pramod:** say whether a balcony net is acceptable; it is cheaper and works better, so the build is only worth it for the fun or the open view
- [ ] **Pramod:** give read access to `gitlab.com/pjangam/hackathon_2024`, or paste its README and main script; it could not be read on 2026-12-18
- [ ] **Claude, after the photos:** run them through a stock detector and report how many pigeons it finds
- [ ] **Pramod, after the photo test passes:** buy the camera only; the water parts wait until phase 2 has logged real visits

**Why:** pigeons roost on the balcony railing/parapet. On 2026-12-18 Pramod sent the Aisekar S1 Kickstarter through the idea bot and asked for the same thing aimed at pigeons instead of dogs and cats, building on his 2024 hackathon project.
**State:** researched 2026-12-18, nothing built or bought. The earlier plan (PIR and valve, no recognition) is replaced: recognition is now wanted, and two of the old blockers look solvable (see "What changed").

#### Feasibility
**Yes, it is a known build. The doubt is whether pigeons stay scared, not whether they can be detected.**
- **Others have built it:** an Orange Pi 5, USB camera, two servos and a battery water gun on a balcony ([Oddity Central](https://www.odditycentral.com/animals/man-builds-autonomous-ai-powered-water-gun-turret-to-keep-pigeons-away.html); parts as reported in search results), and an ESP8266, water pistol and old iPhone 6S as the camera ([Hackaday](https://hackaday.com/2022/05/19/engineering-vs-pigeons)).
- **Results are mixed:** in the Hackaday build the pigeons seemed to learn to avoid the gun, but a commenter with a similar Pi setup said they "rapidly get used to it". No study of water spray on balcony pigeons was found.
- **"Bird" is enough.** Stock COCO-trained detectors have a `bird` class, so no pigeon model is needed to start. Species matters only if other birds visit and should be left alone.

#### What changed since the 2026-09-04 note
| Old reason to wait | Now |
|---|---|
| xero has 8GB RAM, memory lockups | 32GB fitted 2026-10-08, memtester clean |
| xero has "no GPU" | Wrong: the N5105 has an Intel integrated GPU, and Frigate supports OpenVINO on 6th gen Intel and newer ([docs](https://docs.frigate.video/frigate/hardware)). **No N5105 speed is published**; the N100 is listed at ~15ms |
| Needs a Pi 5 + Hailo or a Coral, ₹15-25k | Probably not, if the bench test passes |
| Blocked on balcony plumbing | A squirt is small, so a hand-filled can and a 12V pump should do. No pipe, no drilling through the wall |
| Runoff over the open edge | **Still open**, and still able to kill it |

**Heat is the remaining limit on xero** (89-95°C during memtester), so detection must run only on motion, in daylight, at a low frame rate.

#### Readymade alternatives
| Option | Cost | Verdict |
|---|---|---|
| **Balcony net** | ~₹15-30/sq ft fitted, ₹8-40 at the extremes ([NoBroker](https://www.nobrokerhood.com/blog/pigeon-net-for-balcony-installation/)); ~₹1,200-2,400 for an assumed 80 sq ft opening | **Best if the only goal is no pigeons.** Exclusion has the strongest evidence ([USDA](https://aphis.prod.usda.gov/sites/default/files/Bird-Dispersal-Techniques-WDM-Technical-Series.pdf)), needs no power. Costs the open view |
| **Aisekar S1** | Kickstarter tiers from US$767 for one unit ([TopNice](https://topnice.com/project/aisekar-s1/)), before shipping and duty | **Rejected:** campaign closed 2026-11-22, and 10x or more the DIY cost |
| Ultrasonic repeller | not priced | **Rejected:** studies found no effect on feral pigeons ([1988 trial](https://escholarship.org/uc/item/04f8f8x4)) |
| PIR sprinkler (the old plan) | not priced | **Fallback:** simpler, but it would also squirt people |

**Aisekar S1, for reference** ([iPhoneness](https://www.iphoneness.com/cool-finds/aisekar-s1/), TopNice; Kickstarter itself refused the fetch):
- Wall-mounted, pan/tilt, 250° coverage, 6 TOPS AI chip, 13+ animal types, water jet up to 10m, sound and light; also waters plants.
- 171 backers, about SG$167,000 ([PledgeBox](https://www.pledgebox.com/projects/aisekar-s1)).
- **Not stated on any page read:** whether pigeons are on its list, power and water source, subscription, Home Assistant support, shipping to India.

#### Design
**Recommended: fixed nozzle, Wi-Fi camera, detection on xero, an ESP32 that only fires the pump.**

```
camera --RTSP--> Frigate on xero --MQTT "bird"--> HA rules --> ESP32 --> MOSFET --> 12V pump --> nozzle
```

- **Reuse from the hackathon:** by Pramod's account it was half finished and used AWS Rekognition. The code was not read, so what can be reused is unknown.
- **Replace Rekognition with a local model.** It is a cloud call: it stops in an ISP outage, bills per image and sends balcony pictures out.
- **Frigate over a custom script:** it does motion gating, the `bird` label, snapshots and MQTT already. Its [bird classification](https://docs.frigate.video/configuration/bird_classification) runs locally and can name species later.
- **Fixed nozzle before pan/tilt.** Pigeons use the same railing, so aim once. Servos add the alignment work that overruns; add them only if one nozzle cannot cover the spots.
- **Camera:** it must have RTSP, so mains powered. Tapo's wired cameras support it, its battery ones generally do not ([TP-Link](https://www.tp-link.com/us/support/faq/2680/)). C320WS is on that list; C510W was not seen on it, so confirm before buying.
- **Rejected boards:** ESP32-CAM cannot run a useful detector itself; the wol Pi 3B has 1GB RAM and other jobs.

**Rules that decide whether it works**
- **Never fire when a person is in view**, or when detection is stale. Children use balconies; add a physical off switch too.
- **The ESP32 enforces the limits itself:** maximum ~1 second per shot, a cooldown and a daily cap, so a lost MQTT message cannot leave the pump running.
- **Vary the timing and pattern** to slow habituation.
- **Never lie about state:** MQTT last-will on the ESP32 and a camera-offline check, so a dead system reads "unknown", not "no pigeons".
- **Water:** empty and refill the can weekly, with a lid, so it does not breed mosquitoes. Do not run the pump dry.
- **Power cut:** camera and pump stop, which is safe. Pump stays off at boot.

#### Parts
```parts
qty | item | est | note
1 | Outdoor Wi-Fi camera with RTSP (Tapo C320WS or C510W) | 3600-6000 | online or electronics store; C510W ~3,599 on a price tracker (Oct 2026), C320WS ~5,999 retail; buy first
1 | ESP32 dev board | 0-500 | check the drawer first: spares exist but other projects claim them
1 | 12V diaphragm pump | 300-700 | local shop, estimate; after phase 2
1 | nozzle and tubing | 100-300 | local, estimate; after phase 2
1 | 5-10L water can with lid | 0-200 | one from home will do
1 | logic-level MOSFET module and flyback diode | 50-150 | local, estimate
1 | 12V 2A supply | 200-400 | local, estimate; check the pump's current first
1 | weatherproof box and cable glands | 150-300 | local, estimate
```

#### Cost detail
- **Header total:** everything above, ₹4,400-8,550 rounded up. Only the camera prices come from listings.
- **Detection only (phases 1-2):** ₹3,600-6,000.
- **Cheaper:** the photo test is ₹0. The net is about ₹1,200-2,400 and ends the project.

#### Effort detail
1. **Photo test, 1-2h:** stock detector on Pramod's photos. Stop here if it misses most pigeons.
2. **Camera and Frigate, 5-7h:** no water. Log visits for two weeks: when, where, how many. Measure xero's temperature and CPU before and after. This gives a baseline to judge the squirt against.
3. **Pump, ESP32 and rules, 5-7h:** bench test into a bucket, including the person block and the time limit.
4. **Mounting, aiming and weatherproofing, 7-10h: this will overrun.**
5. **Tune, 2-4h:** compare visits with the baseline. If they return to normal within a month, fit the net.

**When built:** add the camera and ESP32 to `docs/hardware.md`, the RTSP feed, Frigate and MQTT topics to `endpoints.toml`, and a tile in the room Pramod names.

#### Overlaps
- **[Automatic plant watering](plant-watering.md):** same balcony, and the same can, pump and ESP32 could do both. The S1 does both too. Design the pump box with a second output.
- **[Local baby monitor](baby-monitor-local.md):** may also want Frigate, for audio. One install serves both.
- **[Machine upgrades](machine-upgrades.md):** a stronger box would remove the heat limit; not needed to start.

#### Assumptions and unchecked facts
- Same balcony and railing as the 2026-09-04 note; mains power and Wi-Fi reach it.
- Opening size (80 sq ft) is a guess.
- xero's GPU device, load and current temperature were not checked live on 2026-12-18.

#### Log
- 2026-09-04: noted, as a PIR sensor and a valve with no image recognition.
- 2026-12-18: Pramod sent the Aisekar S1 link and his hackathon repo through the idea bot. Rewritten around local pigeon recognition, budgeted, old blockers rechecked. The GitLab repo and the Kickstarter page could not be read.
