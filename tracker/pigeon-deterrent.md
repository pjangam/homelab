# Pigeon deterrent: camera that recognises pigeons and squirts water (balcony railing/parapet)
**Status:** Parked
**Priority:** P3
**Cost:** ₹800-5,300 (₹1,400-3,000 with the recommended ESP32-CAM sending photos)
**Effort:** ~3-4 weekends (20-30h)

#### Open items
- [ ] **Pramod, if pigeons become frequent and a big problem:** reopen this, starting with "When picked up" below
- [ ] **Pramod:** make the hackathon repo private again if its photos of people should not be public; it has been read and is not needed further

**Why:** pigeons roost on the balcony railing/parapet. On 2026-12-18 Pramod sent the Aisekar S1 Kickstarter through the idea bot and asked for the same thing aimed at pigeons instead of dogs and cats, building on his 2024 hackathon project.
**State:** parked 2026-12-18 by choice, not blocked: Pramod finds the cost still too high unless pigeons become too frequent and a big problem. Researched, nothing built or bought. The earlier plan (PIR and valve, no recognition) is replaced: recognition is now wanted, and two of the old blockers look solvable (see "What changed").

#### When picked up
1. **Price a balcony net first.** It is likely the cheaper option and works better; build this only if a net is not acceptable.
2. **Can a little water fall below the railing?** A no kills the water version.
3. **Photo test, free:** 20-30 phone photos of pigeons from where the camera would sit, in morning, noon and evening light. Claude runs them through a stock detector.
4. **Try the ESP32-CAM first** (~₹560-850), sending photos to xero: see "Photo on motion". If its picture is too poor, use a Tapo C100 in a sheltered spot, or an outdoor bullet if it will get wet.
5. **Old phone spare?** It makes the detection trial ₹0.
6. **Buy the camera board only,** and the water parts after phase 2 has logged real visits. Recheck prices; these are from December 2026.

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
| **Aisekar S1** | Kickstarter tiers from US$767 for one unit ([TopNice](https://topnice.com/project/aisekar-s1/)), before shipping and duty | **Rejected:** campaign closed 2026-11-22, and many times the DIY cost |
| Ultrasonic repeller | not priced | **Rejected:** studies found no effect on feral pigeons ([1988 trial](https://escholarship.org/uc/item/04f8f8x4)) |
| PIR sprinkler (the old plan) | not priced | **Fallback:** simpler, but it would also squirt people |

**Aisekar S1, for reference** ([iPhoneness](https://www.iphoneness.com/cool-finds/aisekar-s1/), TopNice; Kickstarter itself refused the fetch):
- Wall-mounted, pan/tilt, 250° coverage, 6 TOPS AI chip, 13+ animal types, water jet up to 10m, sound and light; also waters plants.
- 171 backers, about SG$167,000 ([PledgeBox](https://www.pledgebox.com/projects/aisekar-s1)).
- **Not stated on any page read:** whether pigeons are on its list, power and water source, subscription, Home Assistant support, shipping to India.

#### Design
**Recommended: fixed nozzle, detection on xero, and one ESP32-CAM that takes the photos and fires the pump** (see "Photo on motion"). The video design below is the fallback if its picture is too poor; the notes after it apply to both unless they name Frigate or RTSP.

```
camera --RTSP--> Frigate on xero --MQTT "bird"--> HA rules --> ESP32 --> MOSFET --> 12V pump --> nozzle
```

- **Reuse from the hackathon:** the rule idea, not the code. See "The 2024 hackathon project".
- **Replace Rekognition with a local model.** It is a cloud call: it stops in an ISP outage, bills per image and sends balcony pictures out.
- **Frigate over a custom script:** it does motion gating, the `bird` label, snapshots and MQTT already. Its [bird classification](https://docs.frigate.video/configuration/bird_classification) runs locally and can name species later.
- **Fixed nozzle before pan/tilt.** Pigeons use the same railing, so aim once. Servos add the alignment work that overruns; add them only if one nozzle cannot cover the spots.
- **Camera:** a cheap one, see "Camera options". It must stream RTSP to xero, so mains powered.
- **Rejected board:** the wol Pi 3B as the detector, with 1GB RAM and other jobs.

#### Photo on motion (ESP32-CAM)
Pramod sent an architecture from Perplexity on 2026-12-18. Its trigger is the useful part: send one photo when something moves, not a video stream.

| Step | As suggested (AWS) | Same idea, local (**recommended**) |
|---|---|---|
| Trigger | PIR or frame difference on the ESP32-CAM | Frame difference; add a PIR only if needed |
| Send | JPEG to S3, directly or via API Gateway | JPEG by HTTP POST to a small service on xero |
| Detect | S3 starts a Lambda, which calls Rekognition | The service runs a small stock detector on that one photo |
| Result | DynamoDB, then SNS or IoT Core back to the ESP32 | MQTT on xero's broker |
| Act | Dog, Cat or Bird above a threshold: email, buzzer or sprinkler | `bird` and no `person`: pump; ntfy if wanted |

- **Why it beats the stream:** it avoids the MJPEG-into-Frigate trouble, loads xero only when something moves, and one board replaces both the camera and the pump ESP32.
- **Why not AWS:** it stops in an ISP outage, sends balcony photos out and adds five services to look after. Cost is not the reason: Rekognition's example price is US$0.001 per image ([AWS](https://aws.amazon.com/rekognition/pricing/), Mumbai rate not checked), so 100 photos a day is about US$3 a month.
- **Known pieces:** PIR capture ([Random Nerd Tutorials](https://randomnerdtutorials.com/esp32-cam-pir-motion-detector-photo-capture/)) and an ESP32-CAM bird project with its model on a server ([example](https://sanjay7178.github.io/projects/4_project)). No complete local pigeon build was found.
- **Traps:**
  - **PIR** may miss a small bird or fire on sun and people, so start with frame difference.
  - **Power:** voltage dips reset the board; give it a solid 5V, separate from pump noise.
  - **Pins:** few are free. Pick a pump pin that stays off at boot.
  - **Person check:** one photo can miss someone. Take a second one just before firing, and do not fire if either shows a person or gets no answer.
  - **Offline:** send a regular heartbeat, as there is no stream to notice missing.
- **What is lost against Frigate:** recorded video and its ready-made screens. The service is a small script to write and keep running.

#### The 2024 hackathon project
[gitlab.com/pjangam/hackathon_2024](https://gitlab.com/pjangam/hackathon_2024), read 2026-12-18 (source files only; not run). A Node.js command line tool: `train` a face, `do` adds a rule, `feed <camera> <image>` checks one image file.

| Part | What is there | Use here |
|---|---|---|
| Rules ("do label pegon on sprinkler") | type, subject, action and resource in a local nedb file | **Keep the idea:** it becomes a Home Assistant automation |
| Detection (`feed.js`) | AWS Rekognition labels, watching for `Pigeon`, plus a face search | Replaced by Frigate, locally |
| Camera capture | none, image paths are typed in | Frigate |
| Sprinkler or other action | none, it only writes an alert row | ESP32 and pump |
| Ideas (`braindump.md`) | daily summaries, PIR-triggered camera | Daily visit count, useful in phase 2 |

- **No code worth porting.** The rule lookup loops over array positions instead of label names, so a pigeon never matches its rule.
- **Effort is unchanged:** the missing parts (camera, pump, mounting) are the bulk of the work.
- **One pigeon picture** is in the repo (`images/pegon.jpeg`, not viewed). It does not replace the photos of the real railing.

#### Camera options
**A ₹4,000 camera is overkill for this job (Pramod, 2026-12-18).** It only has to see the railing in daylight; night vision and pan/tilt are not needed.

| Option | Price | Verdict |
|---|---|---|
| Old phone running a camera app | ₹0 if one is spare | **Trial only:** heat and charging 24/7 make it a poor permanent camera. Not the baby monitor iPhone SE |
| ESP32-CAM | ~₹560-850 ([Punoscho](https://punoscho.in/product/esp32-cam-board-with-2mp-camera/), [KSP](https://kspelectronics.in/product/esp32-cam-wifi-bluetooth-development-board-ov2640/)) | **Recommended first try, sending photos** (see "Photo on motion"). Not as a video camera: users report trouble getting its MJPEG stream into Frigate ([HA thread](https://community.home-assistant.io/t/esp32-cam-with-frigate-getting-mjpeg-stream-working-with-frigate/515629)). Weaker picture, so test it on real pigeons. It cannot run a useful detector itself |
| **Tapo C100** (1080p, indoor, fixed) | ~₹1,499 ([Flipkart](https://www.flipkart.com/tp-link-tapo-c100-ip-wi-fi-1080p-2mp-home-smart-security-camera/p/itm9ee6ac0379424)) | **Fallback** if the ESP32-CAM picture is too poor, and it can sit out of rain and sun or inside a window. TP-Link says its wired Tapo cameras support RTSP ([FAQ](https://www.tp-link.com/us/support/faq/2680/)) |
| Outdoor bullet: Maizic TwinView, JRONJ, Trueview 3MP | ~₹1,799 / ~₹2,250 / ~₹2,699 | **Only if it will get wet.** JRONJ is sold as ONVIF but its IP rating was not seen; the other two are listed IP66 but RTSP/ONVIF was not confirmed |
| Tapo C510W / C320WS | ~₹3,599 / ~₹5,999 | **Rejected: overkill.** The first version of this file priced these |

- **Prices** are from web search results on 2026-12-18, some undated; check them live.
- **No zoom on the C100,** so it must sit fairly close to the railing. The photo test should copy its position.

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
1 | 12V diaphragm pump | 300-700 | local shop, estimate; after phase 2
1 | nozzle and tubing | 100-300 | local, estimate; after phase 2
1 | 5-10L water can with lid | 0-200 | one from home will do
1 | logic-level MOSFET module and flyback diode | 50-150 | local, estimate
1 | 12V 2A supply | 200-400 | local, estimate; check the pump's current first
1 | weatherproof box and cable glands | 150-300 | local, estimate
# Option 1 - ESP32-CAM sending photos (recommended first try)
1 | ESP32-CAM with OV2640 | 560-850 | online or local; buy first; also drives the pump; flash with the USB-TTL adapter on hand
1 | 12V to 5V buck converter | 50-100 | local, estimate; after phase 2, a USB charger does for the trial
# Option 2 - Tapo C100, sheltered spot
1 | Tapo C100 Wi-Fi camera | 1500 | Flipkart ~1,499 or an electronics store; indoor model; buy first
1 | ESP32 dev board | 0-500 | check the drawer first: spares exist but other projects claim them
# Option 3 - outdoor bullet, if it will get wet
1 | Outdoor Wi-Fi bullet camera with RTSP/ONVIF | 1800-2700 | online; confirm RTSP/ONVIF and IP66 before buying; buy first
1 | ESP32 dev board | 0-500 | check the drawer first
# Option 4 - old phone, trial only
1 | Old phone and charger | 0 | only if one is spare
1 | ESP32 dev board | 0-500 | check the drawer first
```

#### Cost detail
- **Shared water parts:** ₹800-2,050, all estimates.
- **Whole build:** ₹1,400-3,000 on the ESP32-CAM, ₹2,300-4,050 on the C100, ₹2,600-5,250 on an outdoor bullet, ₹800-2,550 on an old phone. The header spans all of these, rounded up.
- **Detection only (phases 1-2):** ₹0 on an old phone, ₹560-850 on the ESP32-CAM, ~₹1,500 on the C100, up to ₹2,700 on a bullet.
- **Cheaper:** the photo test is ₹0. The net is about ₹1,200-2,400 and ends the project.

#### Effort detail
1. **Photo test, 1-2h:** stock detector on Pramod's photos. Stop here if it misses most pigeons.
2. **Camera and detection, 5-7h:** ESP32-CAM and the photo service, or a camera and Frigate. No water. Log visits for two weeks: when, where, how many. Measure xero's temperature and CPU before and after. This gives a baseline to judge the squirt against.
3. **Pump, ESP32 and rules, 5-7h:** bench test into a bucket, including the person block and the time limit.
4. **Mounting, aiming and weatherproofing, 7-10h: this will overrun.**
5. **Tune, 2-4h:** compare visits with the baseline. If they return to normal within a month, fit the net.

**When built:** add the camera and ESP32 to `docs/hardware.md`, the photo service (or RTSP feed and Frigate) and MQTT topics to `endpoints.toml`, and a tile in the room Pramod names.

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
- 2026-12-18: Pramod: a ₹4,000 camera is overkill. Cheaper cameras compared, Tapo C100 recommended for a sheltered spot, C510W/C320WS dropped; the total fell from ₹4,400-8,600.
- 2026-12-18: Pramod made the hackathon repo public; read it. Its rule idea carries over, its code does not. Cost and effort unchanged.
- 2026-12-18: Pramod: cost is still too high, so not picked up unless pigeons become too frequent and a big problem. Parked; the open questions moved to "When picked up".
- 2026-12-18: Pramod sent Perplexity's ESP32-CAM design (photo on motion, S3, Lambda, Rekognition). Kept the photo-on-motion idea with detection on xero instead of AWS; the ESP32-CAM is now the first thing to try, which cuts the recommended build from ₹2,300-4,100 to ₹1,400-3,000. Still parked.
