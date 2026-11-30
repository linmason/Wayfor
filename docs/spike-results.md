# Week-1 spike results

The spike decides five fallbacks before Phase 3 and Phase 5 build on them (build plan, Phase 1): vibration path, Live Activity image size, lock detector, snapshot method and offline style approach. Each check has a runner in the app under Researcher → Diagnostics, which writes `Documents/Spike/spike.jsonl` and the files beside it. Share them from that screen.

- **Phase 1a (Simulator):** #5 Flyover snapshots and #9 Mapbox offline. Claude runs these.
- **Phase 1b (iPhone):** #1–4 and #6–8, plus #5 and #9 again on the phone. Mason runs these and brings the files back. Phase 5 waits for them.

Pass criteria come from spec §10.1 and the acceptance tests.

| # | Check | Pass when | Simulator (1a) | iPhone (1b) | Decision |
| --- | --- | --- | --- | --- | --- |
| 1 | Locked vibration | Felt on nearly all 20 tries with the phone locked | n/a | Not run | Vibration path: *pending* |
| 2 | Live Activity images | An image shows on the lock screen; update visible within 5 s (AT6) | Not run | Not run | Image size: *pending* |
| 3 | Background logging | 15 min with Google Maps in front, no `loc` gap over 2 s | Not run | Not run | — |
| 4 | Lock and unlock | Every lock and unlock logged within 1 s (AT7) | n/a | Not run | Lock detector: *pending* |
| 5 | Flyover snapshots | Realistic snapshots show 3D at 55°; `point(for:)` lands on the street | Inconclusive: MapKit couldn't load tiles on this network (run log, 2026-11-30) | Not run | Snapshot method: *pending*; needs a run where Apple Maps loads |
| 6 | Compass heading | Arrow within ±10° at 5 junctions (AT16) | n/a | Not run | — |
| 7 | Live 3D compass view | 11 min without visible stutter; battery cost acceptable | n/a | Not run | — |
| 8 | Google Maps link | 10 of 10 open navigation, not a preview | n/a | Not run | — |
| 9 | Mapbox offline | Map draws inside the tile region with the network off; blank outside | **Pass** (2026-11-30) | Not run | Offline style approach: bundled style file + Streets v8 tileset, no Studio upload. Confirm in flight mode on the iPhone |

## Fallbacks decided in the spec

| Check | Fallback if it fails |
| --- | --- |
| 1 | Plain local notification with a silent sound (Time Sensitive needs the paid team) |
| 2 | Smaller image; if still unreliable, arrow and minutes only, reported as a deviation |
| 3 | Re-arm between legs; last resort a separate GPS logger |
| 4 | Count locks from video only |
| 5 | Render from an off-screen `MKMapView`; hand-made overrides for gaps |
| 7 | A top-down snapshot per junction, rotated with the heading |
| 8 | Researcher taps Start in Google Maps; the delay is logged |
| 9 | Upload the same style JSON to Mapbox Studio and load it by style URI |

## Run log

Add one entry per run: date, device and OS, build, what was run, the numbers from `spike.jsonl`, and what was decided.

### 2026-11-30: Simulator, iOS 27.2 (24B8117), build 0.1.0 (1)

Launched with `-WFPasscode 000000 -WFRunSpike <check>`. Images are in `Documents/Spike/flyover` and `Documents/Spike/mapbox` in the app container.

**#5 Flyover snapshots: inconclusive** (iPhone 18 Pro Simulator).
- All 6 junctions failed with `MKErrorDomain Code=2` after about 10 s each, so 0 of 6 rendered.
- The system log shows why. Every MapKit tile request timed out (`NSURLErrorDomain -1001`), then the snapshotter gave up (`com.apple.maps.snapshot.failedtiles`). The live map view stayed an empty grid with the 高德地图 (AutoNavi) attribution, so MapKit was serving its China-region data on this Mac's network.
- This says nothing about Flyover over Oslo. Run #5 again on the iPhone (Phase 1b), or in the Simulator on a network where Apple Maps loads normally.
- Since this run, the runner reports "Inconclusive" when no snapshot renders, instead of "0/6 rendered".

**#9 Mapbox offline: pass** (iPhone 16 Pro Simulator).
- Online view: Rådhusplassen, z15, pitch 50. 45.7% of pixels differ from the background colour.
- Tile region `spike-oslo`, z10–16: 5 resources, 29.0 MB, 10.6 s. The bundled style file plus the Streets v8 tileset worked first time, so the Studio fallback isn't needed.
- With `OfflineSwitch` off:
  - The same view as online drew 45.7%, with a mean pixel difference from the online image of 0.0 (identical).
  - Slottsparken, never shown online, drew 100%: the frame is all park.
  - The control at 59.913, 11.426 drew 0%, with 19 "Online connectivity is disabled" errors.
- The first run reported Fail with the control drawing 19%. Its control point, about 4 km from the box, still lay inside a downloaded z10 tile (about 20 km wide in Oslo), and Mapbox over-zooms coarse tiles. That's correct offline behaviour. Phase 6 should keep it in mind when sizing the tile region: views near its edge still show coarse map data.
- Now the control sits two z10 tiles east of the box, and the same-view comparison was added.

**Tests:** `swift test` 27 passed. On the iPhone 16 Pro Simulator, `WayfarerTests` 8 passed and `GateUITests` 4 passed.
