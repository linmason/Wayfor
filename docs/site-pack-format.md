# Site pack format (derived; reconcile with the config tab)

> **Status: derived from the MVP Build Spec, not from the study plan's "Prototype configuration (iOS)" tab, which wasn't available.** When that tab turns up, reconcile this file with it. The tab's formats win (spec §1). Everything here is parsed and checked in `Packages/WayfarerKit/Sources/SitePack`, so a change stays inside that module.

A site pack defines one study site. GPX files set the routes and nothing else. Parks, water and busy areas come from the Mapbox base map (spec §6), so there is **no `areas.gpx`**.

## 1 Folder layout

```
<site-id>/                      folder, or a .zip of it
  site.json                     required
  practice.gpx                  required: practice loop, starts and ends at the base
  route-A.gpx                   required: outbound route A, base → destination A
  route-B.gpx                   required: outbound route B, base → destination B
  route-A.return.gpx            optional: return route; otherwise route A's main track reversed
  route-B.return.gpx            optional
  overrides/<key>-<DP>.png      optional: replaces snapshot + overlay for one decision point
                                (<key>-destination.png for a leg's destination)
```

**Route legs and session legs.** Images, overrides and the validation report are keyed by **route leg**: `practice`, `A-out`, `A-back`, `B-out` and `B-back`. Logs and the run sheet use **session legs**: `practice-wayfarer`, `practice-gmaps`, `B1-out`, `B1-back`, `B2-out` and `B2-back`. The participant's sequence (S1–S4) maps each session leg to a route leg, and `leg_start` records `route` and `dir`. Example: `overrides/A-back-DP3.png`.

## 2 GPX conventions

GPX 1.1, WGS84. Unknown elements are ignored.

### Tracks (`<trk>`)

| Track `<name>` | Meaning | Rules |
| --- | --- | --- |
| `main` | The route to guide along. For A and B, trace Google Maps' default walking route (study plan §6) | Exactly one per file. Drawn in walking direction, so its first point is the base and its last point is the destination |
| `alt-<id>` | A planted alternative, e.g. `alt-park` | Any number. `<id>` is `[a-z0-9-]+` and appears in logs (`tap` target `alt-park`, `route_switch` to `alt-park`). Drawn in the outbound direction, from where it leaves `main` to where it rejoins it. Optional `<type>` is `park`, `water`, `quiet` or `other` |

All `<trkseg>`s of a track are joined in order.

### Waypoints (`<wpt>`)

| `<type>` | `<name>` | Meaning |
| --- | --- | --- |
| `decision` | Unique in the file, e.g. `DP1` | A decision point. Belongs to the nearest line (main or an alternative) and must be within `snap_m` of it. Required on every main route; auto-detection is cut (spec §3) |
| `destination` | Any | Where the outbound leg ends. Exactly one per route file. Within `arrival_m` of the main track's last point. For `practice.gpx`, the base |
| `foil` | e.g. `F1` | A junction near the route that is **not** on it, for the recognition test. Listed in the validation report, never drawn |
| `place` | Internal only, never shown | A saved place. `<sym>` names its icon (`cafe`, `bench`, `viewpoint` …). Attaches to the nearest alternative within `savedPlaceAttach_m` (40 m) |

**Decision-point numbering.** Within each route leg, decision points on `main` are renumbered `DP1…DPn` in walking order. Decision points on an alternative become `<track name>-DP1…`, e.g. `alt-park-DP1`. On a return leg the numbering follows the return walking order, so return `DP1` is the outbound point nearest the destination. The validation report shows both names, and logs use the leg's own names.

### Return legs

- If `route-X.return.gpx` exists, its `main` track is the return route. It may carry its own `decision` waypoints. If it carries none, the outbound decision waypoints within `snap_m` of the return line are used.
- Otherwise the return route is route X's `main`, reversed, using the same decision waypoints.
- Either way, the return leg's destination is the outbound `main`'s first point (the base end).
- Alternatives on the return leg: when `returnAlternatives` is true, each outbound alternative is reversed, provided it branches from and rejoins the return line. One that doesn't is dropped with a warning.
- Approach bearings and turn directions are re-derived for the return direction, so junction images are rendered from the side the walker arrives.

### Example `route-A.gpx`

```xml
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="wayfarer-devpack" xmlns="http://www.topografix.com/GPX/1/1">
  <wpt lat="59.91196" lon="10.73388"><name>DP1</name><type>decision</type></wpt>
  <wpt lat="59.90980" lon="10.73950"><name>Harbour</name><type>destination</type></wpt>
  <wpt lat="59.91050" lon="10.73600"><name>F1</name><type>foil</type></wpt>
  <wpt lat="59.91120" lon="10.73700"><name>Cafe</name><type>place</type><sym>cafe</sym></wpt>
  <trk><name>main</name><trkseg>
    <trkpt lat="59.91230" lon="10.73310"/>
    <trkpt lat="59.91196" lon="10.73388"/>
    <!-- … -->
  </trkseg></trk>
  <trk><name>alt-park</name><type>park</type><trkseg>
    <!-- leaves main, passes the park, rejoins main -->
  </trkseg></trk>
</gpx>
```

## 3 `site.json`

```json
{
  "format": 1,
  "id": "oslo-dev",
  "name": "Oslo development site",
  "base": { "lat": 59.91230, "lon": 10.73310 },
  "settings": {
    "snap_m": 20,
    "turn_m": 8,
    "zone_m": 15,
    "branch_m": 15,
    "switchFixes": 3,
    "offRoute_m": 10,
    "offRouteHold_s": 5,
    "onRouteFixes": 3,
    "accuracyMax_m": 25,
    "backtrackMax_m": 15,
    "gpsLoss_s": 15,
    "turn_s": 5,
    "cueSchedule": [ { "s": 5, "m": 8 } ],
    "turnAngle_deg": 30,
    "walkingSpeed_mps": 1.35,
    "arrival_m": 15,
    "returnAlternatives": true,
    "exitLookahead_m": 20,
    "compassRadius_m": 60,
    "compassDetour_min": 5,
    "compassPreview_m": 60,
    "headingSmoothing_s": 0.3,
    "savedPlaceAttach_m": 40,
    "offlineMargin_m": 300,
    "snapshot": { "distance_m": 100, "pitch_deg": 55, "size_px": 600 },
    "faintStreets": true,
    "busyIncludesRoads": false,
    "snapAhead_m": 50,
    "snapContinuity": 0.5,
    "speedSmoothing_s": 3,
    "standingSpeed_mps": 0.3,
    "altExtraMinutesMin": 2,
    "altExtraMinutesMax": 4,
    "abLengthTolerance_pct": 10,
    "overlayArm_m": 250,
    "areaNear_m": 30,
    "overviewPitch_deg": 50,
    "positionSmoothing_s": 2
  }
}
```

Every setting is optional and falls back to the default shown. Values marked *proposed* in spec §5 (25 m accuracy, 15 m backtrack, 3 fixes to switch, 5 s off route, 15 s GPS loss) are defaults here too, to tune in the pilot. `cueSchedule` lists the vibrations before each turning decision point: each entry fires once, when time to the point is ≤ `s` **or** distance is ≤ `m`. The pilot replaces it with Google Maps' measured timing.

**Added in Phase 2.** The engine needed these values, and thresholds live here, not in code:

- `snapAhead_m`: a fix may snap at most this far ahead of the last position, plus the walking distance since then (`walkingSpeed_mps` × seconds). This stops a loop, such as the practice route, from jumping to its end, and stops a route that passes itself from skipping ahead.
- `snapContinuity` (Phase 4): within that window, a fix snaps to the point that minimises its distance from the fix plus this weight × how far along it is from where the walker should be by now (last position plus their pace × the time since). Where a route doubles back close to itself, the nearest point to a noisy fix can be on the other stretch; with 0.5, a 30 m jump costs as much as 15 m of distance. A fix right on the route still snaps where it is. 0 is plain nearest-point snapping.
- `speedSmoothing_s`: the time constant of the walking-speed average used to time cues.
- `standingSpeed_mps`: below this speed the walker counts as standing, so cues are timed with `walkingSpeed_mps` instead.
- `altExtraMinutesMin`, `altExtraMinutesMax` and `abLengthTolerance_pct`: the study plan's targets behind W-ALT-MINUTES and W-AB-LENGTH.

**Added in Phase 3:**

- `overlayArm_m`: how far along the route a junction image's lines may run, before and after the point and along each alternative arm. The lines are cut where they leave the picture, so this only needs to reach past its edge; the approach also stops short of where the camera stands.
- `areaNear_m`: base-map areas within this distance of an alternative are listed in the validation report.
- `compassDetour_min`: compass mode's ring shows the parks, water and busy areas you could pass on the way to the destination for at most this many extra minutes at `walkingSpeed_mps`. "Extra" is measured against the rest of the route, so the route ahead is always inside. The places that qualify form an ellipse with the walker and the destination as its two foci. It replaced `compassArcRange_m`, a 500 m circle around the walker (Mason, 9 Dec).
- `compassPreview_m`: compass mode draws each turn's picture on the inner ring's map as a disc this far around the turn, fixed on the ground. At `compassRadius_m`, the walker walks into a turn's disc just as the turn comes inside the ring, and at the turn the disc fills the ring.

**Added in Phase 4.**

- `overviewPitch_deg`: the overview camera's tilt. The overview's imagery is taken from that camera, so its windows look at the ground from the same angle as the map around them.
- `positionSmoothing_s`: the walker's dot follows the position smoothed over this many seconds. On the route it sits on the route and doesn't step back for GPS jitter; off the route it shows where the walker is.

`site.json` may carry other keys, which are ignored. The dev packs add `attribution`.

## 4 Derived values

| Value | Rule |
| --- | --- |
| `along_m` of a decision point | Its projection onto its own line |
| Approach bearing | From the line point `exitLookahead_m` (20 m) before the decision point to the point itself |
| Exit bearing | From the decision point to the line point 20 m after it. The compass arrow aims here |
| Turn angle and direction | Exit bearing minus approach bearing, in (−180°, 180°]. `straight` within ±`turnAngle_deg`, otherwise `left` or `right`. Straight points get no cue |
| Branch and rejoin | An alternative's first and last points projected onto `main`. Both must be within `snap_m` of `main`, and the rejoin must lie after the branch |
| Extra minutes | `ceil((alt length − main length between branch and rejoin) / walkingSpeed_mps / 60)` |
| Minutes, anywhere | `ceil(remaining metres / walkingSpeed_mps / 60)`, at least 1 |
| Alternative bubble | At the alternative's first decision point; with none, at its point farthest from `main` (warning W6) |
| Saved place | Attached to the nearest alternative within `savedPlaceAttach_m` |
| Pack SHA-256 | Over every file, sorted by relative path: `path` + `\0` + bytes + `\0`. Stored in `session.json` and used as the image-cache key |

## 5 Validation

**Errors block a session** (AT1 covers the first five):

| Code | Message |
| --- | --- |
| E-NO-MAIN | `<file>`: no main route (a `<trk>` named `main`) |
| E-NO-REJOIN | `<file>`: alternative `<id>` never rejoins the main route |
| E-DP-FAR | `<file>`: decision point `<name>` is `<d>` m from any route (limit `snap_m`) |
| E-DEST-FAR | `<file>`: destination is `<d>` m from the route end (limit `arrival_m`) |
| E-NO-DECISION | `<file>`: main route has no `decision` waypoints |
| E-SITE-JSON | `site.json` missing or invalid: `<reason>` |
| E-MISSING-FILE | Required file `<name>` missing |
| E-GPX | `<file>`: not valid GPX: `<reason>` |
| E-MULTI-MAIN | `<file>`: more than one main route |
| E-NO-DEST | `<file>`: no `destination` waypoint, or more than one |
| E-DUP-NAME | `<file>`: duplicate waypoint name `<name>` |
| E-NO-BRANCH | `<file>`: alternative `<id>` doesn't start on the main route (`<d>` m away, limit `snap_m`). Added in Phase 2 |

Some cases report differently:

- **A broken alternative's decision points:** if an alternative fails E-NO-BRANCH or E-NO-REJOIN, its decision points aren't also reported as E-DP-FAR, because the alternative itself is the problem.
- **Return legs:** an alternative that doesn't fit the return route is only a warning (W-RETURN-ALT-DROPPED). Errors on a derived return leg name the file as `route-X.gpx (return)`.

**Warnings do not block:**

| Code | Message |
| --- | --- |
| W-NO-FOILS | `<file>`: no foil waypoints |
| W-ALT-MINUTES | Alternative `<id>` costs `<n>` extra min (target 2–4) |
| W-AB-LENGTH | Routes A and B differ in length by `<p>`% (target ≤ 10%) |
| W-AB-DP-COUNT | Routes A and B have different decision-point counts (`<a>` vs `<b>`) |
| W-PLACE-UNATTACHED | Place `<name>` is not within 40 m of any alternative |
| W-ALT-NO-DP | Alternative `<id>` has no decision point; its bubble goes at its farthest point |
| W-START-FAR | `<file>`: route starts `<d>` m from the base |
| W-RETURN-ALT-DROPPED | Alternative `<id>` doesn't fit the return route and is left off it |
| W-ALT-BRANCH-NO-DP | `<leg>`: alternative `<id>` leaves the main route `<d>` m from the nearest decision point, so no junction image shows it. A junction image draws an alternative's arm only at the decision point where it leaves (within `zone_m` before to `turn_m` after). A branch at the leg's start is exempt. Added in Phase 3 |

The report also lists each leg's length, decision points with turn direction, alternatives with extra minutes, foils, and the base-map areas near each alternative (once `areas.json` is extracted).

## 6 Files the app adds at import

These sit beside the pack in the app's container and never go back into the pack:

- `areas.json`: parks, water and busy polygons read once from Mapbox Streets v8 (spec §6.2 B2).
- `AppGroup/Images/<packSHA>/<routeLeg>-<DP>-{bubble,strip,sheet,lock}.png`: junction images (spec §6.3), and `<routeLeg>-destination-…` for each leg's destination.
- `checks.json`: which junctions the researcher has ticked in the preview. One tick covers a junction's four variants, which the preview shows together.
- The images themselves live in `AppGroup/Images/<packSHA>/`, beside a `manifest.json` recording where each junction's pictures came from (Flyover, Mapbox Satellite, the base map or the plain "No imagery" backdrop) and which are overrides.
