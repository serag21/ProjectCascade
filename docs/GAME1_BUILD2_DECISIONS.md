# Build 2 — decisions after the owner's Checkpoint 1 playtest

Owner findings (2026-12): the ribbon was invisible; catching was hard to understand and execute (one group in two rounds); performance felt poor on strong hardware; the experience lacks personality, intensity, progression and audiovisual satisfaction. Direction: fix the fundamentals, then innovate broadly, verify with internal gates, and present a substantially evolved build at the next playtest.

Each decision says what changed, why, and how it was verified. "Offline" means the repository checks (`python3 tools/run_checks.py`) and the headless fake engine, never Studio.

## Gate A — fundamentals

**B2-01 Ribbon rendered as Beams from the loop samples.** The Checkpoint 1 ribbon was a Trail lying flat 0.25 studs above the *analytic* ground. Smooth-terrain voxels, terrain grass decoration and 1,300 decor tufts sit at or above that height, so it was buried. The Trail's own length rule also never matched the ribbon that actually closes loops. Now:
- **Geometry:** a pool of 71 Beam segments is drawn between attachments placed on the same samples `Loop` uses, so what you see is exactly what can close.
- **Height:** each sample is raycast against Terrain and the arena and lifted 0.6 studs.
- **Look:** a bright camera-facing core plus a 2.6× soft glow, a tail that fades with age, and colour by chain tier (gold, then cyan, then pink, then a rainbow "fever" at ×4).
- **Other players:** their ribbons are camera-facing Trails lifted above the grass.
- *Offline:* compiles and runs in the headless client session. *Studio:* visibility must be confirmed.

**B2-02 Live catch preview.** Inside twice the snap radius, a pulsing marker ring sits at the snap point with a dashed line to it. The Sparks inside the would-be ring glow (pooled Highlights), and the hint line reads "CLOSE IT! N Sparks inside". `Loop.previewClose` mirrors the snap rule exactly, without rejections. This teaches "everything inside the ring is caught" before the ring closes.

**B2-03 Huddle: circling now visibly works.** In Checkpoint 1, Pips and Cublooms fled out of a forming ring faster than a player could close it. Now, when a player's *server-side* path has wrapped at least 55 % of the way round a Pip or Cubloom, it stops fleeing and huddles toward the ring's middle, shivering (HerdNet state 13), until 0.7 s after the wrap stops. `Loop.enclosedFraction` (a stage-2 stub until now) measures the wrap. Bunvolts (hop timing) and Flutterwinks (perch timing) keep their own counterplay. It is decided from server data only, so it can't be spoofed. *Offline:* `SparkHerd.spec` covers a 270° wrap that huddles and never moves outward, a 90° arc that does not, Bunvolts that never huddle, and the grace release.

**B2-04 Tuning within the design ranges** (the route's §7 "Tune" path: edit `tuning.json`, regenerate vectors and modules, re-validate):
- ribbon lifetime 4.2 → 4.6 s
- snap radius 4.5 → 5.5
- snap minimum path 16 → 14
- capture inflate 0.75 → 1.25
- server path tolerance 4.0 → 5.0
- ribbon width 1.2 → 1.4
- Pip awareness 12 → 10 and flee speed 7 → 6
- Bunvolt flee speed 13 → 11

The round model's ordering still holds (validate.py: singles farming < competent herding; expert herding ≥ 2.5 × singles). All loop vectors were regenerated and pass.

**B2-05 Guided first catch.** In round 1, 16 glowing dots march round the private starter pod on a 7-stud circle under a "WALK AROUND US!" sign. Walking the dots wraps the pod, so it huddles and the ring closes. The guide disappears after the first catch, and the existing three hints follow.

**B2-06 Performance pass.** The cause of the poor frame rate was never measured, so this build both removes work and instruments it:
- **Removed work:** unreachable Canyon, Aurora and Trial Grounds are no longer built (stubs keep indices valid; about 3,000 parts gone).
- **Shadows:** only landmarks cast them; the hedge and small props no longer do.
- **HUD:** properties are written only when a value changes, so an idle HUD invalidates no layout.
- **Instrumentation:** a `Perf` module wraps every per-frame system (Ribbon, Creatures, HudParade, LoopFx, Decor, Movement, Camera) in MicroProfiler labels plus timing. The Studio-only F8 overlay lists client ms per second per system, plus server heartbeat average and peak.
- *Studio:* the owner's next F8 and MicroProfiler reading names the real cost.

## Gate B — personality and intensity

**B2-07 Chain tiers you can see and hear.** The ribbon takes the chain tier's colour: gold at ×1, cyan at ×2, pink at ×3, and a cycling rainbow at ×4. Each tier-up plays `chain_up` at a rising pitch and shows a callout ("CHAIN x3!", "FEVER! x4") in the phase slot, with a punch on the chain chip. At ×4 (FEVER) the music's finale layer fades in early. Scoring is unchanged: this only presents the existing multiplier.

**B2-08 Creature voices.** Four original procedural calls (`voice_pip` "pi-ip!", `voice_bunvolt` springy boing, `voice_cubloom` low mrrp, `voice_flutter` twinkle trill) are generated by `tools/generate_audio.py`, and its checks pass. A Spark calls when it notices you, peeps when it starts to huddle, and squeals as it pops into your parade. Volume falls off with distance, at most 5 per second. Until uploaded, each plays a pitched built-in fallback.

**B2-09 Idle personality.** Grazing Sparks do a seeded hop-spin every 4.5–6.5 s (off in reduced motion). Huddling Sparks crouch and shiver (B2-03).

**B2-10 Golden Runaway finale (promoted from stage 2).** The last 25 s needed a headline moment:
- **82 s:** a golden light pillar and ring mark the habitat farthest from every player.
- **85 s:** a golden variant appears (Pip, Cubloom or Bunvolt by cycle). It flees 35 % faster, is outlined through walls, and sparkles.
- **Two wraps:** it needs two wraps (rings around it within 8 s), shared across players. The finisher banks it at 3× value with the Gilded album mark, and every other contributor gets an ASSIST ("contribution = reward", per `events.json`).
- **Scope:** `slice.json` moves `golden_runaway` from stubbed to in.
- *Offline:* a production-function test covers wrap 1 (no catch), wrap 2 by another player (caught at 3×), the shared credit, and the 8 s lapse. ScenarioO asserts the 82 s telegraph and that a golden Spark appears.

## Gate C — progression and replayability

**B2-11 Upgrades are back, re-keyed to the loop.** Checkpoint 1 hid the Upgrades tab so everyone tested the same feel. Build 2 turns it on (`slice.json` gains a `progression` list), but every upgrade now improves the loop itself, not the retired proximity catch. The values add to `Design.Tuning`:

| Upgrade | Per level | Level 0 → 3 |
| --- | --- | --- |
| Dash Boots | dash recharge −0.3 s | 2.4 → 1.5 s |
| Herd Halo | snap radius +0.5 studs | 5.5 → 7.0 |
| Parade Pack | parade carry +3 | 12 → 21 |

- **Server enforcement:** the server's dash bucket uses the per-player recharge, and the new values reach the client in the `stats` payload, which retunes the dash and the ribbon's snap. In Studio, F9 overrides still win.
- **Herd Halo +0.5, not the contract's +1.0:** B2-04 already raised the base snap from 4.5 to 5.5, and +1.0 per level would reach 8.5, far outside the 3.5–6 design range. +0.5 keeps the top level (7.0) inside the server's perimeter slack (snap + 6). `SparkRoundRecap.spec` asserts that.
- **Menu:** each row shows its current and next effect, for example "Dash recharge 2.4 s → 2.1 s".
- **Still off:** perks, Heat and the weekly remix.
- **Pacing (offline bot):** one bot round banks 8–35 Sparks for 36–156 glow, so the first upgrade (40) lands in round 1–2.
- *Offline:* ScenarioO plays two rounds, buys Dash Boots, and checks the `dashRecharge` that is sent.

**B2-12 Results recap and one next goal.** The results sheet was a score and a countdown. It now has three columns:
- **Left:** score, medal, and either NEW PERSONAL BEST or your previous best.
- **Middle:** the Best Loop card (B2-14), +XP with the rank and a rank bar ("UP!" on rank-up), NEW SPARK!, album x/4, and glow earned.
- **Right:** one NEXT goal, plus the round countdown.

`RoundRecap.nextGoal` picks the single most actionable goal: an affordable upgrade first, then an undiscovered slice species, then the next medal with the exact gap, then beat your best. The recap is built on the server from its own profile and round summary.
- *Offline:* `SparkRoundRecap.spec` (35 assertions), ScenarioO (recap XP 142, rank 2, album 2/4, goal "FIND A BUNVOLT").

**B2-13 Goals speak the loop.** Milestone text now names loop techniques: "Close 6 TIGHT loops", "Snap 3 loops shut with a dash (SNAP)", "Keep a 6-link chain". The counters are unchanged, per the `slice.json` profile note. Milestones a slice player can't reach (Bronze in each arena; 8 or 12 species) are hidden while arena travel is off.

**B2-14 Best Loop card.** The results sheet draws the round's largest server-confirmed ring: the client's own closed polygon, fitted top-down into the card (`Hud.fitPoints`, tested), with the caught Sparks as dots in their species colours (gold for a golden one) and the ring's technique tags. This was the `slice.json` stub "no Best Loop card drawing". It makes a great ring something you look at and want to beat.
