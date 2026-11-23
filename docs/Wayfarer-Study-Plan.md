# Wayfarer Study Plan: Paired Walks with Retrace (Draft)

Nov 1, 2026 · @Mason

## 1 Purpose and scope

The study tests whether Wayfarer's core move improves walking over Google Maps turn-by-turn walking navigation, and whether participants attribute the change to the design's characteristics. That move is to show each decision point as the place itself, joined by simple lines and the restorative areas around it ([design plan](https://claude.ai/artifact/5uY439PB6Z8Gmgc4sCHs1m), 27 Oct, since updated). The design pairs two views: the bird's-eye overview carries exploration and memory (P1, P4), and compass mode, with the walker's junction in 3D and the next turns above it, carries affordances and glanceability (P2, P3).

**Design in one paragraph.** 12 participants each walk two matched routes of about 750 m, one with Google Maps turn-by-turn navigation and one with Wayfarer, counterbalanced for app, route and order. After each outbound walk they walk back to the start with the same app available but locked, and may check it whenever they want. A head-mounted camera, the phone's screen and logs, the researcher's event log, short surveys and a video-cued interview are combined so that each hypothesis has behavioural, self-report and attribution evidence.

**Why turn-by-turn.** Participants are new to the study area, and 70.3% of pedestrians prefer turn-by-turn in unfamiliar areas (Savino et al. 2026), so it is what they would most likely use. It is also the baseline the paper's research questions already name. Turn-by-turn is known to weaken route memory (Ishikawa et al. 2008; Brügger et al. 2019), so gains on H4 and H5 show an improvement over standard practice, not over route preview.

**What it can and cannot claim.** It compares the whole design against the control, so it cannot isolate single features (paper Table 10). Audio is not a core characteristic of the design and is switched off, and both apps vibrate the same Google Maps way at turns, so neither sound nor vibration is tested: the comparison is of what each app shows (Section 5). Mechanism evidence comes from logs of which view was used before each decision point and from participants' explanations. A lab study with feature ablations is a possible follow-up (Section 14).

This is a working draft. Once settled, it replaces the study stub in Section 7 of Glance Now, Remember Later: Guiding Walkers in the Vocabulary of Landmarks and Affordances (Draft); the changes needed there are listed in Section 14.

## 2 Hypotheses and success criteria

Seven hypotheses, one per problem plus the model, the pairing of views and attribution, each with a primary measure and a rule for what counts as support, set before any data is collected. All predictions compare Wayfarer with Google Maps turn-by-turn navigation within the same participant.

| ID | Problem | Prediction with Wayfarer | Primary measure | Secondary measures |
| --- | --- | --- | --- | --- |
| H1 | P1 Exploration | More off-route options noticed and taken; the walk feels more restorative | Planted alternative taken (yes/no); options noticed (count) | Restoration (PRS-11, ROS); stress change; stated reasons naming the place |
| H2 | P2 Landmarks and affordances | Fewer wrong-street choices and orientation-confusion events at decision points | Confusion events + wrong turns per decision point | Navigation confidence; landmarks and affordances recalled |
| H3 | P3 Glanceability | Fewer and shorter glances; less hesitation at junctions | Glances per 100 m; mean glance duration | Total glance time; hesitation time; share of glances via lock screen |
| H4 | P4 Encoding | Better memory of the route walked | Junction recognition and sequence score | Pointing error to start; errors on the retrace |
| H5 | Model (2.1) | Fewer checks on the retrace, and a larger drop from outbound to retrace | Checks per 100 m on the retrace | Retrace ÷ outbound check ratio; decision points passed without a check |
| HA | Attribution | Participants explain differences by the design's characteristics, and their explanations match what they did | Share of participants who attribute a difference to a characteristic, spontaneously or when prompted | Attributions that match logged behaviour at the same moment |
| HV | View pairing | The overview is used between turns and credited for alternatives and memory (P1, P4); compass mode is used near decision points and credited for turn choices and quick checks (P2, P3) | Share of each view's glances in the 20 s before a decision point | Per-view ratings 0–5 on P1–P4 (Survey C) beside the design team's scores; interview attributions by view |

**Support rule (proposed; confirm after the pilot).** A hypothesis counts as supported when all three hold:

1. At least 9 of 12 participants (75%) differ in the predicted direction.
2. The median paired difference reaches the smallest effect of interest: 20% fewer glances per 100 m or 20% shorter mean glance (H3, H5), at least 3 more participants taking the planted alternative (H1), or 0.5 scale points on PRS-11 (H1).
3. At least half of participants link the difference to the related characteristic in the interview, and those links match their behaviour (HA).

**Counts against** when the median difference runs the other way, or when 6 or fewer of 12 differ in the predicted direction and interviews point to another cause, such as novelty or the route. Anything in between is reported as inconclusive. Negative and inconclusive results are reported alongside positive ones.

**HV support (proposed).** Supported when, for at least 9 of 12 participants, compass mode has a larger share of its glances in the 20 s before decision points than the overview, and mean ratings put the overview above compass mode on P1 and P4 and compass mode above the overview on P2 and P3. Compass mode opens only on request, so if most participants rarely open it, HV is reported as untested.

## 3 Study design

A within-subjects field study with one factor, the app (Wayfarer or Google Maps turn-by-turn navigation), run in one session of about 2 h 15 min per participant. Each participant walks two blocks. A block is one outbound walk from the base to a destination on one route, short tests at the destination, a retrace back to the base with the same app, and short tests at the base.

&#91;embedded content: session flow · two blocks of five steps, then the interview\]

Block 2 repeats the five steps with the other app and route. The photo tests sit after the walk back, so they cannot cue it.

**Counterbalancing.** App and route are crossed and order is balanced, giving four sequences. With 12 participants, each sequence is used three times, assigned from a randomised schedule fixed before recruitment.

| Sequence | Block 1 | Block 2 | Participants |
| --- | --- | --- | --- |
| S1 | Wayfarer · Route A | Google Maps · Route B | P01, P05, P09 |
| S2 | Google Maps · Route A | Wayfarer · Route B | P02, P06, P10 |
| S3 | Wayfarer · Route B | Google Maps · Route A | P03, P07, P11 |
| S4 | Google Maps · Route B | Wayfarer · Route A | P04, P08, P12 |

**Why a retrace.** Walking back with the app available but locked tests the model's return link (H5) within one session: if the outbound walk built a mental map, the walker needs fewer checks on the way back. Lanini-Maggi et al. (2023) used this setup and found fewer map consultations when retracing after landmark-rich instructions. A retrace sees each junction from the other side, so it tests route and survey knowledge rather than a repeat of the same trip; a delayed repeat walk is left for future work.

## 4 Participants

12 participants, three per sequence; if recruitment falls short, 8 (two per sequence) is the minimum that keeps the design balanced. Twelve also matches the point at which interview themes typically saturate (Guest et al. 2006). The study is exploratory: it looks for consistent, attributable differences, not population estimates.

**Inclusion**

- Adults aged 18 or over who can walk about 4 km at an easy pace over 2 hours.
- Smartphone owners who use Google Maps for walking at least once a month and have used its turn-by-turn walking navigation, so the control is familiar.
- Normal or corrected-to-normal vision; fluent in the study language.
- Unfamiliar with the study area: rates it 1 or 2 on a 1–5 familiarity scale on a screening map, and has not walked its streets in the past year.

**Exclusion**

- Involvement in, or prior exposure to, the Wayfarer design.
- Conditions that make 2 hours of walking or a head-mounted device unsafe.
- Colour-vision deficiency is recorded, not excluded, since the design should not rely on colour alone (paper Section 4).

**Recruitment.** University mailing lists, posters and local social media, with an online screening form. Aim for a spread of age and gender, and record recruits from HCI or design programmes, who may read the study's intent more easily.

**Baseline, collected online before the session (about 10 min):** demographics; navigation-app habits (apps used, how often, and whether they use route preview, turn-by-turn or both); and the Santa Barbara Sense of Direction Scale (Hegarty et al. 2002), used to describe the sample and to check whether effects differ for weaker and stronger navigators.

## 5 Conditions and apparatus

Both conditions run on the same study phone, with the same headphones, camera and GPS logging, so they differ only in the app. Google Maps is used as shipped; its interface and data cannot be controlled, so the screen recording documents what it showed on each walk.

| Aspect | Google Maps turn-by-turn (control) | Wayfarer |
| --- | --- | --- |
| Set-up | Walking navigation to the destination started from researcher mode; heading-up view with the next-turn banner, street names and distances | Route loaded; opens on the bird's-eye overview |
| Allowed | Follow the guidance; pan, zoom, re-centre, open the step list or route overview; no new search | All four views: bird's-eye overview, next turns, compass mode with its next-turn preview, lock screen; moving between them by tapping a bubble, pulling the compass preview down, or swiping up |
| Alternatives | Grey alternatives before Start, if Google Maps offers any; automatic reroute when the walker leaves the route; recorded, not forced | Planted alternative drawn as bubbles, priced in extra minutes |
| Lock screen | Whatever Google Maps shows on the iOS lock screen during navigation, as shipped; recorded | Next-junction preview with minutes left |
| Haptic and audio | Voice guidance off; the app's default vibration | Google Maps-style turn vibration, matched to the control's timing and pattern; chimes built in but switched off for the study |
| Retrace | Navigation from destination to base started the same way | Return route loaded, with its own junction bubbles |

**Sound and vibration are not tested.** Audio is not one of Wayfarer's core characteristics. The prototype keeps optional chimes with an off switch, since walkers do not always wear headphones, but they are off for the study. Wayfarer also copies Google Maps' turn vibration in place of the design plan's left and right pulse patterns. Both apps therefore guide by screen and the same vibration, and no headphones mask the street sound the restoration measures depend on. If the paper mentions the optional chimes, prior work supports directional audio for walking ([Jones et al. 2008](https://researchcommons.waikato.ac.nz/entities/publication/3f0cd70e-c304-42ed-b003-dc24e6abc09b); [Clemenson et al. 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8032695)).

**Equipment**

- **Study phone:** one iPhone 16 Pro on iOS 27.2 for both apps, automatic updates off, with a passcode set (needed to log unlocks), auto-brightness, notifications off, full battery and a power bank.
- **Audio:** off in both conditions and no headphones: Wayfarer's chimes are switched off and Google Maps' voice guidance is off.
- **Glance recording:** an eye-level head-mounted camera at 30 fps or more, framing the phone and the street ahead.
- **Screen recording:** on the study phone in both conditions, to see what was on screen at each glance and to log pan and zoom in Google Maps.
- **App log:** in Wayfarer legs, time-stamped view changes, bubble taps, compass-mode opens, unlocks, Live Activity updates and cue events. In Google Maps legs the same app runs in the background and logs GPS, locks and unlocks. iOS does not report a screen wake without an unlock, so lock-screen glances are counted from video.
- **GPS track:** 1 Hz in both conditions, from the study app's logging, to reconstruct the path, wrong turns, alternatives taken and walking speed.
- **Researcher's log:** a tap-logging app on the researcher's phone for time-stamped events (Section 9).
- **Sync:** a clap and the phone's screen flash in view of the camera at the start of each leg.

**Prototype readiness, checked in the pilot**

- [ ] GPS position and compass heading stable on all four legs (two routes, out and back)
- [ ] Site pack validates, and every bubble out and back is checked in researcher mode, including the planted alternatives
- [ ] Lock-screen preview (Live Activity) updates after each turn
- [ ] View changes run smoothly on the study iPhone: tap a bubble, pull the compass preview down, swipe up or tap back to return
- [ ] Turn vibration matches Google Maps' timing and pattern on the study iPhone and fires with the phone locked; the sound switch turns the chimes off
- [ ] Logging complete and time-synced with the camera
- [ ] Wizard-of-Oz fallback written down for any part that is not reliable; any use is logged per walk

The prototype is an iOS app that loads each study site from GPX files. File formats, researcher mode and the iOS risks to test first are in Prototype configuration (iOS).

## 6 Routes

Two routes, A and B, leave the same base in different directions, so both blocks start and end in one place and neither route is visible from the other. Each is about 750 m one way, with 5–6 decision points, and has one planted alternative that passes a restorative place for 2–4 extra minutes.

A site is defined entirely by GPX files and a short settings file (Prototype configuration (iOS)), so the study can run in any city or area without changing the app. The first site is still to be chosen.

| Criterion | Target for each route | A and B must match within |
| --- | --- | --- |
| Length, default path | 700–800 m one way | 10% |
| Decision points | 5–6, where the route turns or a wrong choice is plausible | Same count |
| Turn mix | Left and right turns balanced; at least one straight-on at a junction | ±1 of each |
| Junction types | At least one hard junction (5 or more arms, an offset crossing or a square) | Same number of hard junctions |
| Planted alternative | Passes a park, waterfront or quiet green street, rejoins the route, costs 2–4 min | Similar extra time and type of place |
| Street character | Mix of busy and quiet streets; no long stretch on one straight street | Similar share of busy street |
| Safety | Signalised crossings where possible; no unprotected crossings of major roads | — |
| Unfamiliarity | Outside commuting and campus areas of the recruitment pool | — |

**Selection steps**

1. Shortlist 4–5 candidate routes on the map and 3D imagery Wayfarer uses, checking that every decision point can be rendered.
2. Walk each candidate in both directions; time it, photograph every junction from the approach side, and note crossings and hazards.
3. Check what Google Maps shows for each: default route, any alternatives offered before Start, the instruction at each decision point, and whether the park is visible on the navigation screen.
4. Pick the best-matched pair; assign which one is A by coin toss. Trace Google Maps' default walking route for each as its main GPX file, so both apps guide along the same path, and build the site pack.
5. Choose 2 foil junctions per route: real junctions nearby that are not on the route, photographed the same way and marked as foil waypoints, for the recognition test.
6. Confirm the pair in the pilot: completion times within about 1 minute of each other and no route systematically harder.

A short practice loop of 200–300 m near the base, overlapping neither route, is used for familiarisation with both apps.

## 7 Session procedure

One session of about 2 h 15 min, in daylight and without heavy rain; weather and temperature are recorded for each block. One researcher runs every session: they follow each walk, run the surveys and do the interview. Steps 3–5 are repeated for block 2 with the other app and route.

1. **Arrival and set-up (10 min).** Recap consent, including video. Fit the head camera, check that it frames the phone and the street ahead, and check sync. Framing script: *"We're comparing two ways of showing a walking route. We want to learn what works and what doesn't in each, so criticism is as useful as praise."* Do not say which app is the team's.
2. **Familiarisation (12 min).** Walk the practice loop once with each app, in the order of the blocks. Wayfarer gets a scripted tour of its four views, the gestures between them and its cues, and the participant opens compass mode at least once; Google Maps gets its turn-by-turn set-up and rules (Section 5). Both tours are timed to the same length.
3. **Before the walk (2 min).** Rate current stress and mental fatigue (0–10). Up to 60 seconds to look at the route in the app before setting off, in both conditions. The researcher starts each leg in researcher mode, which opens Google Maps straight into walking navigation for control legs.
4. **Outbound walk (about 11 min).** Script: *"Please walk to \[destination\] with this app. There's no time limit and no right route: choose your way as you would on a free afternoon. Hold and check the phone however you normally do. I'll walk a few metres behind and won't help with directions, but I'm here if anything is unsafe. You don't need to talk, but feel free to say what comes to mind."* The researcher stays 5–10 m behind, out of the participant's line of sight, and logs events (Section 9).
5. **At the destination (7 min).** Without the phone: *"Point to where we started."* The researcher reads the bearing along the arm with a compass. Then Survey A on a tablet (Section 10).
6. **Retrace (about 11 min).** The return route is loaded, with navigation started in Google Maps, and the phone locked. Script: *"Now please walk back to where we started. Put the phone where you'd normally keep it, and check it whenever you want: this isn't a test of whether you can do without it."*
7. **At the base (5 min).** Survey B: junction recognition and sequence, landmark recall, retrace confidence. These follow the retrace so that no junction photo cues the way back.
8. **Break (10 min).** Water and a seat. The researcher queues 2–3 tagged clips from the block for the interview.
9. **Block 2 (about 38 min).** Steps 3–7 with the other app and route.
10. **Interview (25 min).** Opens with Survey C (3 min), then video-cued and semi-structured (Section 10), audio-recorded.
11. **Debrief (4 min).** Explain which app is the team's and what the study tests, pay the participant, and ask them not to discuss the study with potential participants.

**Intervention rules.** The researcher steps in only if something is unsafe, the participant is more than 100 m off any route, or they have been lost for more than 3 minutes. Any intervention is logged and that leg is flagged as assisted.

## 8 Measures

Every hypothesis has at least one behavioural measure, which does not depend on what participants say, and one self-report or interview measure. Glance measures come from video in both conditions, so the uneven app logging affects only the attribution analysis. Counts are normalised per 100 m of the path actually walked.

| Hyp. | Measure | How it is taken | Source | When |
| --- | --- | --- | --- | --- |
| H1 | Planted alternative taken | Path enters and follows the alternative | GPS track, video | Outbound |
| H1 | Options noticed | Open question: other ways you could have walked; valid, distinct options counted | Survey A | Destination |
| H1 | Perceived restorativeness | PRS-11 (Pasini et al. 2014), 0–10, about the streets walked | Survey A | Destination |
| H1 | Restorative outcome | Restoration Outcome Scale (Korpela et al. 2008), 6 items | Survey A | Destination |
| H1 | Stress change | Stress 0–10 before minus after the outbound walk | Surveys | Before, destination |
| H2 | Confusion events | Hesitations, look-arounds and verbal confusion per decision point (Section 9) | Video, researcher's log | Outbound |
| H2 | Wrong-street choices | Enters a wrong street by 10 m or more | GPS track, video | Outbound |
| H2 | Navigation confidence | "How sure were you which way to go at each junction?" 1–7 | Survey A | Destination |
| H2 | Landmarks and affordances recalled | Free recall of things seen and where; counted and coded for whether they sit at a decision point | Survey B | Base |
| H3 | Glances per 100 m | Glance definition in Section 9 | Head camera | Outbound |
| H3 | Mean glance duration, total glance time | Same | Same | Outbound |
| H3 | Hesitation time | Seconds below 0.5 m/s within 15 m of a decision point, traffic waits excluded | GPS track, video | Outbound |
| H3 | Glance type | Lock-screen glance, unlock, or in-app use by view (overview, next turns, compass mode); pan and zoom time in Google Maps | App log, screen recording | Both legs |
| H3 | Workload | NASA Raw TLX (Hart & Staveland 1988), 6 items | Survey A | Destination |
| H4 | Junction recognition and sequence | 6 route junctions + 2 foils as approach photos: pick the route's junctions, then order them; hits, false alarms, Kendall's tau | Survey B | Base |
| H4 | Pointing error | Absolute error in degrees, pointing to the base | Researcher | Destination |
| H4 | Retrace errors | Wrong-street choices on the way back | GPS track, video | Retrace |
| H5 | Checks per 100 m on the retrace | Every glance, lock-screen wake or unlock | Video, app log | Retrace |
| H5 | Outbound-to-retrace ratio | Retrace checks per 100 m ÷ outbound checks per 100 m | Derived | — |
| H5 | Decision points passed without a check | No check in the 20 s before reaching the point | Video | Retrace |
| HA | Attributions | Interview statements linking a difference to a characteristic, spontaneous or prompted | Interview | End |
| HA | Behaviour-matched attributions | Statement matches the view used and the outcome at that moment | App log, video, interview | Analysis |
| HA | Feature ranking | Feature cards ranked by how much each helped or hindered | Interview | End |
| HV | View use near decision points | Share of glances at each Wayfarer view in the 20 s before a decision point vs. between turns; compass-mode opens per leg | App log, video | Both legs |
| HV | Per-view ratings | Each Wayfarer view and Google Maps rated 0–5 on noticing other ways (P1), matching the junction to the street (P2), reading it at a glance (P3) and remembering the route (P4); the design plan's scale | Survey C | End |
| All | Usability | UEQ-S (Schrepp et al. 2017), 8 items | Survey A | Destination |
| All | Preference | Which app for a walk like this, and when the other | Interview | End |

Covariates: Santa Barbara Sense of Direction score, navigation-app habits, walking speed, weather, block order and route.

## 9 Observation and video coding

Glances and events are coded from video after the session, not counted live; the researcher's live log only time-stamps moments to check and to use in the interview. Each decision point has a 15 m zone on the approach, marked on the route map, so events can be assigned to it.

**Glance definition** (following ISO 15007, which defines glance duration from the moment gaze moves to a target until it moves away):

- **Start and end:** a glance runs from the first frame in which the lit display enters the central third of the image with the head pitched toward it, to the first frame it leaves. Gaps under 300 ms are merged into one glance, and glances under 120 ms are dropped.
- **Type:** each glance is tagged as lock screen, unlock, or in-app, and in Wayfarer by the view on screen, using the screen recording and the app log.

The merge and minimum thresholds are proposed and are checked on pilot video.

**Event codes**

| Code | Definition | Scored from |
| --- | --- | --- |
| Hesitation | Speed below 0.5 m/s or a stop of 2 s or more inside a decision-point zone, not caused by traffic or a signal | GPS track + video |
| Look-around | Head turns scanning two or more directions inside a zone | Video |
| Verbal confusion | Spontaneous utterance of uncertainty ("which way", "is it this one?") | Video audio |
| Wrong street | Enters a street off every route by 10 m or more | GPS track + video |
| Recovery | Self-corrected or assisted; time from wrong street to back on route | GPS track + video |
| Alternative taken | Follows the planted alternative to where it rejoins | GPS track |
| Assisted | Researcher stepped in (Section 7) | Researcher's log |

**Researcher's live log.** One tap per event (hesitation, confusion, wrong street, alternative taken, safety, interview moment) plus a voice or text note. The tags pick the 2–3 clips per block shown in the interview: one hesitation or error, one confident decision point, and one check or no-check moment on the retrace.

**Reliability.** The codebook is refined on pilot video. Two coders independently code 25% of legs (3 participants, all four legs), chosen across sequences. Targets are Cohen's kappa of at least .70 for event codes and an ICC of at least .80 for glance counts per leg. Disagreements are resolved by discussion and the codebook is updated. Coders can see which app was used, so the second coder should be someone not involved in the Wayfarer design.

## 10 Surveys and interview guide

Surveys are kept short so they fit on a tablet at the destination; the interview carries the attribution question and comes after both blocks, so both apps are discussed with the same questions.

| Survey | When | Items | Time |
| --- | --- | --- | --- |
| Baseline | Online, before the session | Demographics; navigation-app habits; Santa Barbara Sense of Direction Scale (15 items) | 10 min |
| Before each walk | Base | Stress 0–10; mental fatigue 0–10 | 1 min |
| A | Destination, each block | Stress 0–10; PRS-11; Restoration Outcome Scale; NASA Raw TLX; UEQ-S; navigation confidence 1–7; open: other ways you could have walked, whether you took one and why | 6 min |
| B | Base, after each retrace | Junction recognition and sequence (8 photos); free recall of things seen and where; retrace confidence 1–7 | 5 min |
| C | End of session, before the interview | Rate the overview, next turns, compass mode, lock screen and Google Maps 0–5 on: noticing other ways to go; matching the junction to the street; reading it at a glance; remembering the route | 3 min |

**Interview (25 min).** Semi-structured and video-cued. Rules: ask the same questions about both apps; ask open questions before naming any feature; never explain or defend the design; count whether each attribution was spontaneous or prompted.

1. **Open recall.** "Walk me through the first walk. What did you look at on the phone, and when?" Then the same for the second walk. "What, if anything, felt different between the two?"
2. **Moments (video-cued).** For each queued clip: "What were you thinking here? What were you looking for on the screen? What told you which way to go?"
3. **Exploration.** "Did you notice other ways you could have gone? What made you take it, or not?" "How did the walk itself feel, the streets and places you passed?"
4. **Way back.** "On the way back, how did you know where to go? What did you remember, and from where: the street, the phone, or both?"
5. **Features (prompted).** Show a card for each Wayfarer feature and for each Google Maps feature: instruction banner with street name and distance, route line, automatic reroute, lock-screen notification. Ask the participant to sort them into helped, hindered or didn't notice, then rank the helped pile. For each card: "Was there a moment this helped or got in the way?" Wayfarer cards: overhead junction bubbles; simple lines between bubbles; alternatives priced in minutes; tinted parks, water and busy areas; next turns; compass mode with its 3D junction view and next-turn preview; lock-screen preview. Then: "When did you use the overview, and when compass mode? What did each help with?"
6. **Close.** "Which would you use for a walk like this, and when would you choose the other?" "Is there anything we didn't ask that we should have?"

## 11 Analysis plan

Each hypothesis is judged by the support rule in Section 2, combining a paired quantitative comparison, behavioural evidence from logs, and interview attributions. With 12 participants, effect sizes and consistency across people carry the argument; p-values are reported but not relied on.

**Quantitative**

- For each measure, compute each participant's paired difference (Wayfarer minus Google Maps). Report medians and IQRs per condition, the Hodges–Lehmann estimate of the difference with a bootstrap 95% CI, and how many of 12 participants moved in the predicted direction.
- Wilcoxon signed-rank tests on the five primary measures, with Holm correction; all other tests are labelled exploratory. Binary outcomes, such as taking the planted alternative, use McNemar's exact test.
- Check order and route effects with a plot per sequence. If the data allow, fit a mixed model with app, route and order as fixed effects and a random intercept per participant. With 12 people this is descriptive only.
- For H5, compare retrace checks per 100 m between apps, and the outbound-to-retrace ratio between apps. For HV, compare each Wayfarer view's share of glances in the 20 s before decision points, and set participants' mean ratings per view and problem beside the design team's 0–5 scores.
- Report every measure from Section 8, including those that show no difference.

**Qualitative**

- Transcribe interviews verbatim. Analyse them with reflexive thematic analysis (Braun & Clarke 2006).
- Start from a deductive codebook built on the characteristics C1–C6 and problems P1–P4, and add inductive codes for anything else, such as novelty, trust, safety or battery worry.
- Code each attribution for feature, direction (helped or hindered), and whether it was spontaneous or prompted.
- A second coder codes 3 transcripts; disagreements refine the codebook rather than produce a reliability score.

**Triangulation for attribution (HA)**

Build a joint display: one row per participant and hypothesis, showing the quantitative direction, the behavioural evidence at the relevant moments, and the attribution quote. An attribution counts as behaviour-matched when what the participant says caused a moment agrees with the log and video at that moment. For example, "I glanced at the lock screen and knew which corner" counts when the log shows a lock-screen wake in the 20 s before that decision point and the video shows no hesitation there. Unmatched attributions and cases that run against a hypothesis are reported, not dropped.

## 12 Threats to validity

The biggest risks are that participants favour or penalise Wayfarer for being new, and that self-reported attributions are trusted too much. Each threat below has a mitigation in the protocol, and the ones that remain go into the paper's limitations.

| Threat | How it could bias results | Mitigation |
| --- | --- | --- |
| Familiarity and novelty | Google Maps is familiar; Wayfarer is new, which may help (novelty) or hurt (learning) | Recruit Google Maps users who have used its walking navigation; practice loop with both apps; compare Wayfarer glances in the first and second half of each walk |
| Demand characteristics | Participants guess which app is the team's and praise it | Neutral framing; app ownership revealed only at debrief; open questions before prompted ones; spontaneous and prompted attributions counted separately; one researcher runs every interview from the Section 10 script, and the second coder flags leading questions in transcripts |
| Self-report of causes | People are poor at reporting what caused their own behaviour (Nisbett & Wilson 1977) | Attributions count only as support when they match logged behaviour (Section 11) |
| Uneven logging | Google Maps cannot be logged, so its usage detail is thinner | Glance and event measures come from video in both conditions; screen recording covers Google Maps interactions; the gap is stated as a limitation |
| Uncontrolled control | Google Maps may show different alternatives or change between sessions | Use one app version for the whole study; record what it showed on each walk |
| Baseline known to weaken memory | Turn-by-turn is documented to reduce route memory, so gains on H4 and H5 partly restate prior findings | Frame H4 and H5 as improvement over standard practice; name route preview as a stronger baseline for future work |
| Observer presence | Being followed changes behaviour; participants may look back for help | Researcher 5–10 m behind and out of sight line; same in both conditions; no help except under the intervention rules |
| Route differences | One route is easier or greener, masking the app effect | Matching criteria (Section 6); route crossed with app; pilot timing check; route kept in the analysis |
| Order and fatigue | Second block benefits from practice or suffers from tiredness | Order counterbalanced; break between blocks; routes kept to about 750 m |
| Retrace is not a repeat trip | Walking back tests reversed route knowledge, not repeated use | Stated in the paper; a delayed repeat walk is future work |
| Test order cueing memory | Junction photos before the retrace would help the way back | Only the pointing task comes before the retrace; photo tests come after |
| Prototype failure | GPS drift, a missing bubble or a failed cue looks like a design weakness | Readiness checklist in the pilot; failures logged; analysis run with and without flagged legs |
| Optional views go unused | Compass mode opens only on request; if few open it, its role (HV) cannot be judged | Practice loop includes compass mode and the gestures; opens logged per leg; no prompting during walks |
| Weather and time of day | Rain or crowds change glances and restoration | Daylight only, no heavy rain; weather recorded; both blocks in the same session |
| Small sample | Effects are estimated imprecisely; chance patterns look meaningful | Support rule fixed in advance; effect sizes with CIs; findings framed as exploratory |

## 13 Ethics, safety and data

The study needs ethics approval and a data-protection review before recruitment, mainly because it records video and GPS in public. The review goes through \[institution\]'s process, including a data-protection notification (for example to Sikt, if run at a Norwegian institution).

**Consent**

- Written informed consent covering walking, video and audio, GPS tracks and screen recordings, with the right to withdraw at any time without giving a reason.
- Separate opt-in consent for using clips or stills in publications, with faces blurred.

**Bystanders.** Head-camera video will capture passers-by. Footage is used only for coding, and bystanders' faces are blurred in anything shown outside the team.

**Safety**

- Each route gets a risk assessment, covering crossings, traffic and surfaces.
- Participants are told they may stop to look at the phone at any time.
- The researcher can stop a walk. Walks stop for unsafe behaviour, distress, fatigue or bad weather.
- Walks run in daylight only. The researcher carries a charged phone and the session's emergency contact.

**Data**

- Pseudonymous IDs (P01–P12) are used throughout; the key is stored apart from the data.
- Data is kept on institution-approved storage.
- Raw video is deleted \[x months\] after coding. Transcripts are pseudonymised before analysis.

**Compensation.** \[Amount or gift card\] for a session of about 2 h 15 min, paid even if the participant withdraws partway through.

## 14 Pilot, timeline and open decisions

A pilot with 2–3 people, not counted in the 12, comes before recruitment. It checks that the routes are matched, the prototype holds up on all four legs, glances can be coded from the video, and the session fits in about 2 h 15 min.

**Pilot checks**

- [ ] Route A and B completion times within about 1 minute; no route systematically harder
- [ ] Prototype readiness checklist passed (Section 5)
- [ ] Glance merge and minimum thresholds workable on the video (Section 9)
- [ ] Google Maps' turn vibration timing and pattern recorded on the study iPhone, and Wayfarer's matched to it
- [ ] Surveys fit the stated times; interview fits 25 min
- [ ] Smallest effects of interest and the support rule confirmed or revised (Section 2)

**Timeline (estimate, in weeks from the start)**

1. Weeks 1–2: ethics and data-protection submission; shortlist and walk candidate routes; iOS spike on locked-phone vibration, Live Activity images and background logging.
2. Weeks 2–5: build the iOS prototype and researcher mode, then the first site pack from GPX; logging and surveys.
3. Week 6: pilot, then fix the protocol, thresholds and codebook.
4. Weeks 7–9: 12 sessions, about 4 a week.
5. Weeks 9–11: video coding, reliability checks, transcription and analysis.
6. Week 12: write results and sync the paper.

**Open decisions**

- [ ] First study site: city, area and base (any site loads from GPX files)
- [x] Study phone: iPhone 16 Pro on iOS 27.2 (decided)
- [x] Glance recording: head camera (decided)
- [x] Audio: not a core characteristic; optional chimes with an off switch; off for the study, no headphones (decided)
- [x] One researcher runs every session (decided); a second person codes 25% of video and 3 transcripts
- [ ] Freeze the Google Maps version on the study phone (auto-update off); its settings are decided: voice guidance off, default vibration
- [ ] Compensation and raw-video retention period

**To sync back to the paper**

- [ ] Control: the paper already compares with turn-by-turn, so the Abstract and RQs keep that wording. In Section 7.1, name Google Maps walking navigation and add the rationale: participants are new to the area, where 70.3% of pedestrians prefer turn-by-turn (Savino et al. 2026).
- [ ] RQ5 and Section 2.1: "later trips" and "repeat walk" become "the walk back" in the same session.
- [ ] Table 10: the per-feature with-and-without comparisons are not tested here. Either recast them as attribution questions answered by logs and interviews, or move them to future work as a lab study.
- [ ] Section 7.1: replace the placeholders with this design (N = 12, two routes of about 750 m with 5–6 decision points, retrace, four sequences) and the measures in Section 8.
- [ ] Section 8.1 limitations: retrace rather than repeat trip, uneven logging between apps, novelty, small sample, a baseline already known to weaken route memory, and Google Maps-style turn vibration in place of the left and right patterns in paper Section 6.3.
- [ ] Audio is no longer a core characteristic. Drop "and audio cues" from the Abstract and "and chimes" from the Introduction's Solution paragraph. In Section 4, C2's "by touch or by sound" becomes "or by touch". Remove the Audio column of Table 7 and "and chimes" from Table 8 (C2), and describe chimes in Section 6.3, if kept, as an optional setting. The design plan's principle 04 ("Same cue, three channels") and its Pulses and chimes table need the same change; Section 5's game examples can keep sound as a game technique.
- [ ] Design plan update: Section 6 should present the overview and compass mode as a pair (P1 and P4 vs. P2 and P3) with the design-analysis scores. Compass mode now shows the walker's junction in 3D from above with a next-turn preview sheet; the turn list becomes Next turns, opened from any bubble or by pulling the compass preview down; turns beyond the next four are solid-colour bubbles. Section 7 gains a research question on the pairing (HV here).

**References used in this plan, to add to the paper's list if kept:** Braun & Clarke 2006; Guest, Bunce & Johnson 2006; Hart & Staveland 1988; Hegarty et al. 2002; ISO 15007; Jones et al. 2008; Korpela et al. 2008; Nisbett & Wilson 1977; Pasini et al. 2014; Schrepp et al. 2017. Lanini-Maggi et al. 2023 and Savino et al. 2026 are already cited.
