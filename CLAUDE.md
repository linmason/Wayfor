# Wayfarer (repo: Wayfor)

This is an iOS prototype for a paired-walk field study. It is compared against Google Maps turn-by-turn walking navigation.

## Read first

- `docs/build-plan.md`: the approved plan, phases 0–6. Work through it in order and keep the phase status below up to date.
- `docs/Wayfarer-MVP-Build-Spec.md`: requirements (V*, T*, B*, G*, S*, W*) and acceptance tests AT1–AT17 (§11).
- `docs/site-pack-format.md`: the site-pack contract (derived; reconcile with the config tab once it is available).
- `docs/Wayfarer-Study-Plan.md`, `docs/Wayfarer-Birds-eye-Fork-design.pdf`: study context and design canvas (screens 1–4).

## Phase status

- [x] Phase 0: docs, plan, format and this file committed
- [x] Phase 1a: scaffold, app shell, Diagnostics screen; Simulator spike checks #5 (Flyover snapshots) and #9 (Mapbox online/offline). #9 passed. #5 was inconclusive because MapKit tiles don't load on this Mac's network; re-run it with Phase 1b.
- [ ] Phase 2: WayfarerKit core logic + Oslo dev pack + broken packs
- [ ] Phase 3: researcher mode, junction images, logging, export
- [ ] Phase 4: participant views + transitions
- [ ] Phase 1b: iPhone spike (#1–4, #6–8, plus a #5 re-run) once the phone is registered → record results in `docs/spike-results.md`. **Must be done before Phase 5.**
- [ ] Phase 5: Live Activity, cues, Google Maps control legs, background
- [ ] Phase 6: first real site pack, field readiness

## Layout

- `project.yml`: XcodeGen spec. The `.xcodeproj` is generated and git-ignored; never hand-edit a `.pbxproj`.
- `Config/Base.xcconfig`: bundle IDs, team and App Group. `Config/Secrets.xcconfig` is git-ignored and holds `MAPBOX_TOKEN = pk.…`.
- `Packages/WayfarerKit`: pure Swift logic, in the modules GeoKit, SitePack, NavEngine, StudyLog, Replay and ControlLeg.
- `App/Wayfarer` (SwiftUI app), `App/WayfarerWidgets` (Live Activity), `App/Shared` (code built into both).
- `App/Wayfarer/Researcher/Diagnostics`: the week-1 spike runners, one per check (#1–9). Results are recorded in `docs/spike-results.md`.
- `App/Wayfarer/BaseMap/wayfarer-base.json`: the bundled Mapbox style (Streets v8, tints only).
- `SitePacks/oslo-dev`, `SitePacks/broken/*`: development data only. `tools/devpack`: pack builder.

## Commands

```bash
swift test --package-path Packages/WayfarerKit
```
```bash
xcodegen generate
```
```bash
xcodebuild -scheme Wayfarer -destination 'platform=iOS Simulator,name=iPhone 16 Pro' build test
```

Scheme: `Wayfarer`. Test targets: `WayfarerTests` (unit, needs the app) and `WayfarerUITests`.

Xcode 27.2 doesn't create an iPhone 16 Pro Simulator (the study phone), so create it once:

```bash
xcrun simctl create "iPhone 16 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-2
```

Launch arguments for Simulator automation (Debug builds only):
- `-WFPasscode 000000`: sets the researcher passcode.
- `-WFInstallPack oslo-dev`: installs the bundled dev pack.
- `-WFAutoSim <routeLeg> <speed>`: starts a simulated walk straight away, e.g. `-WFAutoSim A-out 5`.
- `-WFRunSpike <check>`: opens Diagnostics and runs one spike check, e.g. `-WFRunSpike flyover` or `-WFRunSpike mapbox`. Results go to `Documents/Spike/` in the app container (`xcrun simctl get_app_container booted <bundle id> data`).

`-WFInstallPack` and `-WFAutoSim` are parsed already, but they only take effect from Phase 3.

Toolchain: Xcode 27.2 (iOS 27.2 SDK) on macOS 27. Mapbox Maps 11.35.2 via SPM, which needs no secret download token.

## Where each acceptance test runs

| Where | Tests |
| --- | --- |
| `swift test` | AT1 (logic), AT3, AT4, AT5; engine, validator and logger units |
| Simulator (Claude can run these) | AT1 UI, AT2 first pass, AT9, AT12, AT13, AT15 online, AT17 |
| iPhone at the desk (Mason, Xcode) | week-1 spike, AT6, AT7, AT14, AT16 bench |
| iPhone in the field (Mason) | AT8, AT10, AT2, AT11, AT15 offline, AT16 |

Simulator-first: phases 1a, 2, 3 and 4 need no iPhone (see "Starting before the iPhone is ready" in `docs/build-plan.md`). Simulator builds are signed locally, with no registered device or Developer Mode. Claude can drive the Simulator only. Phone results come back as screenshots, notes or exported test-run logs.

## Rules

- **Data:** never paste participant session exports, GPS tracks or video into the conversation. Debug with simulated legs and researcher test runs only (spec §12.1).
- **Secrets** live only in `Config/Secrets.xcconfig`. Never commit a token.
- **WayfarerKit stays pure.** No UIKit, MapKit, CoreLocation or ActivityKit inside it, so `swift test` runs without a Simulator.
- **ControlLeg depends on StudyLog only** (spec G3). Wayfarer navigation code must never import or reference it, and it must never reference NavEngine.
- **Every threshold is read from `site.json` settings.** No magic numbers in the engine.
- **Participant UI** shows no metres, street names or place names (V0.1). Colour is never the only signal (V0.2). Every control has a VoiceOver label (V0.4).
- **Logs** are JSONL with fields in the order `t, ms, ev, leg, …`. Files use `.completeUntilFirstUserAuthentication` protection. Simulated legs are always written under `TestRuns/` and never exported in a session.
- **Signing** uses the free Personal Team, which supports App Groups and Background Modes but not Time Sensitive Notifications. Builds expire after 7 days.
