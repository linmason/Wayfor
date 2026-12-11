# Wayfarer MVP Build Spec (Draft)

Nov 2, 2026 · @Mason

## 1 Purpose and scope

The MVP is the smallest iOS build that lets the paired-walk study test H1–H5 and HA against Google Maps turn-by-turn: Wayfarer's four views running on live GPS, plus the logging, researcher mode and indoor simulation needed to run 12 sessions and trust their data.

**Boundary.** It covers foot navigation from start to arrival only: the outbound walk from the base to a destination the researcher has set, and the retrace back. Search, destination entry by the participant, POI browsing and destination exploration are out. In both conditions the researcher sets the destination before the leg starts.

**Done means** every acceptance test in Section 11 passes on the first site pack, so the pilot can start in study week 6.

**Inputs.** The design canvas [Wayfarer — Bird's-eye Fork](https://claude.ai/artifact/5uY439PB6Z8Gmgc4sCHs1m) (27 Oct), the paper Doc and the study plan Doc with its Prototype configuration (iOS) tab. Where this spec and that tab overlap, the tab's file formats stand; this spec says which parts of them the MVP builds.

## 2 What each hypothesis needs from the app

Every MVP feature exists because a hypothesis depends on it; anything that no row needs is cut (Section 3). Glances are coded from head-camera video in both conditions, so the app log matters most where it shows which view was used before each decision point (H1, H2, HA). The design now pairs two views: the overview for exploration and memory (P1, P4), and compass mode for affordances and glanceability (P2, P3). Logging which of the two was on screen before each decision point lets HA test that split.

| Hypothesis | Characteristics | MVP feature that must work | Evidence the app must log |
| --- | --- | --- | --- |
| H1 Exploration: planted alternative taken, options noticed, restoration | C4, C5 | Alternatives as bubbles priced in extra minutes; park, water and busy-area tints; walking onto an alternative makes it the route, with no prompt | `route_switch`; taps on alternative bubbles; 1 Hz GPS in both conditions to score "alternative taken" |
| H2 Landmarks and affordances: fewer confusion events and wrong streets per decision point | C1, C3 | Unnamed overhead junction bubbles; compass mode with your junction in 3D and an arrow to the exit | `zone_enter` / `zone_exit` per decision point; `off_route`; the view on screen before each decision point |
| H3 Glanceability: fewer, shorter glances; less hesitation | C1, C2 | Bubbles joined by simple lines; compass mode's 3D junction and next-turn preview; lock-screen preview | `view` changes; `lock` / `unlock`; Live Activity updates |
| H4 Encoding: junction recognition and sequence, pointing, retrace errors | C6 | Next turns, at most four; the same bubble style out and back; a retrace leg with its own bubbles | GPS on the retrace for wrong streets; foil junctions never shown in the app |
| H5 Model: fewer checks on the retrace | C6, C2 | Retrace with the phone locked and the lock-screen preview live | `lock` / `unlock`; `app_state`; zone times, to find decision points passed without a check |
| HA Attribution: explanations match behaviour | All | Every view change, tap and cue time-stamped on one clock synced to the camera | `sync_flash` at each leg start; monotonic time on every event |

## 3 Scope: built, simplified, left out

The MVP builds every characteristic under test as designed and simplifies only presentation choices the paper says are not tracked. Audio, POI and destination features are left out because the study does not use them.

| Feature | MVP | How, or why not |
| --- | --- | --- |
| Bird's-eye overview: next junction largest, later turns smaller, minutes on each bubble; only the next four turns as images, later ones as solid-colour bubbles | As designed | Section 4.1 |
| Unnamed overhead junction bubble per decision point, turn painted on the road | As designed | Apple Flyover photorealistic 3D, rendered once at import (Section 6.3) |
| Alternatives as bubbles priced in extra minutes; a saved place on its own alternative | As designed | Read from the site pack |
| Park, water and busy-area tints on the overview, arcs in compass mode | As designed | From the built-in base map (Section 6.2) |
| Walking onto an alternative makes it the route, with no prompt | As designed | Section 5 |
| Lock-screen preview: next junction from above, minutes, progress since last turn | As designed | Live Activity (Section 4.4) |
| No reroute dialog when off route | As designed | Compass arrow points back to the route (Section 5) |
| Next turns: up to four 3D strips, opened from the overview or compass mode | Simplified | Strip images rendered at import at each approach bearing, so they face the walker's way but do not turn live (Section 6.3) |
| Compass mode: your junction in 3D turning with the phone, exit arrow, next-turn preview sheet, places on the ring by bearing | Simplified | The inner ring turns with the phone over the base map and, while a turn is inside it, that turn's picture from straight above (Flyover, else Mapbox Satellite); ring arcs from the base map; the preview sheet uses the sheet pictures (Sections 4.3, 6.3) |
| Moving between views: each change one continuous motion, drags that follow the finger | Simplified | Gestures, thresholds and spring-back as designed; each morph slides and grows between the two images with a crossfade, not a live camera ease (Section 4.5) |
| One wide-angle camera with bubbles as windows onto it; a second camera turning with you | Partly simplified | A standard pitched camera framed on the route and alternatives. Each bubble is a pre-rendered image looking the overview camera's way at its tilt, bent to the map's view at the bubble's place, so its streets carry on from the map's. Of the second camera, only compass mode's ring turns with the phone: the base map, or at a turn its picture from straight above |
| Turn vibration | Simplified | One Google Maps-style vibration per turn, as the study decided; left and right pulse patterns not built |
| Decision points | Simplified | Must be marked as `decision` waypoints in the GPX; auto-detection from turn angles is cut (5–6 per route, minutes to mark) |
| Chimes, sound button, wrong-way and back-on-course cues | Out | Audio is off in the study and Google Maps has no matching cue |
| Search, destination entry, POI and destination exploration | Out | Outside the experience under test |
| Google Maps control legs, launched from researcher mode | As designed | A separate module opens Google Maps and logs the leg; Wayfarer's code never touches it (Section 7.1) |
| Saved-place editing, accounts, cloud sync, Android | Out | Not needed for 12 sessions on one phone |
| Wizard-of-Oz from the researcher's own phone | Out | v1 overlay is on the study phone; remote control only if the pilot shows frequent GPS failures (Section 12) |

## 4 Participant views

The participant sees only the four views from the canvas (screens 1–4) for the leg the researcher started; nothing else is reachable. Requirement IDs (V1.1 …) are what the acceptance tests check.

**Across all views**

- V0.1 Distance is shown only as minutes (rounded up, at least 1) and clock time of arrival. No metres, street names or place names anywhere.
- V0.2 Colour is never the only signal: alternatives are dashed as well as light blue, the destination is a red dot with a white centre, areas carry a type word (Park, Water, Busy).
- V0.3 The screen stays on during a leg, as Google Maps does while navigating; the participant can still lock it.
- V0.4 Every bubble and button has a VoiceOver label like the canvas mockups.

### 4.1 Bird's-eye overview

Opens at leg start and is the default view.

- V1.1 A Mapbox camera pitched at about 50° (`overviewPitch_deg`), facing from the last decision point passed (or the start) towards the destination, which is where the walker is when it reframes, framed so the walker, destination and every alternative fit with a 24 pt margin. It reframes when a decision point is passed or the route switches, not continuously, so the picture holds still between glances.
- V1.2 The built-in base map (Section 6.2) shows parks, water and busy areas as tints and the streets as white lines, so the walker can orient by their edges (canvas screen 1), with no labels, POIs or buildings. Above it: the route in blue, alternatives in dashed light blue, bubbles and the walker's dot with a heading cone. On the route, the dot sits on it and moves smoothly forward through GPS jitter; off the route, it shows where the walker is.
- V1.3 Bubble sizes by order: next decision point 132 pt, the next two 84 pt, the fourth 64 pt. The destination counts as the last turn (Mason, 6 Dec): it takes the size of its place in that order, and among the next four it is a window like a turn, with a red ring, its marker (the red dot with a white centre) where it lies and a dotted line from the route's end to it (it can be up to `arrival_m` off). Beyond the four it is a 36 pt red dot with a white centre, the size of the solid turns (Mason, 9 Dec). The next four turns and the alternatives are windows onto the overview's imagery at 1×: one picture per stage, taken from the overview's own camera (V1.1, §6.3), so a window shows the same ground as the map around it, at the same scale and angle, and its streets carry on across the rim with nothing to line up. Turns beyond them are small solid blue circles (36 pt) with the turn arrow inside, until earlier turns are passed. Only the next turn and the alternatives have a pill, just outside the bubble and moved round until it is clear of the other bubbles, capsules and pills: the next turn's shows its turn arrow and minutes (the destination's dot once it is next), an alternative's its extra minutes ("+3 min") (Mason, 6 Dec: a pill on every bubble crowded the overview). The other turn windows have none; the next turns view shows every turn's minutes, and VoiceOver still reads each bubble's minutes. Turns whose windows touch, the destination's included, merge into one capsule-shaped window from the first turn to the last, which also takes in any other turn's window it reaches. Other windows that overlap fuse into one shape with a single outline. The route and alternatives are drawn over map and imagery alike at one width, with a white chevron on the route just past each window's turn. Until a stage's imagery is ready, or where there is none, the windows show the base map.
- V1.4 Top bar: minutes left and arrival time. Right column: north indicator (tap to reframe) and the compass-mode button below it. The canvas's End route button is hidden in the study build; only the researcher ends a leg (Section 8).
- V1.5 Tapping any bubble opens the next turns (Section 4.2).

### 4.2 Next turns

- V2.1 Opens from any bubble in the overview, or by pulling compass mode's preview sheet down. Shows up to the next four turns stacked bottom to top, the next one at the bottom; later turns appear as earlier ones are passed. The destination is the last turn: its strip follows the last decision point's, with its dot in its pill.
- V2.2 Each turn is a full-width strip: its junction in 3D from above, facing the way the walker will approach it, with the route painted on the road and its minutes in the same pill as the overview. An alternative leaving at a turn shows as a thinner, lighter blue line with its extra minutes.
- V2.3 A round back button, or a swipe up, returns to whichever view opened it. The canvas's sound button is not built, since audio is off.

### 4.3 Compass mode

- V3.1 Opens and closes only from its button; never opens by itself.
- V3.2 Inner ring: the walker's surroundings from above, with no names, centred on the walker and turning with the phone's true heading (smoothed over about 0.3 s), so it always lines up with the way the phone faces. It covers about 60 m around the walker (a setting). It is one map, the base map as in the overview, with each turn's picture on it as a disc fixed on the ground: `compassPreview_m` (60 m) around every decision point on the path being followed and around the destination, ringed as the overview's windows are (white, then blue; red for the destination). A turn's disc comes in from the ring's edge as the walker nears it, the walker walks into it, and it stays until they have left it behind; its size on the ground never changes. Inside a disc: Flyover where it can be had, live and seen from straight above the walker, so its perspective stays true as they walk through; else the turn's Mapbox Satellite picture, flat and fixed. The base map shows through a disc until its picture is ready, or if neither source can be had (Mason, 11 Dec).
- V3.3 On it: the route in blue, alternatives as thinner, lighter blue lines as in the overview, and the street already walked behind the walker. The arrow in the walker's circle points to the exit of the next decision point: the route point 20 m past it, relative to heading. Off route, it points to the rejoin point (Section 5).
- V3.4 The ring stays solid and holds the base map's parks, water and busy areas you could pass on the way to the destination for at most `compassDetour_min` (5) extra minutes, as arcs spanning the directions in which some of each area lies within that reach. One kind shows in each direction: park, then water, then busy, and the area the walker stands in fills the directions no other takes. The anchors show at any distance, so they are always on the ring: saved places as their icon and the destination as its red marker (Mason, 9 Dec). Last, a blue turn icon at the bearing where the route leaves the inner ring, giving the preview turn's direction. Icons at nearly the same bearing overlap, the turn icon on top, then the destination, then saved places.
- V3.5 Across the top, a fixed full-width preview sheet shows the first turn outside the inner ring (the destination after the last turn), centred on its junction, with its minutes, using that turn's sheet picture, which carries on under the ring. Its lower edge arcs to meet the ring, turns to frosted glass, carries a grab bar and casts a shadow; the buttons sit over it. Pulling it down opens the next turns.

### 4.4 Lock screen

- V4.1 A Live Activity starts with each Wayfarer leg and ends with it. The lock-screen layout carries the design; the Dynamic Island shows only minutes and a turn glyph, because the API requires one.
- V4.2 Right: the next junction image, the route turn in blue and any alternative in navy with its extra minutes. Left: minutes to the next turn and a progress bar, next turn fixed at the top, blue still to walk, grey walked since the last turn.
- V4.3 The image changes when a decision point is passed or the route switches; minutes refresh when the whole-minute value changes, at most every 30 s. On arrival it shows "Arrived".
- V4.4 Junction images are pre-rendered at import into the shared App Group at the size the Live Activity accepts (checked in the week-1 spike).

### 4.5 Moving between views

The canvas makes each change of view one continuous motion, so the place being looked at never disappears. The MVP keeps the gestures and that continuity, and simplifies the camera.

- T1 Drags follow the finger. Letting go more than two thirds of the way, or with a fast flick, completes the change; otherwise it springs back.
- T2 Overview to next turns: each bubble slides to its strip's place and its circle grows into the strip, crossfading from the bubble image to the strip image. The back button or a swipe up reverses it.
- T3 Compass mode to next turns: one continuous change that follows the finger from the start. The preview zooms out and moves into its own strip while the sheet's arced lower edge comes down and straightens, uncovering more of its picture (it never zooms in), and the strips above it slide down from the top of the screen, stacked on it. If the next decision point is inside the inner ring, its disc lifts off the ring's map and becomes the first strip: the view moves from straight above the walker to the strip's own, over the junction along the approach and tilted, carrying the disc's picture and the route with it, and the strip fades in over it at the end, while the pointer shrinks under it (Mason, 11 Dec). Back reverses it.
- T4 Each completed change logs one `view` event with how it was made; a drag that springs back logs nothing.

## 5 Navigation behaviour

Wayfarer tracks one active line, the main route or the alternative the walker is on, and measures progress along it; every view, cue and log event reads from that one state. Thresholds live in `site.json` so the pilot can tune them without a new build. Values marked *proposed* are new in this spec.

&#91;embedded content: Wayfarer leg states · 5 states, no reroute\]

The researcher can end a leg from any state. Google Maps legs have no states in the app, only logging.

| Behaviour | Rule | Setting (default) |
| --- | --- | --- |
| Position | Each 1 Hz fix is snapped to the active line, at the point that best balances nearness to the fix against continuity with the walker's last position and pace (`snapContinuity`), so a line that doubles back close to itself doesn't make the position jump across. Fixes with accuracy worse than 25 m are logged but not used. Distance along the line never moves back more than 15 m, so jitter cannot un-pass a turn | `snap_m` 20; 25 m and 15 m *proposed* |
| Decision point passed | Distance along the line passes the point by `turn_m` while within `snap_m` of it: the next point becomes current, views reframe, the Live Activity updates | `turn_m` 8 |
| Decision-point zone | From 15 m before the point to `turn_m` past it; matches the study plan's coding zones | 15 m (study plan Section 9) |
| Route switch | More than `branch_m` past a branch point and nearer the alternative than the main route for 3 fixes in a row: the alternative becomes the active line, with no prompt. Returning works the same way | `branch_m` 15; 3 fixes *proposed* |
| Off route | More than `offRoute_m` from every line for 5 s. No reroute and no dialog: the overview keeps the route and shows the walker where they are; the compass arrow points to the nearest point on the active line ahead of the last passed decision point. Back on route after 3 fixes within `offRoute_m` | `offRoute_m` 10; 5 s *proposed* |
| Turn vibration | A schedule of vibrations before each turning decision point, set in the pilot to copy Google Maps on the study iPhone. Time to a point uses the walker's smoothed speed, or `walkingSpeed_mps` when standing | Until the pilot: one vibration at `turn_s` 5 or `turn_m` 8 |
| Straight-on points | Within ±30° of straight: no vibration, if Google Maps gives none there (confirm in the pilot) | `turnAngle_deg` 30 |
| Minutes | Remaining length along the active line ÷ walking speed, rounded up; the same for each bubble's own minutes | `walkingSpeed_mps` 1.35 |
| Arrival | Within `arrival_m` of the destination: "Arrived" on the overview and lock screen, one vibration. Logging continues until the researcher ends the leg | `arrival_m` 15 |
| GPS loss | No usable fix for 15 s: views hold their last state with a small "Finding position" note; logged, and the researcher may use the fallback (Section 9) | 15 s *proposed* |
| Retrace | Its own leg on the return route: main route reversed or `route-X.return.gpx`, decision points and bearings re-derived, alternatives reversed when `returnAlternatives` is true. Bubbles are rendered from the return approach, so each junction is seen from the side the walker arrives | `returnAlternatives` true |

## 6 Site pack, base map and junction images

GPX files only set the routes; everything else the walker sees comes from built-in maps, as in a full navigation app. The overview and compass mode's rings draw on a Mapbox base map; the junction bubbles, strips and lock-screen images are Apple Flyover photorealistic 3D snapshots, as are the overview's imagery and the turn pictures compass mode's inner ring shows at a turn (Section 6.1).

The MVP reads the site pack as the Prototype configuration tab defines it (folder layout, GPX conventions, `site.json`), with four changes:

- **No `areas.gpx`.** Parks, water and busy areas come from the base map (Section 6.2).
- **Decision points must be marked.** A main route with no `decision` waypoints is a validation error; auto-detection from turn angles is cut.
- **Foils are checked, never drawn.** `foil` waypoints are listed in the validation report so the researcher can confirm them for the recognition test.
- **A saved place attaches to the nearest alternative** within 40 m, which is how the canvas shows the café.

The other derived values (approach bearing, turn direction, branch and rejoin, extra minutes, return route) follow the tab's table unchanged.

### 6.1 Map platform

Mapbox draws the map and Apple draws the junctions, because no single provider does both well for this design. Checked 5 Nov 2026.

| Need | Mapbox | Apple MapKit | Google Maps Platform |
| --- | --- | --- | --- |
| Plain base map: parks, water, busy areas tinted; labels and small details hidden | Best: a custom style picks every layer and colour from Mapbox Streets v8 | Weak: muted style and POI filter only; street names stay | Good: cloud styling hides labels and recolours parks and water |
| Route and alternatives as styled lines on a pitched map | Yes, dashed and coloured line layers | Yes | Yes, in the 2D and 3D SDKs |
| Read map features for compass arcs and junction arms | Yes: parks, water, commercial areas and roads can be queried from loaded tiles | No access to base-map geometry | No access to base-map geometry |
| Photorealistic 3D view of a junction | No: modelled 3D buildings, flat satellite | Flyover in 350+ places, including Oslo, Bergen, Stavanger and Trondheim since late 2023 | Best imagery, 2,500+ cities, through the Maps 3D SDK for iOS (GA 14 Oct 2026) |
| Keep images for bubbles and the lock screen | — | The snapshotter is built for this; 3D in snapshots to confirm in the spike | Caching not allowed, so bubbles must be live views, and a Live Activity cannot host one |
| Next to another provider's map | No restriction found | No restriction found | Terms forbid use "with or near a non-Google Map" |
| EEA projects (Norway) | No restriction found | No restriction found | Photorealistic 3D Tiles return 403 for EEA projects created after 8 Jul 2025; Google points to 3D Maps instead |
| Offline in the field | Offline tile regions | Snapshots are made at import, so bubbles need no network | Offline use not allowed |
| Cost for 12 sessions on one phone | Billed per monthly active user; one phone stays in the free tier | No fee for native MapKit | 3D SDK free until 13 Nov 2026, then the Immersive Maps SKU |
| Live heading-up 3D view for compass mode | No photorealistic 3D | Live Flyover view whose camera can follow the compass; needs mobile data, no offline mode | Live 3D view, but only beside a Google base map |

**Choice.** Mapbox for the base map, route overlay and compass data; Apple Flyover for the bubble, strip and lock-screen images, the overview's imagery and compass mode's turn pictures. Google has the best 3D imagery, but its terms keep it off a Mapbox screen and forbid storing the lock-screen images. It is the fallback only if Flyover fails at the chosen site, and would move the whole app to Google, with live rather than stored bubbles.

Sources: [Mapbox Streets v8](https://docs.mapbox.com/data/tilesets/reference/mapbox-streets-v8/), [Mapbox Standard](https://docs.mapbox.com/map-styles/reference/standard/), [Mapbox iOS pricing](https://docs.mapbox.com/ios/maps/guides/pricing/), [MapKit snapshot options](https://developer.apple.com/documentation/mapkit/mkmapsnapshotter/options), [Flyover coverage](<https://en.wikipedia.org/wiki/Flyover_(Apple_Maps)>), [Maps 3D SDK for iOS release notes](https://developers.google.com/maps/documentation/maps-3d/ios-sdk/release-notes), [Maps 3D SDK billing](https://developers.google.com/maps/documentation/maps-3d/ios-sdk/usage-and-billing), [Map Tiles API policies](https://developers.google.com/maps/documentation/tile/policies), [EEA Map Tiles changes](https://developers.google.com/maps/comms/eea/map-tiles), [Google non-Google-map clause (ConductAtlas copy)](https://conductatlas.com/platform/google-maps/google-maps-platform-terms-of-service/provision/CA-P-041134/prohibition-on-using-maps-with-non-google-maps/).

### 6.2 Base map

One Mapbox style, built for glances on the classic Mapbox Streets v8 tileset. Mapbox Standard is not used because its parks and water cannot be queried.

| Shown as | Streets v8 source | Overview | Compass mode |
| --- | --- | --- | --- |
| Park, green | `landuse` park, grass, wood, pitch | Tinted fill | Tinted fill in the inner ring, arc by bearing on the outer ring |
| Water, blue | `water` | Tinted fill | Tinted fill in the inner ring, arc by bearing on the outer ring |
| Busy, light orange | `landuse` commercial\_area | Tinted fill | Tinted fill in the inner ring, arc by bearing on the outer ring |
| Streets | `road`: major roads (motorway to tertiary) wider, streets and pedestrian streets thinner; paths, service roads and steps hidden | White lines, shown by default (`faintStreets` can hide them in the pilot) | As in the overview, in the inner ring |
| Labels, POIs, buildings, transit | — | Hidden | Hidden |

- B1 The route and alternatives are line layers above the base map, drawn from the site pack's GPX.
- B2 At import, parks, water and busy areas across the site are read once from the offline tiles and kept with the site, so compass mode draws its ring without a Mapbox map on screen and its arcs match the overview.
- B3 At import, an offline tile region covering every leg plus 300 m is downloaded, so the overview and compass mode's base map need no network; the overview's imagery and compass mode's turn pictures do the first time, until cached (Section 6.3).
- B4 If commercial land use misses the busy streets the design means, primary and secondary roads can be added to Busy in the style; settle it in the pilot.

### 6.3 Junction images

Each decision point on each leg gets its images once, at import, and so does each leg's destination, as the last turn (Mason, 6 Dec):

1. A MapKit snapshot centred on the decision point, the camera heading on the approach bearing, pitched 55° at about 100 m (the junction and its street edges, about 70 m across), 600 × 600 px. All three values are settings.
2. Imagery: satellite with realistic elevation (Flyover), which shows buildings, trees and crossings and carries no names. If the spike finds snapshots render it flat, the same camera renders from an off-screen MapKit view; hand-made overrides cover any gap in coverage. Every picture of the ground, these and the overview's (item 6), falls back the same way: Flyover, then Mapbox Satellite from the same camera, then the site's base map, then a plain backdrop marked "No imagery". A snapshot that comes back without imagery in it counts as failed. Satellite is good enough for the field; the base map and the plain backdrop are not, and the preview won't tick them.
3. Overlay drawn onto the snapshot with its own map projection, since snapshots leave overlays out: approach and exit in blue, running to the picture's edge, with a white arrow on the exit; any alternative arm dashed light blue, also to the edge. The destination's camera looks along the end of the main route; its overlay is the way in, dotted on from the route's end to the destination waypoint, and the destination's marker (a red dot with a white centre).
4. Four variants: a round bubble for the overview, a full-width strip for the next turns, a taller sheet picture for compass mode's preview sheet (the strip's picture carried on downwards towards the walker, at the same scale with the junction in the same place, so pulling the sheet down uncovers more ground), and a smaller square lock-screen image with the alternative in navy and its extra minutes.
5. An `overrides/<leg>-<DP>.png` replaces the snapshot and overlay for that point (`overrides/<leg>-destination.png` for the destination).
6. The overview's imagery (V1.3) isn't rendered at import. It is one picture per stage of the walk (the stretch between two passes on one path), taken from the overview's own camera for that stage. A stage's camera is fitted from points that stay the same until the next pass, so the next stage's picture is fetched while the walker is still on this one, and pictures are cached on the phone. They come down the same list as the junction images (item 2) as far as Mapbox Satellite; without either, the windows show the base map. Four ground points seen in both the picture and the map map one onto the other exactly (a homography), whichever camera took it. Both sources need the network, so the cache is warmed before the field (build plan, Phase 4).

Images are cached in the App Group under the pack's SHA-256, which `session.json` also records.

Compass mode's inner ring draws the base map in the overview's style, centred on the walker, its bearing set from the smoothed compass heading, at the ring's scale, with the route, alternatives and walked street drawn over it as in the overview. While the next decision point is inside the ring, the ring shows that turn's picture over the map: one picture per decision point, from straight above, north up, centred on it, reaching twice `compassRadius_m` around it so it fills the ring from anywhere the walker can be while it shows. It comes down the same list as the junction images (item 2) as far as Mapbox Satellite and is mapped onto the ring through four ground points, as the overview's imagery is. The next two turns' pictures are fetched as the walker goes, whichever view shows, and cached on the phone. The base map works offline; the pictures need the network the first time, so the cache is warmed before the field with the overview's.

## 7 Logging and export

Both conditions are logged by the same code, so a Wayfarer leg and a Google Maps leg differ only in which app is in front. Each leg writes one JSON Lines file; each session exports one folder.

**Google Maps legs run in their own module** (Section 7.1). It opens Google Maps and records the leg with the same logger, so the control condition has GPS, lock and unlock data for H1, H2, H4 and H5 without touching Wayfarer's code.

**Every line carries** `t` (UTC wall clock, ms), `ms` (ms since leg start, monotonic clock), `ev` (event type) and `leg` (e.g. `B1-out`).

| Event | Logged when | Extra fields | Legs |
| --- | --- | --- | --- |
| `leg_start` / `leg_end` | Researcher starts or ends a leg | participant, sequence, app, route, dir, sim; end: reason, assisted | Both |
| `sync_flash` | Screen flashes white for 300 ms right after start, for the camera | — | Both |
| `loc` | Every fix, 1 Hz | lat, lon, acc, spd, crs; Wayfarer adds line, along\_m, off\_m | Both |
| `lock` / `unlock` | Protected data becomes unavailable or available | — | Both |
| `app_state` | App goes to foreground or background | state | Both |
| `battery` | Every 60 s | level | Both |
| `view` | View changes | from, to, via (tap, back, swipe, pull) | Wayfarer |
| `tap` | Bubble or button tapped | target (`DP2`, `alt-park`, `compass-btn` …) | Wayfarer |
| `heading` | In compass mode, at most 2 Hz | true\_deg, acc | Wayfarer |
| `zone` | Decision-point zone entered or left | dp, edge | Wayfarer |
| `dp_pass` | Decision point passed | dp, line | Wayfarer |
| `cue` | Vibration fired | dp, kind, path (haptic or notification) | Wayfarer |
| `route_switch` | Active line changes | from, to | Wayfarer |
| `off_route` / `on_route` | Off-route state changes | off\_m | Wayfarer |
| `la_update` | Live Activity updated | dp, min | Wayfarer |
| `arrive` | Within `arrival_m` of the destination | — | Wayfarer |
| `gps_lost` / `gps_back` | No usable fix for 15 s, then one again | — | Both |
| `woz` | Fallback used (Section 9) | action, dp | Wayfarer |
| `gmaps_open` | A control leg hands off to Google Maps | url, ok | Google Maps |

A lock-screen glance without an unlock is invisible to iOS, so those glances come from video only, as the study plan already states.

```
{"t":"2026-12-01T10:12:04.120Z","ms":0,"ev":"leg_start","leg":"B1-out","participant":"P03","sequence":"S3","app":"wayfarer","route":"B","dir":"out","sim":false}
{"t":"2026-12-01T10:12:04.180Z","ms":60,"ev":"sync_flash","leg":"B1-out"}
{"t":"2026-12-01T10:12:05.000Z","ms":880,"ev":"loc","leg":"B1-out","lat":0.00012,"lon":0.00031,"acc":6,"spd":1.3,"crs":82,"line":"main","along_m":3,"off_m":1.2}
{"t":"2026-12-01T10:13:41.300Z","ms":97180,"ev":"zone","leg":"B1-out","dp":"DP1","edge":"enter"}
```

**Files must stay writable while locked.** Logs use "complete until first user authentication" file protection. The stricter default would make writes fail while the phone is locked, which is exactly when the retrace's lock and unlock events matter. The study phone needs a passcode for those events to fire at all.

**Export.** One folder per session, such as `P03-S3-20261201-1012/`, holding `session.json` and one file per leg: `practice-wayfarer`, `practice-gmaps`, `B1-out`, `B1-back`, `B2-out`, `B2-back`. `session.json` records participant, sequence, site, pack SHA-256, app build, iOS version, device, a snapshot of the settings, and per leg its file, app, route, direction, start and end times, assisted flag, fallback count and simulated flag. Shared with the share sheet (AirDrop or Files); nothing leaves the phone otherwise.

### 7.1 Google Maps control legs

Control legs run in a small module kept apart from Wayfarer: it uses only the live location source and the event logger, and nothing in Wayfarer's navigation state, views, cues or Live Activity refers to it. Taking it out leaves Wayfarer's code unchanged.

1. "Start leg" on a Google Maps leg logs `leg_start` and flashes the screen for the camera, then opens Google Maps in walking navigation to the leg's destination (the base on the way back), taken from the site pack's `destination` waypoint.
2. With Google Maps in front, the study app logs `loc`, `lock` / `unlock`, `app_state` and `battery` in the background. It shows nothing and fires no cues of its own.
3. The researcher switches back to the study app and ends the leg from the leg panel.

```
https://www.google.com/maps/dir/?api=1&destination=<lat>,<lon>&travelmode=walking&dir_action=navigate
```

- G1 The hand-off logs `gmaps_open` with the link and whether it opened. If Google Maps is missing or the link fails, the run sheet shows an error and the leg does not start.
- G2 Google Maps' own settings stay as the study plan sets them (voice off, default vibration); the module changes nothing in Google Maps.
- G3 Wayfarer legs never load this module, and control legs never load Wayfarer's navigation state.

## 8 Researcher mode

Researcher mode turns a site pack and a participant's sequence into a run sheet of legs, and is the only way to start, end or rescue a leg. Participants never see it.

**Entry.** From the start screen: a 3 s long-press on the logo, then a 6-digit passcode. During a leg: a 3 s two-finger long-press in the top-left corner, then the passcode, opens the leg panel (end leg, fallback, flag assisted).

1. **Import.** Open a pack folder or zip from Files or AirDrop. The app lists installed sites and which one is active.
2. **Validate.** A report per leg: length, decision points with turn direction, alternatives with extra minutes, foils, and the base-map areas near each alternative. Errors block a session: the config tab's list without the area check, plus a route with no `decision` waypoints. Warnings do not block: no foils, an alternative outside 2–4 extra minutes, routes A and B more than 10% apart in length or with different decision-point counts (study plan Section 6).
3. **Render and preview.** Images are rendered with a progress bar. Preview steps through every bubble, strip and lock-screen image on all four legs, beside a plain map with numbered decision points; each is ticked as checked. A session cannot start until every image is ticked.
4. **Simulate.** Replay any leg indoors (Section 9).
5. **Set up the session.** Choose participant (P01–P12) and sequence (S1–S4). The run sheet lists the legs in order with app and route from the study plan's sequence table: practice loop with each app in block order, then B1 out, B1 back, B2 out, B2 back.
6. **Run each leg.** "Start leg" logs `leg_start` and flashes the screen. A Wayfarer leg opens the overview in participant mode. A Google Maps leg opens Google Maps in walking navigation to the leg's destination and keeps logging in the background (Section 7.1). Ending a leg ticks it off the run sheet.
7. **Export.** After the last leg, export the session folder (Section 7).

**Recovery.** The run sheet and the active leg survive the app being closed or killed: on relaunch the leg resumes in the same file with an `app_restart` event, and the researcher sees which legs are done.

## 9 Simulated walk and Wizard-of-Oz fallback

The simulated walk tests the real code path indoors; the fallback keeps a field leg usable when GPS fails. Both are researcher-only and both are logged.

### 9.1 Simulated walk

- S1 The app has one location source with two implementations, live Core Location and replay. The engine, views, cues, Live Activity and logger cannot tell them apart.
- S2 Replay follows a leg's main route, or the route with a chosen alternative taken, at walking speed × 1, 2, 5 or 10, with 1 Hz fixes and heading along the track.
- S3 Scripted faults: GPS noise (default 5 m standard deviation), leave the route by N m at decision point k and return, stop for N s inside a zone, drop GPS for N s.
- S4 It runs with the phone locked, so the Live Activity and locked vibration can be checked at a desk.
- S5 Simulated legs are flagged `sim: true` and saved under Test runs; they can never enter a session export.

### 9.2 Wizard-of-Oz fallback

- W1 The leg panel (Section 8) offers: advance to the next decision point; set the active line to the main route or an alternative; fire the turn vibration now; hold the current state while GPS is bad, then release; flag the leg as assisted.
- W2 Each action logs `woz` with the action and current decision point, and `session.json` counts them per leg, so analysis can run with and without these legs (study plan Section 12).
- W3 Using it means taking the participant's phone, which is itself an intervention under the study's rules. In v1 it is for GPS failures only, and the leg is flagged assisted. Remote control from the researcher's own phone would avoid this (Section 12).

## 10 Architecture and iOS risks

One SwiftUI app and one widget extension for the Live Activity, sharing an App Group, with the Mapbox Maps SDK as its only third-party dependency, built for the frozen study phone (iPhone 16 Pro, iOS 27.2). Every view, cue and log line reads one navigation state, fed by one location source that is either live or simulated. Google Maps legs run in a separate module (Section 7.1).

&#91;embedded content: MVP architecture · Wayfarer around one navigation state, control legs in a separate module\]

Views are drawn on the base map; they and the Live Activity also report taps, view changes and updates to the logger, so a simulated walk produces the same log as a field walk.

**Frameworks.** SwiftUI; Mapbox Maps SDK (base map, route overlay, feature queries, offline region); MapKit (Flyover snapshots for the junction images, the overview's imagery and compass mode's turn pictures); Core Location (background updates, heading); ActivityKit and WidgetKit; UserNotifications (fallback vibration); CryptoKit (pack hash); Foundation's XML parser for GPX.

**Background set-up.** Location background mode on; background location updates allowed and a background activity session held for each leg, with the location indicator shown. Live Activities enabled and the Mapbox access token set in Info.plist. The study phone has a passcode set.

### 10.1 Week-1 spike

Six of the eleven risks below can sink a hypothesis, so they are tested on the study iPhone before the rest is built. Each has a fallback decided now.

| Risk | What it would cost | Spike check | Fallback |
| --- | --- | --- | --- |
| Turn vibration does not fire while locked | The only cue with the screen off; the retrace (H5) | Vibration from the background while location runs, 20 tries | Time-sensitive local notification with a silent sound, removed right after delivery so it adds no lock-screen content; check that it vibrates |
| Live Activity rejects or lags junction images | The lock-screen preview, tracked under H3 and H5 | Largest accepted image; update latency after each decision point, from the background | Smaller image; if still unreliable, arrow and minutes only, reported as a deviation |
| iOS stops logging while Google Maps is in front | Control-leg data for H1, H2, H4, H5 | A 15-minute leg with Google Maps navigating: no gap over 2 s in `loc` | Re-arm between legs; last resort a separate GPS logger, noted as uneven logging |
| Lock and unlock not logged, or writes fail while locked | The retrace check counts (H5) | 10 lock and unlock cycles in the background, each logged with the right time | Count from video only |
| Flyover snapshots render flat, or the site lacks Flyover | Places, not streets (C3, H2) | Realistic-elevation snapshots at 55° for 6 junctions at the chosen site | Render from an off-screen MapKit view; hand-made overrides for gaps |
| GPS drift in narrow streets | False off-route events, missed decision points | Field walk of all four legs | Raise `offRoute_m`; hold position (fallback) |
| Compass heading off | Wrong arrow, confounding H2 | Arrow against known bearings at 5 junctions | Calibration in the practice loop; GPS course while walking |
| Battery over 2 h 15 min | Lost session | Full simulated session on battery | Power bank between blocks |
| Base-map offline region incomplete | Blank map or missing arcs mid-walk | Walk one leg in flight mode after import | Larger region margin; keep mobile data on |
| Google Maps link opens a route preview, not navigation | Control legs start differently from Wayfarer legs | Start 10 control legs from researcher mode on the study iPhone | Researcher taps Start in Google Maps; the delay is logged |
| Live 3D compass view stutters, lags the compass, drains the battery or loses imagery on weak data | Compass mode, the design's answer to P2 and P3 | 11 minutes heading-up at walking pace on the study iPhone: smoothness, lag behind the compass, battery, behaviour on weak data | A top-down snapshot of each junction, rendered at import and rotated with the heading |

## 11 Acceptance tests

The pilot starts when all 17 tests pass on the first site pack. Together they cover the study plan's prototype readiness checklist (Section 5). Simulator tests run from the Code tab, where Claude builds, launches and taps through the app; iPhone tests run from Xcode on the study phone, with results brought back to the Code tab (Section 12.1).

| ID | Test | Pass when | Where it runs | Result |
| --- | --- | --- | --- | --- |
| AT1 | Pack validation | The site pack imports with 0 errors, and five broken packs (no main route, alternative never rejoins, decision point beyond `snap_m`, destination over 15 m from the route end, no `decision` waypoints) are each blocked with the right message | Simulator, Code tab | Not run |
| AT2 | Junction images | Every bubble, strip and lock-screen image on all four legs shows the junction in photorealistic 3D with no street or place name, and the arrow on the right exit | Simulator first, then study iPhone | Not run |
| AT3 | Decision points in order | On a simulated walk of each leg, every decision point is passed once, in order, and views reframe within 2 s | Simulator, Code tab | Not run |
| AT4 | Route switch | Taking the alternative in simulation switches the line within `branch_m` + 5 m of the branch, with no prompt, and minutes update | Simulator, Code tab | Not run |
| AT5 | Off route | A simulated 20 m detour logs `off_route` within 7 s, the compass arrow is within ±15° of the rejoin bearing, and `on_route` follows the return | Simulator, Code tab | Not run |
| AT6 | Locked leg | An 11-minute simulated leg with the phone locked: Live Activity updates within 5 s of each decision point, a vibration at every turn, no `loc` gap over 2 s | Study iPhone, Xcode: simulated walk, phone locked | Not run |
| AT7 | Lock and unlock | 10 cycles during a leg each log `lock` and `unlock` within 1 s | Study iPhone, Xcode | Not run |
| AT8 | Control leg | Start leg opens Google Maps walking navigation to the leg's destination, and over 15 minutes: `loc` at 0.9 Hz or more, locks and unlocks logged | Study iPhone, Xcode: field | Not run |
| AT9 | Export | The session folder opens on a Mac, every line parses, the pack hash matches, and the legs match the run sheet | Simulator first, then study iPhone | Not run |
| AT10 | Camera sync | The flash is visible on the head camera, and logged events line up with video within 100 ms across a leg | Study iPhone, Xcode: field | Not run |
| AT11 | Field legs | All four legs walked with the phone: every decision point passed correctly, at most 1 false off-route per leg, minutes within 1 of the real time to arrival | Study iPhone, Xcode: field | Not run |
| AT12 | Fallback | Each leg-panel action works, logs `woz` and flags the leg assisted | Simulator, Code tab | Not run |
| AT13 | Participant mode closed | No path from participant mode to researcher mode, search or settings without the passcode | Simulator, Code tab | Not run |
| AT14 | Full session | A simulated session (practice and four legs) on battery ends with at least 40% charge and no crash or lost log | Study iPhone, Xcode: simulated session on battery | Not run |
| AT15 | Base map | At every decision point the overview shows parks, water and busy areas tinted with no labels or POIs, compass arcs line up with those areas, and the map still loads with the network off | Simulator first, then study iPhone offline | Not run |
| AT16 | Compass mode | At 5 junctions the inner ring lines up with the street within ±10° as the phone turns, follows the compass without visible stutter and shows no names; the preview sheet shows the first turn outside the ring with its minutes | Study iPhone, Xcode: field | Not run |
| AT17 | View changes | Every change in Section 4.5 completes when released past two thirds or flicked, springs back otherwise, returns to the view it came from, and logs one view event | Simulator, Code tab | Not run |

## 12 Build plan and decisions

The build fits the study plan's weeks 1–5, with the spike first and the pilot in week 6. Each week ends on the acceptance tests it unlocks, so the build is checked as it goes rather than all at the end. The first site pack is needed by week 3 for real junction images.

&#91;embedded content: Build plan · 5 build weeks, 2 gates, pilot in week 6\]

### 12.1 Where each step runs

Mason builds with Claude in two places, on the same Mac and the same project folder. The Claude app's Code tab writes the code, builds it and checks it in the iOS Simulator; Xcode handles signing and everything that needs the study iPhone, because Claude can drive simulated devices only, not a physical phone.

| Step | Where | Why there |
| --- | --- | --- |
| Project set-up: app and widget targets, App Group, Mapbox package | Code tab writes it; Xcode confirms Signing & Capabilities | Claude creates the files; signing, background location and Live Activities are checked in Xcode's panel |
| Each week's modules and the build-and-fix loop | Code tab | Claude runs the build itself and fixes errors without copy and paste |
| Route engine and site-pack unit tests | Code tab | Pure logic, testable without a device |
| Views, view changes and simulated walks | Code tab with its iOS Simulator pane | Claude can launch, tap through and screenshot the app |
| SwiftUI previews and small fixes while in Xcode | Xcode's own Claude agent (Xcode 26.3 or later) | Builds and checks previews in place |
| Week-1 spike, iPhone-only tests, pilot builds | Xcode on the study iPhone | Compass heading, locked vibration, background logging, Google Maps and the lock-screen Live Activity only behave for real on the phone |
| Battery and smoothness checks (AT14, AT16) | Xcode Instruments on the study iPhone | Measures the real device |

**Weekly loop.** The Code tab builds the week's modules until their Simulator tests pass. Mason then runs that week's iPhone tests from Xcode and brings the results back to the Code tab as screenshots, notes or test-run logs. The week closes when both sets pass (Section 11).

**Set-up before week 1**

- [ ] Xcode 27 with the iOS 27.2 SDK, to match the study phone. Confirm the Code tab's Simulator pane works with it: its docs still said Xcode 26.x, while a 16 Nov update needs Xcode 27.1.
- [ ] Claude desktop app up to date, with a local Code tab session on the project folder; the Simulator pane does not reach cloud sessions.
- [ ] This spec saved in the project folder as Markdown, with a CLAUDE.md listing the build commands, scheme names, and which tests are Simulator-only and which iPhone-only.
- [ ] Apple developer team, Mapbox access token and App Group set once in Xcode.
- [ ] Study iPhone registered for development, with Google Maps installed; Google Maps cannot run in the Simulator.

**Data.** Simulator screenshots go to Anthropic under normal conversation retention, and participant GPS tracks and video are personal data under the study's ethics approval. Debug with researcher test runs and simulated legs, never with participant session exports.

Sources: [Claude Code iOS Simulator pane](https://code.claude.com/docs/en/desktop-ios-simulator), [Xcode 26.3 agentic coding](https://apple.com/newsroom/2026/02/xcode-26-point-3-unlocks-the-power-of-agentic-coding), [iPhone Duo update, 17 Nov 2026](https://www.thetechoutlook.com/new-release/software-apps/claude-code-on-desktop-now-supports-iphone-duo-in-the-ios-simulator/).

### 12.2 Decisions

Every open decision is settled as recommended; only the study site is still to pick.

| Decision | Choice | Why |
| --- | --- | --- |
| Who builds it | Mason, with Claude in the Code tab, plus Xcode for signing and the study iPhone (Section 12.1) | The Code tab writes, builds and tests in the Simulator; only Xcode can run on the phone |
| Map platform | Mapbox base map and route overlay; Apple Flyover junction images | Section 6.1 |
| Google Maps legs | A separate control-leg module opens Google Maps and logs the leg | Same logger in both conditions, nothing added to Wayfarer (Section 7.1) |
| Google Maps vibration timing | Recorded in the week-1 spike | So the build copies it before the pilot |
| Off-route behaviour | No reroute; the arrow points back to the route | Principle 05; the intervention rule covers lost walkers |
| Fallback access | On the study phone in v1 | Remote control only if the pilot shows frequent GPS failures |
| First study site | Still to choose, by week 2 | Shortlist only areas where Flyover 3D covers every decision point; Oslo, Bergen, Stavanger and Trondheim have it |
| Compass mode's inner ring | Heading-up base map, and at a turn its picture from straight above (Flyover, else Mapbox Satellite); the preview sheet uses the sheet pictures | Mason, 6 Dec: a live MapKit view needs mobile data and shows nothing where its tiles don't load; a picture from straight above turns with the phone as it is (Section 4.3) |
| Moving between views | Gestures as designed; morphs simplified to slide-and-grow with a crossfade | Keeps the continuity without re-rendering cameras mid-gesture (Section 4.5) |

### 12.3 To sync back to the study plan

- Section 5 conditions table: chimes are not built in the MVP, rather than built in and switched off.
- Sections 5, 7 and 10: "turn list" becomes "next turns" in the views table, the familiarisation tour and the feature cards, and the compass-mode card names its 3D junction and next-turn preview. The paper's Table 6 needs the same change.
- Section 6 route selection: shortlist routes where Apple Flyover 3D covers every decision point.
- Section 11: the design's two-view split (overview for P1 and P4, compass mode for P2 and P3) can be checked from which view was on screen before each decision point.
- Config tab Sections 1–3: drop `areas.gpx`; parks, water and busy areas come from the base map. Decision points must be marked in the GPX; auto-detection is deferred.
- Config tab Section 5: the overview uses Mapbox; bubbles, strips and lock-screen images are Apple Flyover snapshots, and compass mode is a live Apple 3D view.
- Section 14: record Google Maps' turn vibration in the week-1 spike, not only in the pilot.
