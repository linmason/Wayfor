# Wayfarer MVP — build plan

## Context

Mason has three documents: the MVP Build Spec (2 Nov), the Study Plan (1 Nov) and the design canvas *Wayfarer — Bird's-eye Fork* (27 Oct). Together they define an iOS prototype for a 12-participant paired-walk field study against Google Maps turn-by-turn. The repo `linmason/Wayfor` is empty apart from a README, a LICENSE and an Xcode `.gitignore`. The outcome is the MVP running on Mason's iPhone: four participant views on live GPS, researcher mode, logging and export, a simulated walk, a Wizard-of-Oz fallback, a Live Activity and Google Maps control legs. "Done" means the spec's 17 acceptance tests (AT1–AT17) can be run, with as many as possible passing before a study site exists.

**Decisions taken for this plan**
- **Where it runs:** a local Claude desktop Code tab session on Mason's Mac (spec §12.1), which can build, run the Simulator and tap through the app. Xcode handles signing and every iPhone-only test. This cloud session does Phase 0 only: it commits the docs and this plan so the local session can pick them up.
- **Site-pack format:** derived from the spec, because the "Prototype configuration (iOS)" tab wasn't available. It is written down in `docs/site-pack-format.md` and marked *to reconcile with the config tab*.
- **Dev data:** a synthetic Oslo site pack (Oslo has Flyover 3D), plus five broken packs for AT1.
- **Scope:** the full MVP, in phases that follow the spec's weekly build plan. Every phase ends with a build installed on the iPhone.

**Gaps in the docs, filled by assumption (flag to Mason as they come up)**
- The "5 leg states" diagram didn't export. The plan assumes these states: *Waiting for fix → On route ⇄ Off route; any → GPS lost → back; → Arrived*. The researcher can end a leg from any of them.
- `app_restart` (spec §8) is missing from the event table; it is added.
- An alternative bubble is 84 pt. An alternative with no `decision` waypoint gets one bubble at its point farthest from the main route, with a validation warning.
- Deployment target is iOS 18.0, built with the iOS 27.2 SDK, so it runs on the study phone (iOS 27.2) and on any recent iPhone.

---

## Prerequisites (Mason, before Phase 1)

- [ ] A Mac with Xcode 27 and the iOS 27.2 SDK. Check that the Code tab's Simulator pane works with it (spec §12.1 says some versions disagree).
- [ ] Claude desktop app up to date. A **local** Code tab session on a clone of `linmason/Wayfor`, with branch `claude/magical-turing-a7czg6` checked out.
- [ ] `brew install xcodegen`. The Xcode project is generated from `project.yml`, so Claude never hand-edits a `.pbxproj`.
- [ ] Your Apple ID signed in to Xcode (Settings → Accounts). That gives you a **free Personal Team**, which is enough: per [Apple's capability table](https://developer.apple.com/help/account/reference/supported-capabilities-ios) it covers App Groups, Background Modes and Data Protection. Live Activities updated by the app itself need no capability. Free-team trade-offs:
  - A build stops launching **7 days** after it is installed. Re-run from Xcode before each test week. Installing over the top keeps the app's data; never delete the app.
  - On first install, trust the developer profile on the phone: Settings → General → VPN & Device Management.
  - **Time Sensitive Notifications** and Push Notifications are not available, so the locked-vibration fallback is a plain local notification. Keep Focus modes off on the phone.
  - You can't distribute through TestFlight. That's fine, since this is one phone installed from Xcode.
- [ ] A Mapbox account and a public token (`pk.…`), to go in the git-ignored `Config/Secrets.xcconfig`.
- [ ] iPhone: Developer Mode on, registered to the team, passcode set (needed for lock and unlock events), Google Maps installed.
- [ ] Pick a bundle ID prefix, e.g. `com.<you>.wayfarer`, and an App Group, `group.com.<you>.wayfarer`.

### Starting before the iPhone is ready (Simulator-first)

You can start on the Mac alone. Simulator builds are signed locally, so they need no registered device, no Developer Mode and not even an Apple ID. The only prerequisites are Xcode 27, `xcodegen` and the Mapbox token.

**Order without the phone:**
1. **Phase 1a:** scaffold, app shell and Diagnostics screen. Run the spike checks the Simulator can do:
   - #5 Flyover snapshots, the biggest risk for Phase 3.
   - #9 Mapbox map online, plus "offline" using Network Link Conditioner at 100% loss.
2. **Phase 2:** core logic. `swift test` needs no Simulator at all.
3. **Phase 3** in full on the Simulator.
4. **Phase 4** on the Simulator.
5. **Phase 1b: the iPhone spike (#1–4, #6–8), as soon as the phone is ready and before Phase 5.** Phase 5 depends on what the spike picks: vibration path, Live Activity image size and lock detector.

**What stands in for the phone on the Simulator:**

| Phone feature | Simulator stand-in |
| --- | --- |
| GPS | The in-app simulated walk (Replay), or Simulator → Features → Location / a GPX file |
| Compass heading (the Simulator has none) | Replay's heading along the track, plus a Debug-only heading slider in compass mode |
| Live Activity | Shows on the Simulator lock screen (Device → Lock), which is enough to check layout and updates |
| Background location | Works with simulated locations |

**Phone-only, no stand-in:** vibration, Google Maps (it can't be installed on the Simulator), real lock/unlock data-protection events, battery, field GPS, and the feel of compass mode.

**Acceptance tests that can pass before the phone is ready:** AT1, AT3, AT4, AT5, AT9 (Simulator part), AT12, AT13, AT15 (online), AT17, and AT2's first pass. The rest wait for the iPhone.

**Risk of building before the spike.** Two spike results feed Phase 3: the snapshot method and the offline style approach. Both are checked on the Simulator in Phase 1a. The three that feed Phase 5 wait for the phone, and Phase 5 waits with them. Keep `JunctionRenderer`, `CuePlayer` and `LockMonitor` behind protocols, so whatever the spike picks only swaps an implementation.

---

## Architecture

The spec's architecture is one navigation state, fed by one location source that is either live or replayed. All pure logic lives in a local Swift package, so it is tested with `swift test` in seconds, with no Simulator and no device.

```
Wayfor/
  CLAUDE.md                      build/test commands, which ATs are Simulator vs iPhone, data rules
  project.yml                    XcodeGen: app, widget extension, test targets, Mapbox SPM, App Group
  Config/Base.xcconfig           bundle IDs, team, App Group (Secrets.xcconfig git-ignored: MBXAccessToken)
  docs/                          spec, study plan, design PDF, site-pack-format.md, build-plan.md, spike-results.md
  Packages/WayfarerKit/          pure Swift; no UIKit/MapKit/CoreLocation
    GeoKit       local metric projection, haversine/bearing, polyline snap & cumulative length, circular smoothing
    SitePack     GPX parser (Foundation XMLParser), site.json + settings, loader, validator, derived values, return legs, SHA-256 pack hash
    NavEngine    navigation state machine, minutes, zones, route switch, off-route, arrow target, cue schedule, WoZ actions
    StudyLog     Event model, ordered JSONL writer, monotonic+UTC clock, LocationSource protocol, GPS watchdog,
                 sequence table S1–S4, run sheet, session.json, export layout, recovery state
    Replay       simulated fixes along a line at ×1/2/5/10, seeded noise, scripted faults
    ControlLeg   Google Maps leg runner; depends on StudyLog ONLY (manifest enforces G3)
  App/Wayfarer/                  SwiftUI app target
    Location/    LiveLocationSource (CLLocationManager + CLBackgroundActivitySession), ReplayLocationSource, HeadingSource
    Platform/    LockMonitor, AppStateMonitor, BatteryMonitor, file protection, idle-timer, Keychain passcode
    BaseMap/     bundled Mapbox style JSON (Streets v8), OfflineRegion, AreaExtractor → areas.json
    Rendering/   SnapshotChain (Flyover → Mapbox Satellite → base map → plain), OverlayPainter, variants, image cache
    Participant/ Overview/, NextTurns/, Compass/, Transitions/, SyncFlash, ParticipantShell
    Researcher/  Gate (passcode, long-presses), Import, ValidationReport, RenderPreview, Simulate,
                 SessionSetup, RunSheet, LegPanel (WoZ), Export, Diagnostics (spike)
    Cues/        CuePlayer (AudioServices vibrate | local-notification fallback)
    LiveActivity/LiveActivityController
  App/Shared/                    WayfarerActivityAttributes, AppGroup paths (compiled into app + widget)
  App/WayfarerWidgets/           Live Activity lock-screen + minimal Dynamic Island
  App/WayfarerTests, WayfarerUITests
  SitePacks/oslo-dev/, SitePacks/broken/{no-main,no-rejoin,dp-beyond-snap,dest-far,no-decision}/
  tools/devpack/                 script that builds dev packs from via-points (foot routing → GPX)
```

**Data flow.** `LocationSource` produces `Fix` values. For a Wayfarer leg, `NavEngine` produces `NavState` plus `NavEvent`s, and the views, `CuePlayer`, `LiveActivityController` and logger all read that state. For a control leg, `ControlLeg` subscribes the same `LocationSource` straight to `StudyLog`. A `LegRecorder` in StudyLog is used by both conditions. It logs `loc`, `lock`/`unlock`, `app_state`, `battery` and `gps_lost`/`gps_back`, and takes an optional enrichment closure. Wayfarer's closure adds `line`, `along_m` and `off_m`, so the control leg never sees navigation code.

**Key engine rules (spec §5; every threshold is read from `site.json`)**
- Fixes with accuracy over 25 m are logged and ignored.
- Each fix is snapped to the active line. `along_m` is clamped so it never falls more than 15 m below its previous value.
- `dp_pass`: `along ≥ dp.along + turn_m` while within `snap_m` of the point. Zone: `dp.along − 15` to `dp.along + turn_m`.
- Route switch: more than `branch_m` past the branch point and nearer the other line for 3 fixes in a row. No prompt. Returning works the same way.
- Off route: more than `offRoute_m` from every line for 5 s. Back on route after 3 fixes within `offRoute_m`. While off route the arrow target is the nearest point on the active line ahead of the last passed decision point. Otherwise it is the route point 20 m past the next decision point.
- Minutes: `ceil(remaining / walkingSpeed_mps)`, at least 1. Arrival: within `arrival_m` of the destination. GPS lost: no usable fix for 15 s.
- Cue schedule: a list of `{s|m}` triggers per turning decision point (default: one at `turn_s` 5 or `turn_m` 8). Points within ±`turnAngle_deg` of straight get no cue. Speed is an EMA of fix speed, or `walkingSpeed_mps` when standing.
- WoZ actions (advance to next decision point, set active line, fire cue, hold/release) are engine inputs, so they follow the same code path and log `woz`.

**Logging.** Each line is `{"t","ms","ev","leg",…extras}`, written in that order by a small ordered encoder so files match the spec example. `ms` comes from `ContinuousClock`, which keeps counting while the phone sleeps. Lines are appended through a serial queue and flushed per line. The folder and files use `.completeUntilFirstUserAuthentication`. Simulated legs go to `TestRuns/` and can never enter a session export (S5).

---

## Phase 0 — Commit the docs and plan (this cloud session, right after approval)

1. Add `docs/` with the three source docs (spec `.md`, study plan `.md`, design canvas `.pdf`), this plan as `docs/build-plan.md`, and `docs/site-pack-format.md`.
2. `docs/site-pack-format.md` defines the derived format:
   - `site.json`: `id`, `name`, `base{lat,lon}`, `settings{snap_m 20, turn_m 8, branch_m 15, offRoute_m 10, offRouteHold_s 5, switchFixes 3, accuracyMax_m 25, backtrackMax_m 15, zone_m 15, gpsLoss_s 15, turn_s 5, cueSchedule, turnAngle_deg 30, walkingSpeed_mps 1.35, arrival_m 15, returnAlternatives true, compassRadius_m 60, compassDetour_min 5, compassPreview_m 60, savedPlaceAttach_m 40, snapshot{distance_m 100, pitch_deg 55, size_px 600}, faintStreets true, busyIncludesRoads false}`.
   - `practice.gpx`, `route-A.gpx`, `route-B.gpx`, optional `route-X.return.gpx`, optional `overrides/<leg>-<DP>.png`.
   - In each route GPX: `<trk name="main">`, and `<trk name="alt-<id>">` with `<type>` park, water or quiet. `<wpt>` uses `<type>` `decision` (name `DP1…`), `foil`, `destination` or `place` (with `<sym>` icon, e.g. `cafe`).
   - Derived values: approach and exit bearings (20 m before and after), turn direction (signed angle, straight within ±30°), branch and rejoin points (where an alternative leaves and returns to within 5 m of the main route), extra minutes, return legs (reverse the main route or use `return.gpx`, re-derive decision points and bearings, reverse alternatives when `returnAlternatives` is true), and a saved place attached to the nearest alternative within 40 m.
3. `CLAUDE.md`: the commands from the Verification section, schemes, launch arguments, the AT → Simulator/iPhone table, "never paste participant data or session exports into the conversation; debug with simulated legs only", and "secrets live only in `Config/Secrets.xcconfig`".
4. `.gitignore`: add `*.xcodeproj/` (generated), `Config/Secrets.xcconfig` and `.DS_Store`.
5. Commit and push to `claude/magical-turing-a7czg6`. From then on, Mason runs the remaining phases in the local Code tab session.
   - **Status (23 Nov):** done. `fd60dc7` is pushed to `claude/magical-turing-a7czg6`.
6. **Follow-up:** copy the Simulator-first section and the Debug heading slider into `docs/build-plan.md`, and add the Phase 1a/1b split to the phase status in `CLAUDE.md`. Then commit and push to the same branch.

---

## Phase 1 — Scaffold and week-1 spike (spec week 1)

**Build**
- `project.yml`:
  - Targets: `Wayfarer` (app), `WayfarerWidgets` (widget extension) and the two test targets. Scheme `Wayfarer`.
  - Mapbox Maps iOS v11 via SPM, pinned to an exact version. Local package `WayfarerKit`.
  - Entitlements: App Group on the app and the widget.
  - Info.plist: location usage strings (When In Use and Always), `UIBackgroundModes: [location]`, `NSSupportsLiveActivities`, `LSApplicationQueriesSchemes: [comgooglemaps]`, `MBXAccessToken = $(MAPBOX_TOKEN)`, and document types for zip/folder import.
- App shell:
  - Start screen with the logo. A 3 s long-press opens the 6-digit passcode, which is set on first use and stored in the Keychain. Behind it is the researcher home.
  - Launch arguments for automation: `-WFPasscode`, `-WFInstallPack oslo-dev`, `-WFAutoSim <leg> <speed>`.
- **Diagnostics screen** (researcher-only), with one runner per spike risk. Results are written to `spike.jsonl` and shared from the screen:
  1. **Locked vibration**, 20 tries: `AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)` from the background while location runs, against a plain local notification (active interruption level, since Time Sensitive needs a paid team) with a silent sound, removed after delivery.
  2. **Live Activity**: a ladder of image sizes from the App Group, then update latency from the background.
  3. **Background logging** for 15 min while Google Maps is in front: largest gap in `loc`.
  4. **Lock and unlock**, 10 cycles. Compare `protectedDataWillBecomeUnavailable` / `DidBecomeAvailable` (iOS can delay the *lock* notification about 10 s, which would fail AT7's 1 s) with a Darwin `notify_register_dispatch("com.apple.springboard.lockstate")` listener and the timing of app state changes, and pick the one that meets 1 s.
  5. **Flyover snapshots**: `MKMapSnapshotter` with `MKImageryMapConfiguration(elevationStyle: .realistic)` and `MKMapCamera(distance 180, pitch 55, heading = approach bearing)` for 6 Oslo junctions, beside an off-screen `MKMapView` render. Also check that `snapshot.point(for:)` is accurate on a pitched 3D snapshot, since the overlay depends on it. This one runs in the Simulator too.
  6. **Compass heading** against known bearings.
  7. **Live 3D compass view**: heading-up, 11 min, checked for smoothness and battery (Instruments).
  8. **Google Maps link**: `…/maps/dir/?api=1&destination=…&travelmode=walking&dir_action=navigate`, 10 tries, opens navigation rather than a preview. Mason also records Google Maps' turn-vibration timing by hand.
  9. **Mapbox offline**: a bundled style JSON plus a tile region, then load the map in flight mode. If a JSON style can't be cached offline, upload the same JSON to Mapbox Studio and load it by style URI.
  10. Battery and 11. GPS drift are deferred to Phase 5 and Phase 6.

**Exit gate:** the app is installed on the iPhone from Xcode, the spike runs on it, and Mason brings the results back. Record them in `docs/spike-results.md`, with the fallback each one selects: vibration path, Live Activity image size, lock detector, snapshot method and offline style approach.

## Phase 2 — Core logic and dev data (spec week 2)

**Build**
- WayfarerKit modules GeoKit, SitePack, NavEngine, StudyLog and Replay, as designed above.
- The ControlLeg target is just its skeleton for now.
- `tools/devpack` script: via-points go to a foot-routing service (e.g. the FOSSGIS OSRM foot profile), which returns GPX. Turns over 30° are listed as *suggested* decision points; they are a dev aid only, since the app never auto-detects them.
- Generate and commit `SitePacks/oslo-dev`:
  - Base near Rådhusplassen.
  - Route A toward the Bjørvika waterfront and route B toward Slottsparken, each about 750 m with 5–6 decision points.
  - On each route, a park or waterfront alternative costing 2–4 min, plus 2 foils.
  - A café `place` on one alternative, and a practice loop of about 250 m.
- The same tool can make a pack near Mason for field checks of control legs (AT8, AT10).
- Generate the five broken packs from `oslo-dev`.

**Tests (`swift test`)**
- GPX parsing.
- Every validator error and warning. AT1 at logic level: the five broken packs are each blocked with the right message.
- Derived bearings, turn directions and extra minutes. Return-leg derivation.
- Engine scenario tests driven by Replay:
  - AT3: every decision point passed once, in order, with a reframe signal.
  - AT4: the line switches within `branch_m` + 5 m, with no prompt, and minutes update.
  - AT5: a 20 m detour logs `off_route` within 7 s, the arrow is within ±15° of the rejoin bearing, and `on_route` follows.
  - Accuracy filter, no un-passing under jitter, GPS loss, arrival, cue timing, WoZ actions.
- JSONL lines parse, keep their field order and have monotonic `ms`. Sequence table and run sheet order.

**Exit gate:** `swift test` is green, and the iPhone build is unchanged apart from loading `oslo-dev`.

**Status (30 Nov): done.** `swift test` passes 109 tests in 6 targets, including AT1 (logic), AT3, AT4 and AT5. The app bundles `oslo-dev` and shows it as loaded in researcher mode, and its unit and UI tests still pass. Decisions and deviations, for review:

- **Dev routes follow OpenStreetMap street centrelines, not a foot-routing service.**
  - In Oslo, sidewalks are mapped as their own ways, so the FOSSGIS foot profile zigzags across the street at every junction. That would plant dozens of fake turns.
  - `tools/devpack` routes on OSM centrelines with its own shortest-path search, the way Google Maps draws a walking route. Sidewalks cost 3× their length and stay only as connectors.
  - OSM data is © OpenStreetMap contributors (ODbL); `site.json` carries the attribution.
- **`oslo-dev`:** it validates with no errors and no warnings.

  | Leg | Length | Decision points | Alternative |
  | --- | --- | --- | --- |
  | Route A (Rådhusgata → Kongens gate → Myntgata, toward Bjørvika) | 898 m | 6 | Park, through Kontraskjæret: +2 min, with the café |
  | Route B (Kronprinsesse Märthas plass → Haakon VII's gate → into Slottsparken) | 903 m | 6 | Park, a loop through Slottsparken: +3 min |
  | Practice loop | 339 m | 3 | — |

  - Both alternatives are parks. No waterfront alternative fit 2–4 min: the quay round Akershus is 1.3 km, and the walk back up through the fortress is 335 m.
  - The routes are longer than "about 750 m" so that A and B match within 10%.
- **Alternatives are whole paths.** Each one is main before the branch, then the alternative, then main after the rejoin. Progress, minutes, each bubble's own minutes and switching all measure along these paths. `along_m` in logs is along the active path.
- **Two log fields go beyond the spec table:**
  - `dp_pass` has `via`: `gps` or `woz`.
  - `route_switch` has `via`: `switch` (the 3-fix rule), `woz`, or `branch`/`rejoin`, logged when the walker enters or leaves an alternative's own section on the same path. So walking back onto main at the rejoin is logged too.
- **A zone closes only on the pass, a path change, arrival, or a clear walk back.** A clear walk back means `along` dropping `backtrackMax_m` below the zone's start. Without this, 5–8 m of GPS noise logs enter/exit/enter at a zone's edge.
- **Arrival on a loop counts only on its second half,** so the practice loop doesn't "arrive" at its start.
- **GPS loss is a state in the engine (for views).** The `gps_lost` and `gps_back` lines come from `GPSWatchdog` in StudyLog, which Phase 3's recorder uses for both conditions, so they're never logged twice.
- **Replay runs in walking time,** one fix per simulated second. ×2/×5/×10 is the app delivering the same fixes faster.
- **New settings and one new validation error,** documented in `site-pack-format.md`:
  - settings `snapAhead_m`, `speedSmoothing_s`, `standingSpeed_mps`, `altExtraMinutesMin`, `altExtraMinutesMax` and `abLengthTolerance_pct`
  - error `E-NO-BRANCH`
## Phase 3 — Researcher mode, images, logging, export (spec week 3)

**Build**
- **Import.** `UIDocumentPicker` for folders or zips, and opening a zip from AirDrop. Zips are unpacked by a small built-in reader: central directory plus deflate through Apple's Compression framework, so there is no new dependency. Installed packs are listed, with the active one shown.
- **Validation report** per leg: length, decision points with turn direction, alternatives with extra minutes, foils, and base-map areas near each alternative. Errors block a session; warnings don't.
- **Base map.**
  - Download an offline tile region covering every leg plus 300 m.
  - `AreaExtractor` drives a Mapbox map over the site bounds, calls `querySourceFeatures` on `landuse` (park, grass, wood, pitch, commercial_area) and `water`, and saves the result as `areas.json`. Compass arcs and area labels both read from it (B2).
- **Junction rendering** for every decision point on all legs, out and back, from each approach.
  - Snapshot using the method the spike chose, then `OverlayPainter` draws the approach and exit in blue with an arrowhead, and alternative arms dashed light blue.
  - Variants: round bubble (600²), full-width strip, and lock-screen image with the alternative in navy and "+N min".
  - `overrides/` images replace a point's snapshot and overlay.
  - Images are cached at `AppGroup/Images/<packSHA>/<leg>-<DP>-<variant>.png`. A progress bar shows while they render.
- **Render preview.** Step through every image beside a plain map with numbered decision points, and tick each one. The ticks persist, and a session is blocked until every image is ticked.
- **Session setup** (P01–P12, S1–S4), then the **run sheet**: practice legs in block order, then B1 out, B1 back, B2 out, B2 back.
- **Start leg:**
  - Write `leg_start`, flash the screen white for 300 ms and write `sync_flash`.
  - Keep the screen on, and start `CLBackgroundActivitySession` with the background location indicator.
- **Leg panel:** a 3 s two-finger long-press in the top-left corner, then the passcode. It offers end leg, the WoZ actions (W1–W2) and the assisted flag.
- **Recovery.** The run sheet and the active leg are persisted, and on relaunch the leg resumes in the same file with `app_restart`.
- **Simulate** (S1–S5): pick a leg, which line to take, a speed, and faults (noise σ, leave at decision point k by N m and return, stop N s, drop GPS N s). While a replay runs, live Core Location keeps running too, so iOS keeps the app alive when the phone is locked (S4).
- **Export:** the `P03-S3-YYYYMMDD-HHmm/` folder, with `session.json` (pack SHA, build, iOS version, device, settings snapshot, and per-leg metadata including WoZ counts). The folder is zipped with `NSFileCoordinator(.forUploading)` and shared through the share sheet.

**Tests**
- XCUITests on the Simulator for AT1 (UI messages), AT9 (export parses and the hash matches), AT12 (each panel action logs `woz` and flags the leg assisted) and AT13 (no path to researcher mode without the passcode).
- AT2, Simulator first: Claude screenshots the preview of every image.

**Exit gate:** Simulator tests are green. On the iPhone, import the pack from Files or AirDrop, render, preview, and export a simulated test run.

**Status (1 Dec): Simulator part done.**

- **Tests:** `swift test`, the app's unit tests (including AT9 export and recovery) and the UI tests (AT1, AT12, AT13) pass.
- **AT2** waits for real imagery: MapKit tiles don't load on this Mac's network.
- **The iPhone half of the exit gate** is Mason's: import from Files or AirDrop, render, preview, and export a simulated test run.

Decisions and deviations, for review:

- **Junction images:**
  - The MapKit snapshotter is the default, as the first source of `SnapshotChain` (4 Dec; it was behind a `JunctionRenderer` protocol). Spike #5 can still swap it for an off-screen map view.
  - If a snapshot fails, the image falls back to a plain backdrop marked "No imagery", so the overlay and variants can still be checked. Those images can't be ticked, except in test launches (`-WFAcceptPlainImages`).
  - Sizes: bubble 600 × 600 px, strip 1200 × 480 px, lock image 300 × 300 px. The lock size waits for spike #2.
  - `manifest.json` beside the images records imagery, override or plain.
- **One preview tick per junction,** covering its three variants, which the preview shows together. That's 31 ticks for `oslo-dev` instead of 93.
- **New validation warning `W-ALT-BRANCH-NO-DP`.**
  - A junction image draws an alternative's arm only at the decision point where it leaves. An alternative branching away from any decision point would appear in no image.
  - `oslo-dev` route A was changed so its alternative leaves at DP1.
- **Participant mode during a leg is a stand-in until Phase 4.** It shows the next junction's bubble, the turn and the minutes; the corner gate and leg panel are final.
- **Phase 5 pieces are stubbed:**
  - Google Maps legs log like control legs, but don't hand off to Google Maps yet.
  - Cue events are logged with `path: "none"`.
  - Lock and unlock come from protected-data notifications until spike #4 picks a detector.
- **Every leg-panel action flags the leg assisted** and counts in `fallbackCount` (AT12, W2).
- **Simulated legs run on a sped-up clock:** at ×5, `ms` in the test-run log advances five times as fast, so fixes, ticks and locks share one timeline.
  - At the end of the replay, the walker stands at the destination until the leg is ended.
  - Test runs are written to `Documents/TestRuns/` and never enter a session folder.
- **Recovery:** the session record saves the active path and passed points as they happen. On relaunch the leg resumes in the same file with `app_restart`, `ms` carries on from the leg start, and no point is passed twice.
- **Test hooks (Debug only):** `-WFRenderer plain`, `-WFAcceptPlainImages` and `-WFUITestGate`. The last exists because XCUITest can't do a two-finger long-press.
- **Checked by hand on the Simulator:**
  - The base map downloads, and `areas.json` reads 533 park, 245 water and 40 busy pieces.
  - All 93 images render at their sizes, and the overlay draws correctly: approach, exit arrow, dashed arm, and the navy arm with "+2 min" on the lock image.
  - The preview steps through every junction.
- **Open:**
  - Mapbox returns an area once for each tile it overlaps, so `areas.json` holds duplicates. That's harmless for arcs and the report, but worth merging later.
  - The preview's MapKit route line can't be seen on this Mac (no MapKit tiles). Check it on the iPhone, or switch that map to the Mapbox base map.

## Phase 4 — Participant views and transitions (spec week 4)

**Build**
- **Overview** (V1.x): a Mapbox `MapView` wrapped for SwiftUI, with the bundled style.
  - Base map: tints for parks, water and busy areas, and the streets as white lines on a light grey ground (canvas screen 1). No labels, POIs or buildings. `faintStreets` can hide the streets.
  - Lines: the route in blue and alternatives dashed light blue, drawn by the SwiftUI overlay at one width over map and imagery alike (Mapbox line layers until 4 Dec). A custom puck shows the walker's dot with a heading cone, fed from our `LocationSource`, so replay works too.
  - Camera: pitched 50°, bearing from the walker toward the destination, framed to fit the walker, destination and every alternative with a 24 pt margin plus bubble radii. It reframes only on `dp_pass`, a route switch or a tap on north.
  - Bubbles are a SwiftUI overlay placed with `mapboxMap.point(for:)`, recomputed when the camera changes:
    - Sizes: 132 / 84 / 84 / 64 pt. The next four turns and the alternatives are 1× windows onto the stage's imagery; later turns are solid-colour bubbles.
    - Each bubble had a minutes pill, and alternative bubbles a dashed ring and "+N min". Since 6 Dec only the next turn and the alternatives have one (see "Fewer pills on the overview" below).
    - The destination is a red dot with a white centre (a flag until 9 Dec), and saved places show their icon.
  - Area type words (Park, Water, Busy) are placed from `areas.json`.
  - Top bar: minutes left and arrival time. Right column: north indicator and the compass button. There is no End route button. "Arrived" and "Finding position" states.
- **Next turns** (V2.x): up to four strips stacked bottom to top, each with its minutes pill. Back button or swipe up returns.
- **Compass mode** (V3.x):
  - Inner ring (`InnerRing`; changed on 6 Dec, see "Compass ring: base map, and the turn from above" below): the base map, centred on the walker, about 60 m radius, with its bearing from the true heading smoothed over 0.3 s; while the next turn is inside the ring, that turn's picture from straight above over it. Route, alternatives and the street already walked are drawn over both, and the ring is clipped to a circle.
  - The arrow points to the engine's arrow target, relative to heading.
  - Solid outer ring: arcs for areas within a short detour by bearing (originally a 500 m circle; see 9 Dec), saved-place icons, the destination marker, and a blue turn icon at the bearing where the route leaves the inner ring.
  - Top preview sheet: the first turn outside the ring, using its strip image, with minutes. Its lower edge arcs to meet the ring, with frosted glass, a grab bar and a shadow.
  - `heading` is logged at most 2 Hz while compass mode is open.
  - Debug builds only: a heading-override slider, so compass mode can be tested on the Simulator, which has no compass.
- **Transitions** (T1–T4): one `DragTransition` controller.
  - The drag follows the finger. Letting go past 2/3, or flicking faster than a threshold, completes the change; otherwise it springs back.
  - T2: each bubble's frame and corner radius interpolate to its strip, crossfading from what the window showed to the strip image.
  - T3: the sheet edge goes from arc to straight. If the next decision point is inside the ring, its disc becomes the first strip (`RingPull`) and the arrow shrinks under it; otherwise the sheet slides to the bottom.
  - A completed change logs one `view` event with `via` (tap, back, swipe or pull). A spring-back logs nothing.
- VoiceOver labels on every bubble and button (V0.4). Colour is never the only signal (V0.2). No metres or names anywhere (V0.1).

**Tests**
- XCUITests for AT17, driving each drag past 2/3, short of it and with a flick, and checking `view` events through a test-only log tap.
- Claude in the Code tab runs simulated walks of each leg in the Simulator: AT3, AT4 and AT5 visually, plus screenshots for AT15 (online).

**Exit gate:** on the iPhone, a simulated walk at ×5 through all views, with compass mode turning smoothly as the phone turns (AT16 at the desk).

**Status (1 Dec): Simulator part done.**

- **Tests:** `swift test` passes 148 tests, including 12 for the new `ParticipantPlan` module and three new engine scenarios (below). The app's unit tests and every UI test pass, including ten new participant tests (AT17 and the heading slider) and the updated AT13.
- **Checked on the Simulator** by simulated walks, from the test-run logs and screenshots:
  - **AT3:** every leg (A and B, out and back) passes DP1–DP6 once each, in order, then arrives. The overview reframes on each pass.
  - **AT4:** walking `alt-park` on A-out switches the line 15.2 m past the branch (limit 20 m), with no prompt, and the minutes go from 10 to 11. It rejoins main once.
  - **AT5:** a 20 m detour at DP4 logs `off_route` 5.1 s after the walker is consistently out (limit 7 s), then `on_route` on the way back. Compass mode shows it. The ±15° arrow rule is checked on every off-route fix in `swift test`; the Simulator couldn't judge the angle on screen because the inner ring then had no imagery (it has had the base map since 6 Dec).
  - **AT15, online:** screenshots of the overview at every decision point of A-out and B-out show parks, water and busy areas tinted, with no labels or POIs. The offline half is the iPhone's.
- **The iPhone half of the exit gate** is Mason's: a ×5 walk through all views, and compass mode turning with the phone (AT16 at the desk). The inner ring's live Flyover discs, its scale and its line widths can only be judged there, because MapKit tiles don't load on this Mac.

Decisions and deviations, for review:

- **`ParticipantPlan`** is a new pure module in WayfarerKit. It works out what each view shows and where: bubbles and their sizes, the overview's framing points, the strips, the compass arcs and icons, area-word placement, the drag rule (⅔ or a 900 pt/s flick) and the 2 Hz heading-log gate. The SwiftUI views only draw it.
- **Overview camera:** Mapbox's `camera(for:)` left a pitched walk about two zoom levels too small. The app fits the points itself: it starts from Mapbox's flat fit, then corrects zoom and centre against where the points actually land at 50° pitch. The trial cameras are undone before a frame draws.
- **Framing margin (V1.1):** 24 pt around each bubble and its minutes pill, below the top bar, inside the safe area.
- **Mapbox attribution:** its "i" button opens links out of the app, which participant mode can't allow (AT13). It is hidden through Mapbox's `@_spi(Restricted)` option, which Mapbox allows when the attribution is shown another way. "© Mapbox © OpenStreetMap" is written beside the logo as plain text.
- **Corner gate:** the next turns' back button sits in the top-left corner (canvas screen 2), where the gate's view used to swallow every touch. The gate's long-press recognisers now sit on the window, listen only inside the corner while nothing is presented, and let touches through until the 3 s press is recognised.
- **Compass mode:**
  - The inner map is twice as tall as the ring centre is low, so the walker sits under the walker's disc.
  - The top bar shows here too, with the preview turn's pill below it (canvas screen 3).
  - The Simulator reports a heading but never sends one, so it counts as having no compass. Debug builds show the heading slider there, and the replay's course is the heading until the slider moves.
- **Next turns:** the top strip's pill sits below the back button (canvas screen 2).
- **Streets on the overview (Mason, 1 Dec):** the spec had streets hidden by default, which left the map without the edges a walker orients by. The style now draws major roads wider and streets and pedestrian streets thinner, white on a light grey ground as on canvas screen 1; paths, service roads and steps stay hidden. `faintStreets` now defaults to on, so the pilot can still try the map without them. Spec V1.2 and §6.2 are updated.
- **Bubbles (Mason, 1 Dec):** every image bubble's pill shows its turn arrow, not only the next turn's. Turns beyond the next four are 36 pt solid blue circles with the arrow inside and the minutes above, instead of 64 pt blue discs. Spec V1.3 is updated.
- **Junction images without Flyover (Mason, 1 Dec; the order changed on 4 Dec, see "One snapshot chain" below):** MapKit's Flyover tiles don't load on this Mac's network, so every image fell back to the plain grey backdrop: bubbles, strips and the preview sheet showed only the route lines. The fallback is now the site's own base map: `MapboxBackdropRenderer` snapshots the bundled style (streets, parks, water, busy areas) from the same tiles as the overview, with the same camera as the Flyover snapshot, and the overlay is placed with the snapshot's own projection. Order: Flyover, then the base map, then the plain backdrop only if the base map fails too (for example no tiles and no network within 20 s). Base-map images count as without imagery, like plain ones, so the preview still won't tick them outside test launches; in the field they cover junctions Flyover lacks. Mapbox's logo and attribution are drawn into the snapshot, where the round crop hides them on bubbles. All 31 `oslo-dev` junctions render this way in about 9 s on the Simulator. On the iPhone, Flyover imagery still comes first; AT2 checks it there.
- **Junction images zoomed in, lines to the edge (Mason, 1 Dec):** the camera distance default went from 180 m to 100 m, so a bubble shows just the junction and its street edges, about 70 m across; it stays a `site.json` setting to tune against real Flyover on the iPhone (AT2). The base-map and plain stand-ins now take the same camera, so every renderer frames alike. The overlay used to stop 60 m from the junction, often inside the picture. `overlayArm_m` is now 250 m and the painter cuts each line where it leaves the picture, so the approach, exit and alternative arms run to the edge (on a bubble, into the round crop). The approach stops short of where the tilted camera stands, since points behind it can't be placed. The arrowhead that marked the cut end is now a white chevron on the exit line, as on canvas screen 1, and the lock image's "+N min" sits along its arm inside the picture. Strips use the same camera, so they zoom in too.
- **Overview bubbles line up with the map (Mason, 1 Dec; replaced on 4 Dec by 1× windows, below):** the spec had each bubble as its own image along the approach, so its streets pointed a different way and were seen at a different angle from the map around it. Now:
  - The overview camera faces from the last decision point passed (or the start) towards the destination, instead of from the live GPS fix. That is where the walker is when it reframes, and it makes the camera's direction for each stretch of the walk known at import.
  - At import, each turn gets a bubble image for every stage where it is one of the next four (plus one, for the moment between reaching a point and passing it), looking the overview's way at its tilt (`overviewPitch_deg`, 50°). Alternatives' first junctions get one for each stage before their branch. `oslo-dev` has 113 of these beside its 31 junctions' own images; they render in about 10 s on the Simulator from the base map. Flyover snapshots on the iPhone will take longer, likely a few minutes per pack.
  - On screen, the overview measures the map's view at each bubble (where 5 m east and north land) and bends the picture to it, keeping its area and zooming just enough to fill the circle. That takes out the perspective left over from the bubble's place on screen, so streets carry on across the rim. The morph to the next turns straightens the picture as it grows into the strip.
  - Strips, the preview sheet and lock images stay along the approach, as the walker will see the junction. The preview shows each junction's stage bubbles in a row; one tick still covers the junction.
  - A pack rendered before this falls back to the junction's own bubble, bent the same way. That lines up only near the bubble's centre, so re-render older packs.
- **Overlapping bubbles fuse (Mason, 2 Dec):** close junctions put bubbles on top of each other, each with its own ring. Rings are now drawn in a layer under every bubble's picture, with one shared shadow, so where bubbles overlap the upper picture covers the rings between them and the group reads as one shape with a single outline. Pills no longer hang above their bubble regardless: `PillPlacement` (ParticipantPlan) puts each just outside its own circle, trying above first and then swinging round to either side and below, clear of every bubble, of the pills already placed and of the screen edge; the nearest turn chooses first. Pill sizes come from their font before drawing. Area words step aside for bubbles and pills. Spec V1.3 is updated.
- **Overlapping turns share one capsule magnifier (Mason, 3 Dec; the capsule stays, the magnifier went on 4 Dec, below):** fused bubbles were still separate magnifiers stacked on each other, each centred on its own junction at its own zoom, so a corner seen in two of them showed up twice, a little apart, and the upper picture hid the lower one's route. Mason's hypothesis is that turns in sequence read as one continuous affordance, so a run of overlapping turns now becomes one capsule (`CapsulePlan`, ParticipantPlan):
  - Its axis runs from the first turn to the last. It has one centre (the middle of the axis on the map) and one zoom: the first turn's, so the nearest turn looks as its own bubble would, unless that makes the capsule longer than 2.6 times that first bubble (or wider than the screen); never less than the map's. Each turn sits where that zoom puts it, so the turns spread out along the capsule, and its pill moves round it as before.
  - The picture is a single render of the whole capsule from the overview's stage camera at that zoom, with the route from before the first turn to after the last, so the blue line runs through unbroken and out to the rim. It is placed with the projection measured from the renderer (where 5 m east and north of its centre land), not an assumed camera, so the same code lines up Flyover and the base map. If a renderer's camera comes out at another scale than asked (Flyover's isn't Mapbox's), it is taken once more from the corrected distance so it still covers the capsule.
  - Capsules depend on where the overview puts the turns, so they can't be rendered at import. `CapsuleStore` renders them when needed, one at a time, and keeps them in memory and on disk (Caches/Capsules). At each reframe the overview lays out, under trial cameras set and undone before the next frame draws, the capsules it shows now, those it will show when the walker reaches the next turn (the turn leaves the overview a few seconds before the engine counts it as passed, and the next one grows), and those after the pass. They are requested in that order; anything no longer wanted is dropped from the queue. A picture taken from a slightly different camera is reused while it still covers the capsule within 15% of the scale wanted, so a capsule fetched ahead serves when its stage comes even though the walker has moved on a little. On a 10× A-out walk with the base map, the capsules fetched ahead were the ones shown at three of four passes; at the fourth, two turns that just touched under the predicted camera just missed under the real one (framed from where the walker was when the pass registered), so one render went unused. Until a capsule's picture is ready, its turns' own bubble pictures stand in.
  - The route's two halves in a picture (before and after the junction, or the capsule's middle) now get both white casings before either blue, so neither notches the other where they meet. This applies to every junction image; existing packs keep the notch until they're re-rendered.
  - Tapping anywhere on a capsule opens the next turns; VoiceOver reads it as one button with its turns in order ("…, then …"). Turns beyond the next four, the destination and alternatives still fuse the old way.
  - Still to judge on the iPhone: whether a capsule reads as one sequence with real Flyover imagery, and how long a Flyover capsule takes to render (each is one snapshot, about the size of the capsule).
- **Overview windows at 1× (Mason, 4 Dec):** a magnified bubble could never quite line up with the map around it: its streets met the rim at another scale, so the eye had to find its place again at every glance. Mason chose 1×: each window shows the same ground as the map, in imagery, at the map's scale and angle, so window and map read as one picture. At the overview's scale (about 0.9 pt/m) the next turn's window shows about 146 m across, against 67 m at the old 2.2×. A lens magnified at its centre and 1× at its rim was mocked and set aside, since it bulges the ring; capsules stay, as one stadium reads cleaner than circles cutting into each other.
  - `StageImagery` takes one picture per stage from the overview's own camera: Mapbox Satellite with the exact camera, or Flyover looking at the view's centre at the overview's tilt, measured and taken once more at the corrected distance if its scale is more than 10% off. Each picture keeps four ground points and where they landed in it. The overview maps the picture onto the screen through where the map puts those points now (`Homography`, ParticipantPlan), so it is exact for the ground whichever camera took it, and it moves with the map while the camera eases. The picture being left stays underneath during the ease, where it covers ground the new one doesn't.
  - A stage's camera is fitted from points that stay the same through the stage (`OverviewPlan.framing`: the last point passed or the start, the destination, the turns ahead and the alternatives not yet branched; the walker only when off the route), so the next stage's camera is known before the pass. At each reframe the overview asks for this stage's picture and the next one's. A test checks that the framing holds through each stage on every leg and equals the prediction made before the pass; at all four passes of a 10× A-out walk, the stage predicted before the pass was the one shown, and a relaunch reused the cached first stage. Pictures are kept in memory (four) and on disk (Caches/Stages, JPEG), keyed by everything the camera is fitted from.
  - Capsules are now bigger windows: a stadium from the first turn to the last, as wide as the first turn's window or wider for a turn off the axis, with every turn where the map puts it. Which turns fuse is decided under the camera the map is easing to, and a window the capsule touches joins it.
  - The route and alternatives moved from Mapbox line layers to the SwiftUI overlay, so a line keeps one width through a window (Mapbox thins lines with distance; the imagery doesn't). Each window's turn has a white chevron just past it on the route.
  - Rings are only rings now (white next to the window, then blue), so a window without imagery shows the base map. The morph to the next turns starts from what the window showed, enlarging with it while the strip fades in.
  - Gone: the stage bubble images rendered at import (113 for `oslo-dev`), per-capsule pictures (`CapsuleStore`), the bend to the map's local view (`BubblePicture`) and the preview's row of stage bubbles.
  - Blank pictures are rejected. On the development Mac, MapKit doesn't fail a Flyover snapshot whose tiles never come: it returns a plain green gradient with the Maps logo, which filled every window. A picture now needs some detail (the median brightness spread over 10 × 10 blocks of a 60 × 120 copy at least 3 of 255; the blanks measured under 1, Mapbox Satellite over Oslo 35–45), or the next source stands in.
  - Found on the way: the overview's camera was fitted before the safe area settled, with the wrong padding, so the first stage got a camera (and a cache key) of its own. It now fits again whenever the map's size or padding changes.
  - Still to judge on the iPhone: Flyover in the windows (its buildings lean as seen from MapKit's camera, which a ground mapping can't change), how long a Flyover stage picture takes, and whether 146 m across is legible enough at the next turn.
  - Follow-up: stage pictures are fetched online while walking, and Flyover and Mapbox Satellite both need the network. Before the field, warm the cache on the study phone by simulating each leg once, or add a "prepare overview imagery" step beside the base map's.
- **One snapshot chain (Mason, 4 Dec):** after the 1× windows, the overview showed Mapbox Satellite while the next-turn strips, the compass preview sheet, the bubbles and the lock image still showed the base map: junction images had their own fallback (Flyover, then the base map, then plain) and no blank check, so a blank Flyover picture would have been kept too. Mason asked for one design, so every picture of the ground now comes down one list, `SnapshotChain` (`Images/Snapshots.swift`): Flyover, then Mapbox Satellite, then the base map, then the plain backdrop.
  - Flyover and Satellite must pass the blank check; the base map isn't checked (it has wide plain areas by design) and the plain backdrop can't fail. Each source has a timeout (Flyover 20 s, Mapbox 30 s).
  - The overview's stages stop at Satellite, since its windows show the live base map without imagery. Junction images go on to the plain backdrop, so the overlay can always be checked.
  - One camera type serves both. The overview passes its exact padded Mapbox camera; a junction's is centred on it along the approach, with the distance turned into a zoom as before. Flyover is measured against the camera's scale and taken once more if it is more than 10% off, for junction images as for stages, so Flyover and Satellite frame a junction alike.
  - Satellite counts as imagery, so the preview can tick it; the base map and plain still can't be ticked outside test launches. The researcher's images list and preview show each junction's source and why the sources before it failed, the status line counts the junctions not from Flyover, and the tick's wording no longer says "in 3D", which Satellite isn't.
  - The manifest records each junction's source. Images rendered before this have none and count as not rendered, so packs must be rendered again (the session start lists it).
  - `-WFRenderer` now names where the chain starts (`satellite`, `basemap`, `plain`; `mapbox` still means `satellite`), the same for windows and junction images.
  - On the Simulator, with no flag, all 31 `oslo-dev` junctions came from Satellite after Flyover came back blank, and the next-turn strips showed Satellite like the windows.
  - Mapbox's attribution is drawn into each Satellite picture, small in a strip's corner; the round crop hides it on bubbles, as it did for the base map.
- **The walker's dot stays on the road (Mason, 2 Dec):** simulated walks add 5 m of GPS noise on purpose (spec S3), drawn fresh each second, and the dot was drawn at the raw fix, so it jumped off the road and back. The engine already snaps every fix to the route; the dot now does too. `WalkerDot` (ParticipantPlan) puts it on the route at the engine's distance along, smoothed over `positionSmoothing_s` (2 s), never stepping back unless the walker is really `backtrackMax_m` behind, and never running ahead faster than twice walking pace. Off the route it shows the smoothed fix, so a detour is visible. It glides between fixes, and compass mode centres on the same point. 
- **Snapping keeps to the walker's stretch (Mason, 2 Dec):** where a route doubles back close to itself (route B's zigzag and hairpin, the practice loop), the engine snapped a noisy fix to whichever point was nearest within its 50 m look-ahead, which could be the stretch alongside, up to 63 m ahead; it then stayed ahead for up to 11 fixes, since it may not step back more than 15 m. Minutes and passes jumped with it. A fix now snaps where its distance plus `snapContinuity` (0.5) × its jump from the walker's expected place is least (`Polyline.project(_:within:expecting:weight:)`). Over 10 noisy walks of each leg, fixes more than 15 m off fell from 200 to 45 on B-out (3% to 0.7%), 145 to 24 on B-back and 78 to 27 on the practice loop, and the worst from 63 m to 32 m; the rest is B's zigzag, where stretches 16 m apart run side by side and one fix is truly ambiguous. A first attempt (look only just ahead first) stuck on the near side and broke a switch test; it was dropped. Weight 0.7 cut strays further but made the engine lag the walker. New test: those bounds on every leg.
- **Taps reach the bubbles again (2 Dec):** since the bubbles fused, pills sat in their own layer above the bubbles and caught taps without acting, so where a crowded group left a pill over a bubble, tapping there did nothing (AT13 caught it on B-out). Tapping a pill now opens the next turns like its bubble, and the walker's dot and the area words ignore touches. The two AT17 flick tests now flick over a slightly longer distance, still short of two thirds: XCUITest's shorter flick reached SwiftUI right at the 900 pt/s threshold and failed about one run in three.
- **Compass pull, rebuilt (Mason, 2 Dec; the first phase changed on 4 Dec, below):** the pull to the next turns used to slide every strip down from the sheet's edge, fading in, each starting from its round bubble picture stretched across a strip, so it looked blown up. The sheet itself showed its strip picture stretched to the full screen height with only the top 280 pt visible, so the junction and its blue route sat hidden behind the ring. Now the sheet's picture is framed to the sheet, and the pull is its own morph (`compassPull`): the preview fills the section above the descending edge (its arc straightening over the first third, `PullSheetShape`), then settles into its strip while the strips above it slide down from the top edge, stacked on it; turns inside the ring (rare) rise from the bottom, and the ring still becomes the first strip when the next turn is inside it. No fading. Spec T3 is updated. Small: the top bar and compass button are covered by the preview from the start of the pull rather than fading out.
- **Compass pull: uncover while zooming out (Mason, 4 Dec):** the preview used to fill the growing section above the descending edge by stretching its picture, so it zoomed in by about half before settling into its strip. The strip's picture ends where the sheet does, so there was nothing more to show. Now:
  - Each junction gets a fourth image, the sheet picture (`sheet`, 2 × 1.3 of `size_px`): the strip's camera with the view carried on downwards, with the junction where the strip has it and at the same scale (Mapbox padding; Flyover moves its camera back along the heading by as far as the picture shows ground beyond the junction at that height). Its lines are as wide as the strip's, and its chevron sits where the strip shows it. On the study phone it reaches just above the walker's disc.
  - The sheet shows it at rest, framed as before, with the rest of it under the ring. A first version uncovered the whole picture without zooming and only then zoomed out; Mason asked for the zoom-out to start with the drag and for one smooth change. Now everything follows the finger linearly from the start: the picture's place and scale go from the sheet's to the strip's, the box it shows goes from the whole picture (less what the arched edge hides) to the strip's place, and the edge straightens. The picture's top always meets the box's top, and the box never runs past the picture's sides or bottom, so it only ever uncovers. The strips above slide down from the top stacked on it. Below 2/3 the pull still springs back.
  - The strip, the sheet picture's top, fades in over the last fifth, when little of the sheet picture below it still shows. Mapbox ties its perspective to the picture's height, so the sheet picture's top is a little flatter than the strip; the fade covers it.
  - A pack rendered before this has no sheet pictures: the strip stands in, and its bottom meets the box's bottom the same way. Images need rendering again anyway (one snapshot chain, above). With Flyover, the junction lands where it should, at a slightly smaller scale (the camera is a little further from it); still to judge on the iPhone.
  - The researcher's preview shows the sheet picture under the strip, since participants see it.
- **Compass ring: base map, and the turn from above (Mason, 6 Dec; the turn's picture became a disc on the map on 11 Dec, below):** the inner ring was a live MapKit view with realistic satellite imagery, which came up as a flat olive disc on the Simulator, since MapKit tiles don't load on this Mac, and which would need mobile data in the field. Mason asked for the plain map away from a turn and the turn's overhead picture, or its satellite fallback, while the turn is inside the ring (the ring is then that turn's bubble). Now (`Participant/Compass/InnerRing.swift`):
  - Away from a turn: a Mapbox `MapView` with the overview's bundled style, so it works offline, heading-up, at the ring's scale (`innerRadius / compassRadius_m` points per metre), padded so its centre is the ring's. It fills the screen and is clipped to the ring as before.
  - At a turn (`CompassPlan.ringTurn`: the next decision point while it is within `compassRadius_m`): one picture per decision point, from straight above, north up, centred on it, reaching twice `compassRadius_m` around it, so it fills the ring from anywhere the walker can be while it shows (about 1,150 pt square on the study phone, at 2 px per point). It comes down the `SnapshotChain` as far as Mapbox Satellite, like the overview's stages, and is kept by a second `StageImagery` (`Caches/Rings`, three in memory). It is mapped onto the ring through four ground points, as the overview's pictures are, and crossfades in over 0.4 s. Until it is ready, or if neither source can be had, the base map shows.
  - The shell asks for the next two turns' pictures whichever view shows, so they are usually ready before compass mode opens.
  - The route and the alternatives still ahead are drawn over map and picture alike, on white casings as in the overview, with the street already walked in grey. They use the ring's own projection (walker at the centre, heading up), which matches Mapbox's to well under a point within the ring.
  - Mapbox's logo and the attribution, as text, sit centred under the walker's circle. A picture covers the logo while it shows; the text stays. On the Simulator the Debug heading slider covers both.
  - The pull to the next turns with the turn inside the ring (T3) used to start the first strip as the turn's bubble picture over the walker's circle, at full strength, so the arrow vanished as soon as a finger touched the sheet (Mason, 6 Dec). The strip now starts from the inner ring's circle, unseen, and fades in over the first half of the pull as it moves to its place, while the pointer shrinks under it. The same goes in reverse on the way back. Also, SwiftUI doesn't call a drag's `onEnded` when the system cancels it, which would leave a pull or swipe-back where the finger last had it: the shell now lets go of it then, as if lifted without a flick.
  - Checked on the Simulator with `-WFRenderer satellite` on A-out: the base map shows with the route along its streets, the ring changes to DP1's Satellite picture once the walker is within 60 m (the route follows the pavement and the left turn in it), and back to the base map after the turn. On the iPhone, Flyover comes first, and AT16 judges it there.
- **Fewer pills on the overview (Mason, 6 Dec):** with a pill on every turn window, the destination and each alternative, the overview had too many minutes and arrows. Now only the next turn has one, with its arrow and minutes, and each alternative keeps its "+N min" (`Bubble.pill`), all still placed clear of the bubbles by `PillPlacement`. The other turn windows show no arrow; the turns beyond the four windows keep theirs inside their solid circle. The destination's minutes are in the top bar, and in its own pill once it is the next turn (see the next entry). The next turns view, compass mode and the VoiceOver labels are unchanged.
- **The destination as the last turn (Mason, 6 Dec):** the destination now gets a turn's pictures and a turn's place in every view.
  - `RouteLeg.destinationPoint` is a decision point at the destination, approached along the end of the main route, going straight on; it isn't in `decisionPoints`, so the engine never passes it. `OverviewPlan.upcoming` ends with it (at the active path's end) until the walker arrives, and the overview, next turns and compass mode all read their turns from there.
  - Its pictures (`<leg>-destination-{bubble,strip,sheet,lock}.png`, override `overrides/<leg>-destination.png`) look along the way in; `OverlayPainter` draws the way in, dots on from the route's end to the waypoint, which validation lets lie up to `arrival_m` off, and the destination's marker. The preview lists it as "Destination", so the researcher ticks it like a junction.
  - Overview: among the next four turns it is a window with a red ring and the destination's marker, sized by its place (132, 84 or 64 pt), and joins a capsule with the last turn's window if they touch. Beyond the four it is a 36 pt solid bubble, the size of the solid turns (Mason, 9 Dec; it was 64 pt). Once it is next, its pill shows the destination's dot and its minutes.
  - Next turns: its strip comes after the last turn's, with the destination's dot in its pill. Compass mode: the preview sheet shows it once no turn is left outside the ring, and within 60 m the ring shows its picture from above, with the marker and the dotted last stretch.
  - Tests: `theDestinationIsTheLastTurn`, `theDestinationIsAtTheEndOfTheActivePath` and `theDestinationGetsItsOwnPictures`; the bubble and spec counts changed with it. Checked on the Simulator on A-out and the practice leg.
  - **One mark for the destination (Mason, 9 Dec):** the destination is the red dot with a white centre everywhere, as compass mode's ring already showed it (`DestinationDot`): the overview's solid bubble and the marker in its window, its pill, the ring's marker, its pictures and the researcher's preview. The flag that the first version drew in these places is gone. "Arrived" and "No more turns" keep their flag: they mark arriving, not the place.
  - **The destination always on compass mode's ring (Mason, 9 Dec):** it showed only within `compassArcRange_m` (500 m), so A-out started without it. It now shows at any distance (`CompassPlan.icons`). Icons at nearly the same bearing overlap by rank (`RingIcon.layer`): the turn icon on top, then the destination, then saved places (Mason, 9 Dec: no stepping aside). On the Simulator, A-out's start shows the dot about 880 m out.
  - **Area arcs by detour, one kind each way; anchors always (Mason, 9 Dec):** at A-out's start, water and busy arcs closed the whole ring and hid the parks. An area counted if one vertex was within 500 m, and then its arc spanned every vertex: the fjord, one polygon reaching 53 km, took half the ring. Kinds were stacked in one band, so busy and water painted over parks. Now:
    - **Reach:** `CompassPlan.Reach`, the places with walker → place → destination at most the rest of the route plus `compassDetour_min` (5) of walking, an ellipse with the walker and the destination as its foci. It reaches 200 m behind the walker and past the destination, and the route ahead is always inside.
    - **Clipping:** each outline edge is cut to the ellipse (`Ellipse.clip`, in a flat `LocalFrame`), and an arc is the bearings of what is left, so a concave shape no longer fills the gap between its arms.
    - **One kind each way:** `CompassPlan.areaRank` park, water, busy; the area the walker stands in fills what is left. Arcs come lowest rank first, the drawing order.
    - **Anchors:** saved places now show at any distance, like the destination.
    - Tests: `theReachLooksAheadNotBehind`, `onlyThePartWithinReachCounts`, `oneKindInEachDirectionByRank`, `theAreaYouStandInFillsWhatIsLeft`, `theRouteAheadIsAlwaysWithinReach`, `theAnchorsAreAlwaysOnTheRing`. On the Simulator, A-out's start shows a park arc ahead-right, short water arcs and clear gaps.
- **Compass ring: one map, with each turn's picture as a disc on it (Mason, 11 Dec):** the whole ring changed from base map to the turn's picture as the turn came within 60 m, and back once it was passed: an abrupt swap of everything the walker was looking at. Mason asked for one map with the turns' pictures as parts of it, as the overview's windows are, except that a disc keeps its size as the walker goes, and Flyover seen from straight above the walker, true to its perspective as they walk through, while Satellite stays one flat picture.
    - **Discs:** `CompassPlan.sections` lists each decision point on the active path, and the destination, while its disc of `compassPreview_m` (60, a new setting) reaches into the ring (within `compassRadius_m + compassPreview_m`), turns already passed included, nearest first. At 60 m the walker enters a turn's disc just as the turn comes inside the ring, as the old picture began, and at the turn the disc fills the ring.
    - **Drawing** (`RingSectionsLayer`): white and blue rings (red for the destination, with its marker) under the imagery, as the overview's windows, so overlapping discs read as one shape; then the imagery clipped to the discs; then the route lines over everything, as before. Only each picture's fade is animated: an animation over the whole layer eased the rings towards the walker's new place while the imagery's outline jumped there, leaving them 10 pt apart at ×10.
    - **Satellite:** the turn's picture (`RingShots`) is now the disc's width plus 4 pt (about 590 pt square, 2 px per point; it was 1,150 pt), mapped onto the ring through four ground points as before, so it turns and slides with the map and never changes.
    - **Flyover:** a turn's picture coming back from Flyover means Flyover can be had there. The disc then shows a live `MKMapView` (`RingFlyoverView`, realistic elevation, no labels, no touches), a square around the ring centred on it, its camera straight above the walker, heading up, clipped to the Flyover discs. MapKit doesn't give its field of view, so the first update measures the points per metre it got and sets the distance that gives the ring's: on the Simulator, 6.01 → 4.824 pt/m exactly, the walker at the view's centre. The picture stands in until the live view has drawn imagery. MapKit reports a full drawing even when its tiles never came (plain green on this Mac), so the drawing is measured as the snapshot chain measures snapshots (`SnapshotChain.detail` ≥ 3, at most every 2 s): the green measured 0.4–0.6 and the picture stayed. The live view needs mobile data in the field; without it the disc keeps the Flyover picture taken above the turn.
    - **Requests:** the shell asks for the discs on the ring now, then the next two turns; five pictures are kept in memory.
    - **Attribution:** "© Apple" joins the text while a Flyover disc shows; the text turns white over imagery.
    - Tests: `sectionsAreTheTurnsWhoseDiscReachesTheRing`. Checked on the Simulator with `-WFRenderer satellite` on A-out: DP1's disc comes in at the top of the ring, the walker walks into it, and it stays round them after the turn, with the route continuous across its edge. With the live view forced on, it sat in the disc, clipped to it, and its blank tiles were refused. On the iPhone: whether `drawHierarchy` captures the live Flyover (if not, the disc keeps the picture), and how the perspective looks while walking.
- **Ring to strip: the turn's disc carried into its strip (Mason, 11 Dec):** pulled down while the next turn was inside the ring, its strip picture faded in over the ring as a circle, starting from nothing, so the picture seemed to come out of thin air. Now the turn's disc goes from the ring to the strip's place (`RingPull`), taking the picture already there with it.
    - **Camera:** `PullCamera` goes from the ring's projection (straight above the walker, heading up, the ring's scale) to the strip's own camera (over the junction, along the approach, tilted `snapshot.pitch_deg`, the strip's scale where it fills its place). Target, heading (the short way round), tilt and screen point move with the finger; the scale changes by the same factor at each step. Its focal length is the strip's, from Mapbox's camera standing 1.5 view heights away (`SnapshotCamera.standoff`), so tilting it looks as the strip does. Lines are cut where they come within a fifth of the target's distance of the camera.
    - **Drawn through it:** the disc's flat picture (by its four ground points, as on the ring), its white and blue ring, the route lines (`RingLines`, now over any `GroundProjection`) and the destination's marker, clipped to the disc and to an outline going from the ring's circle to the strip's rounded rectangle. The pointer is drawn over it, shrinking as before, and the strip fades in over everything from halfway, kept on the junction as the camera brings it there, rotated and scaled to match. While the pull is under way the ring leaves that disc out (`InnerRing.lifted`), so the map shows where it was instead of a second copy.
    - **Live Flyover:** the glide uses the turn's Flyover picture, as the live view can't move with it; it was taken above the turn, not the walker, so the start can differ slightly from the live view. Before the disc's picture is ready, the pull fades the strip in as before.
    - Checked on the Simulator with `-WFRenderer satellite` on A-out at DP1, holding the pull at fixed points: at 0.02 nothing changes from the ring; at 1, with the fade turned off, the disc's picture and route land on the strip's junction, zigzag and buildings within a few points. The morph layer centres fixed-size pieces in a stack taller than the screen, which put the strip 31 pt low (half the top safe area), so `RingPull` places itself by its centre as the other pieces do.
- **Not built from the canvas yet:** the speaker button (cues are Phase 5) and the north needle in compass mode, which the spec doesn't ask for.
- **Test hooks (Debug only):** `-WFUITestLog` shows the last `view` events for the AT17 tests. `-WFSimLine` and `-WFSimLeave` choose the auto-sim's line and a detour, for AT4 and AT5. `-WFRenderer satellite` and `-WFRenderImages` render the junction images at launch without trying Flyover first (`basemap` and `plain` start further down the chain).
- **Bugs the walks found in earlier phases, fixed:**
  - **Line flips at the rejoin (engine, Phase 2):** with GPS noise near the end of an alternative, the logged line went main ↔ alternative eight times in about 20 s. Each `route_switch` is a study measure. Walking across a section's end now counts once the furthest point reached is `branch_m` past it, so the line only moves forward on foot. Path switches also no longer happen within `branch_m` of where two paths meet again, where they share a street. New test: 20 noisy walks of each leg's alternative log exactly one switch in and one rejoin.
  - **"Leave at a decision point" stayed on the route (replay, Phase 3):** the detour always stepped right of the course read at the decision point, which at a corner is already the next street. It could walk down the route or onto an alternative, so no `off_route` came. The course is now the way the walker came in, and the detour goes straight on, left or right, whichever ends farthest from every path. New test: leaving at every decision point of every leg goes off route and back.
  - **Simulated logs out of order (app, Phase 3):** fixes were stamped up to a second (times the speed) before the events they caused, because the replay's start was read before its task began. Both are now read together; events land within 0.1 s of their fix. Only test runs were affected: live fixes are stamped on arrival.
  - **Alternatives offered after their branch (engine, Phase 2):** whether an alternative was still ahead was judged from the walker's position on the alternative's own path, which stops updating once the walker is away from it. B's alternative leaves at DP6, so its "+3 min" bubble and dashed line stayed up to the destination. It is now judged on the path the walker follows: ahead until they pass its branch. New test on every leg.
  - Small: the solid bubbles for turns beyond four were see-through, area words could sit on the attribution or under the top bar, and on arrival the top bar said "1 min" (minutes never go below 1); it now says "Arrived".
- **AT13 checks the buttons a participant can reach.** Mapbox's hidden ornaments (compass, attribution) stay in the UI-test element tree but can't be touched, so the test skips buttons that aren't hittable.

## Phase 5 — Lock screen, cues, control legs, background (spec week 5)

**Build**
- **Live Activity:**
  - `ContentState` carries `dpId`, `imageName`, `minToTurn`, `minLeft`, `arrival`, `progress`, `glyph`, `altExtraMin` and `arrived`. The widget loads the image from the App Group.
  - Lock-screen layout from the canvas. The Dynamic Island shows only minutes and the turn glyph.
  - The image updates on `dp_pass` or a route switch. Minutes update when the whole-minute value changes, at most every 30 s. Each update logs `la_update`.
  - The activity starts and ends with the leg.
- **CuePlayer:** the path the spike chose, with the other one as fallback. Logs `cue` with `path`. The arrival vibration fires once.
- **ControlLeg:**
  - Check Google Maps is installed with `canOpenURL(comgooglemaps://)`, then log `leg_start` and `sync_flash`.
  - Open the walking-navigation link to the leg's destination (the base on the way back) and log `gmaps_open{url, ok}`.
  - If Google Maps is missing or the link fails, show an error on the run sheet and don't start the leg (G1).
  - While Google Maps is in front, `LegRecorder` keeps logging in the background.
- **BatteryMonitor** every 60 s. **LockMonitor** uses the detector the spike chose. `app_state` is logged on every foreground/background change.

**Tests on the iPhone** (Mason in Xcode, results back to the Code tab)
- AT6: an 11-minute simulated leg with the phone locked.
- AT7: 10 lock/unlock cycles.
- AT8: a control leg on a pack near Mason.
- AT10: camera sync.
- AT14: a full simulated session on battery, ending with at least 40%.

**Exit gate:** every Simulator test passes, and AT6, AT7, AT8, AT10 and AT14 pass on the iPhone. The app is feature-complete on the Oslo dev pack.

## Phase 6 — First real site pack and field readiness (once the study site is chosen)

- Build the real pack with `tools/devpack` from the chosen routes: Google Maps' default walking route traced as `main`, decision points hand-marked. Import it, check the validation report, render, and tick every image.
- On the iPhone at the site:
  - AT2: images in photorealistic 3D, with no names and the arrow on the right exit.
  - AT11: all four legs walked.
  - AT15: the base map works offline.
  - AT16: compass mode at 5 junctions.
- Tune `site.json` thresholds (no rebuild needed). Install the pilot build (Release configuration).

---

## Verification

**Commands (written into CLAUDE.md)**
```bash
swift test --package-path Packages/WayfarerKit
```
```bash
xcodegen generate
```
```bash
xcodebuild -scheme Wayfarer -destination 'platform=iOS Simulator,name=iPhone 16 Pro' build test
```

**Acceptance tests, by where they run**

| Where | ATs |
| --- | --- |
| `swift test` (logic) | AT1, AT3, AT4, AT5, plus engine, validator and logger units |
| Simulator: XCUITest and Claude tapping through | AT1 UI, AT2 (first pass), AT9, AT12, AT13, AT15 (online), AT17 |
| iPhone at the desk (Xcode) | spike, AT6, AT7, AT14, AT16 (bench) |
| iPhone in the field | AT8, AT10 (any pack near Mason); AT2, AT11, AT15 offline, AT16 at the study site |

**Installing on the iPhone (end of every phase).**
1. Run `xcodegen generate` and open `Wayfarer.xcodeproj`.
2. Under Signing & Capabilities, choose your Personal Team for both targets. Confirm the App Group and Background Modes (Location). Live Activities is only an Info.plist key.
3. Select the iPhone and Run. On first install, trust the developer profile on the phone.
4. From Phase 5 on, use the Release configuration for anything walked outdoors.
5. Re-run from Xcode at least every 7 days, because free-team builds expire.

## Risks most likely to change the plan

- **Lock event lag (AT7):** iOS may report a lock about 10 s late. The spike picks a detector that meets the 1 s target, or the spec falls back to counting locks from video.
- **3D snapshots:** they may render flat, or `point(for:)` may be wrong under pitch. Fallbacks: an off-screen `MKMapView` render, and per-point override images.
- **Mapbox offline with a bundled style:** if it doesn't work, the style moves to a Studio URI.
- **Locked vibration:** falls back to a plain local notification. A Focus mode would silence it, because Time Sensitive isn't available on a free team. If neither path vibrates reliably while locked, joining the paid program ($99/yr) unlocks Time Sensitive; nothing else in the plan needs it.
- **Free-team expiry:** if a build expires mid-session, the leg is lost. Re-install from Xcode the day before each session week, and add "build installed within 7 days" to the session checklist.
- **Pack format:** it may differ from the config tab once that is available. The format is isolated in the `SitePack` module and `docs/site-pack-format.md`, so the change stays local.
