# Risk, camera and immersion (owner feedback, 2026-12-18)

The owner played build `1342c41` in Studio and asked for:
- More risk: obstacles, places to fall through, and respawning somewhere else having lost what you carried.
- A camera that isn't so zoomed out and can tilt as well as turn.
- Ideas for what would really grab players' attention and pull them in.

Everything here is built and tested offline. Nothing in this document has been seen in Studio yet. The look, feel and fairness are checked in an owner-approved Studio session, using the steps at the end.

## 1. Camera (done offline)

| Before | Now |
| --- | --- |
| Pitch fixed at 46° (38–54 only via debug keys) | The player tilts from −25° (looking up past the shoulder) to 80° (nearly top-down): right-drag, one-finger drag or right stick |
| Distance fixed at 38 studs | Default 26; zoom 10–60 with the mouse wheel, pinch, I/O or R3 (close / normal / far) |
| Right-drag turned left/right only | Right-drag turns **and** tilts; mouse up looks up, like the Roblox camera |
| Not saved | The chosen view is saved in the profile (`camSaved`, `camTilt`, `camZoom` as fractions of the ranges); Settings has **RESET CAMERA VIEW** |
| — | The camera stays above the ground map, so a low angle slides along the grass. Looking up aims a little higher, so the sky shows |
| — | One hint per session, 25 s after the camera takes over, only for players who never adjusted it |

The values live in `design/fable/data/tuning.json` (`camera`), generated into `Design/Tuning.luau`. Tests are in `tests/SparkMovement.spec.luau` (tilt, zoom, pinch, presets, floor, saved-view round trip, and profile defaults equal to the tuning).

## 2. Risk (built offline 2026-12-18; not yet seen in Studio)

Design rules:
- **Readable.** Every drop has a glowing striped rim, warning posts and rising mist; every moving obstacle runs on a painted track. Nothing is hidden or invisible, and nothing at a rim collides (no invisible walls).
- **Recoverable.** Only Sparks you are *carrying* are ever at stake, and they land where anyone can catch them again. Banked cash, the pen, the album and upgrades are never touched.
- **Solo-safe.** Every hazard sits away from the spawn, the bank rings and the event routes (the design validator enforces the distances). You can always walk around it; risk buys a shortcut or a better Spark.

### What is in each arena

| Arena | Fall | Moving obstacle | Extra |
| --- | --- | --- | --- |
| Pop Meadow | **Sinkhole** on the east side, between the mushroom ring and the creek (gold stripes) | **Hay bale** rolling to and fro on a worn track south-east of the middle, pausing at each end post | — |
| Fizz Canyon | **Rift**, a glowing crack in the south-east pocket (teal stripes) | **Boulder** tumbling along a rut in the west, at the foot of the shelf cliff | **Crumbling crossing** of four stone slabs over the rift |
| Aurora Arcade | **Ice hole** in the south-west of the frost lake (bright ice rim, no Neon: Aurora's Neon budget is full) | **Swinging lantern** on a gantry over the west shore; low only in the middle of its swing | — |

Plus, everywhere: the **Stampede trample** and the **Daredevil Spark**.

### How each one plays

- **Falling in.** Drop below the rim and you are caught at once: every Spark you were carrying spills in a row on the safe rim next to where you fell (never back in the hole), and you pop up on the glowing pad beside the hole, facing it, so you can see your Sparks and run back for them. You get 2.5 s of protection from obstacles and trampling. Message: "You fell! 3 Sparks spilled at the edge - grab them back!" (or "Back on the pad - nothing lost" if your hands were empty). The screen dims briefly (no flash; instant with Reduced Motion).
- **Moving obstacles.** A hit knocks you aside and scatters 2 carried Sparks nearby ("HAY BALE!", "BOULDER!", "LANTERN!"). New players (fewer than 3 banks) are only knocked, never robbed. 2 s of immunity after a hit. Jump the bale, time the lantern, or walk round.
- **Stampede trample.** The route still glows 6 s ahead; the warning now reads "STAMPEDE incoming! Ring the glowing route - dash through the herd or get clear". Stand in the charging column without dashing and you are knocked aside, slowed for 1.2 s and drop up to 3 carried Sparks. Dashing through the column or standing a few studs aside is safe (a well-timed jump also helps). New players are only knocked and slowed.
- **Crumbling crossing (Canyon).** The slabs are a shortcut across the rift. Each slab shakes (and warms in colour) the moment you step on it and drops 0.6 s later, then comes back 4 s after that. Sprint or dash across and you are fine; stop and you fall into the rift (same spill and pad as above). With Reduced Motion the slabs only change colour.
- **Daredevil Spark.** While a round is on, about every 35 s a Rare-or-better Spark appears right on the far edge of the arena's hole (a beam and "DAREDEVIL SPARK on the edge of the sinkhole! Ring it - mind the drop"). It stays on its ledge for 25 s. Ringing it means a loop that hugs the drop. In the Canyon, the crumbling crossing is the quick way to the rift's ledge.

### Also fixed on the way

- A server "slow" (a Spark's zap) never showed on screen: the walk-speed code reset it every frame. Slows now hold for their full time.
- Hits from obstacles and other hazards had no on-screen message; they now show a callout and a toast.

### What is tested, and what is not

Offline only (headless fake engine and pure tests; no physics, rendering or real network):
- `tests/SparkRisk.spec.luau`: the fall line, spill spots (never in a hole, inside the arena), obstacle motion and hit tests, trample, crumble timing, ledges.
- `tests/engine/ScenarioX_Risk.luau` runs the real server: a carrying fall (3 spilled on the rim, carry 0, banked glow unchanged, respawn on the pad, shield), an empty-handed fall, the hay bale (new player only knocked; veteran loses 2), the trample (standing: trampled; dashing across: safe; walking across: trampled; standing aside: safe), the Daredevil Spark, and the Canyon crossing (sprint safe, slabs drop and reform, stopping drops you into the rift).
- `tests/engine/ScenarioM_WorldData.luau`: every hole, rim, pad, track, body and slab is built where the rules expect, and decor stays clear.

Not tested: how any of it looks, sounds and feels; real falling physics (Terrain hole edges, landing on the void floor); obstacle sync on a real network; whether the numbers (knockback, timings, ledge distance) feel fair. Those need the owner's Studio session.

### Studio check (owner, attended)

Pop Meadow:
1. Walk to the sinkhole (east side, between the mushroom ring and the creek). Is the rim obvious from 30+ studs? Any gap where you can fall without crossing stripes?
2. Catch a few Sparks, step in. Do you land on the gold pad facing the hole, with your Sparks in a row on the rim? Can you ring them back easily?
3. Stand on the hay bale's track. Is the knock fair, the message clear, and is it easy to avoid once you've seen it?
4. Wait for the stampede (about 55 s into a round). Stand in its path, then dash across it. Does the warning make the right move obvious?
5. Wait for "DAREDEVIL SPARK". Can you ring it without falling at least sometimes? Too easy, too hard?

Fizz Canyon:
1. Find the rift and the stone crossing. Sprint across: do the slabs shake and fall behind you? Stop halfway: do you drop in and pop up on the teal pad?
2. Stand by the boulder's rut. Is its path readable?

Aurora Arcade:
1. Is the ice hole readable without Neon (bright ice rim)? Fall in once.
2. Walk under the swinging lantern at the ends of its swing (should be safe) and in the middle (should hit).

Turn on Reduced Motion in Settings: the mist stops, the fall fade is skipped, the slabs only change colour; obstacles keep moving (they are gameplay).

## 2b. Creatures with personality (built offline 2026-12-18; visual only; not yet seen in Studio)

This is idea 4 below. It changes no gameplay, server code or catch rules.
- **They notice you.** Sparks within 14 studs glance and turn toward you. Each species has a temperament:
  - curious ones hop when you arrive or dash past;
  - shy ones crouch and lean away when you dash close;
  - bold ones stand tall.
- **Idle emotes.** A stretch, a sneeze puff, a happy spin or a sleepy nod, with a small label beside the Spark. Limits:
  - at most 6 at a time, only within 40 studs of the camera, only on calm Sparks;
  - never during a ring preview or a telegraph;
  - never on Legend, golden or trial Sparks;
  - never over rarity tags.
- **Caught.** A squash, an "eep!" and a hop toward you before the Spark joins your parade. Parade followers bounce, waddle and look around.
- **Pen life.** Pen Sparks wander, nap and play chase, and wave-hop at you when you walk up or bank.
- **Chirps.** Per-species pitch on the existing voice cues. Limits: 2 per second overall, one per Spark every 2 s, silent beyond 45 studs, and they follow the SFX settings. They use placeholder sounds until the audio is uploaded.
- **Reduced Motion** stops all of it.
- **Tests:** `tests/SparkPersonality.spec.luau` checks caps, gating, placement against rarity tags for every species, rarity and size, determinism, and a 90 s crowd run. Measured cost in the command-line runtime is about 30–60 µs a frame for 60 Sparks; that is not a Roblox measurement.

**Studio check:**
- walk up to a pod, then dash past one;
- watch the emotes for a minute (too often? readable on a phone?);
- catch a Spark (eep and hop) and watch your parade;
- visit your pen;
- turn on Reduced Motion.

## 3. Ideas to grab attention and pull players in

Ranked by how much I think each adds, honestly:

1. **Sound.** The game has no music or real sound effects in Studio yet: the original audio exists but is not uploaded (SS-05). Music, creature chirps, the lasso whoosh, the catch pop and the rumble of a stampede are a large share of what makes a game feel alive. This is the biggest single gap, and it is blocked on uploads (owner permission or ID verification).
2. **Make the Stampede a spectacle.** A stampede already runs every round (t=55: 12–18 Sparks charge along a route for 14 s), but it is modest and harmless: they swerve around you. It should be the title moment: a much bigger thundering herd with a ground rumble, a dust wall and the music swelling. Ring into it for a huge haul, but stand in its path and you get trampled and your parade spills. That is the moment people clip and come back for.
3. **Risk with recovery** (**built offline**, §2): pits, a crumbling crossing, moving obstacles, stampede trample and the Daredevil Spark.
4. **Creatures with personality** (**built offline**, §2b). Curious Sparks sidle up, shy ones bolt, caught ones squeak and celebrate in your pen. Players bond with creatures, and that bond is the strongest retention driver in the genre.
5. **Ride your best Spark.** A mount with a speed burst and a hop, so you can show off what you caught.
6. **A living world.** Day and night, weather per zone (Meadow fireflies at dusk, a Canyon dust storm, Aurora lights), and Sparks that only come out at night.
7. **A mystery on the horizon.** Something huge visible from spawn, such as a sleeping Titan Spark on the mountain. The whole server wakes it by catching together (a shared meter), which starts a server-wide Legend event. It gives a "what is that?!" first impression and a long-term goal.
8. **A dramatic arrival.** Drop in from the sky into the meadow, with Sparks scattering, instead of standing still at spawn.
