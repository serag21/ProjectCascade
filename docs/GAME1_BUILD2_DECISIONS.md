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
