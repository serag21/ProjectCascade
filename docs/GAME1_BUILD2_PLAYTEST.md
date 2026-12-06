# Build 2: owner playtest guide

Branch `claude/meadow-stage1-checkpoint1` (Build 2 continues the Checkpoint 1 branch, so your install flow is unchanged). Every change and its reason: [GAME1_BUILD2_DECISIONS.md](GAME1_BUILD2_DECISIONS.md) (B2-01 to B2-14). The build ID and tip SHA are in the handoff message and `build/build-id.txt`.

**Status: offline only.** Every item below passed the repository checks (`python3 tools/run_checks.py`, fail-closed) and the headless fake engine, which runs the real server and client scripts in virtual time. **None of it has run in Studio.** Visibility, feel, frame rate, audio playback and readability are unverified until you play. Nothing was published.

## What changed since your Checkpoint 1 playtest

| You reported | Build 2 response |
| --- | --- |
| Ribbon completely invisible | The ribbon is now a glowing Beam ribbon raycast above the terrain and grass, 1.4 studs wide, coloured by chain tier (B2-01, B2-07). |
| Catching hard to understand and do (one group in two rounds) | **Guided first catch:** glowing dots plus a "WALK AROUND US!" sign around your starter pod (B2-05). **Live preview:** a snap marker, a dashed line, and the Sparks that would be caught glow, with the hint "CLOSE IT! N Sparks inside" (B2-02). **Huddle:** Sparks you mostly surround stop fleeing and shiver together (B2-03). **Easier tuning:** a longer ribbon, wider snap and slower Pips (B2-04). |
| Poor performance | About 3,000 unreachable parts removed, fewer shadow casters, a HUD that only writes changes, and per-system timing in F8 plus MicroProfiler labels, so the real cost can be named (B2-06). |
| Lacks personality, intensity, reasons to stay excited | Chain tiers you see and hear, with a rainbow **FEVER** at ×4 that brings in the finale music (B2-07). Creature voices (B2-08). Idle hop-spins (B2-09). A **Golden Runaway** finale: a pillar at 82 s and a fast golden Spark at 85 s that needs two wraps, shared between players, banking 3× (B2-10). |
| Progression not compelling | Upgrades are back and improve the loop: Dash Boots, Herd Halo and Parade Pack (B2-11). The results sheet shows XP and rank, personal best, new species, glow, a **Best Loop card** drawing your biggest ring, and one **NEXT** goal (B2-12, B2-14). Goals use loop words (B2-13). |

## Install (unchanged from Checkpoint 1)

1. Save a copy of the dev place. Leave `backups/cascade-studio-20261025/pre-refresh-place-20261026-evening.rbxl` alone.
2. Check out the branch tip, then build the installer:
   ```bash
   python tools/build_studio_install.py
   ```
   Or use the prebuilt `build/install-spark.luau` from the handoff.
3. Open Project Cascade [DEV] in **Edit** mode and paste `build/install-spark.luau` into the Command Bar. It verifies every script by SHA256 and rolls back on any failure.
4. Start a local server plus one client (Test → Clients and Servers). In the client press **F8**. The first line must equal `build/build-id.txt`.

No uploads are needed. Uploading audio is optional and makes the creature voices and new cues real (see [GAME1_BUILD2_ASSET_KIT.md](GAME1_BUILD2_ASSET_KIT.md)).

## The playtest (about 30 minutes, solo first)

The main question is whether **catching is now understandable, satisfying and worth repeating.**

1. **Round 1, cold (do not read ahead).** Follow the glowing dots. Note:
   - the seconds from spawn to your first catch (target ≤ 20 s);
   - whether you could **see the ribbon** at all times;
   - whether the glow on the Sparks inside your would-be ring made the rule ("everything inside is caught") obvious.
2. **Rounds 2–3, herding.**
   - Ring whole pods. Watch for the **huddle**: half-circled Pips and Cublooms stop and shiver.
   - Keep catching to climb chain tiers: does the ribbon change colour, and does ×4 FEVER feel like an event?
   - Be at the pink bud at 0:25–0:30 (Bloom Burst) and on the gold route at 0:49–0:55 (Stampede).
3. **The finale.** At 1:22 find the golden pillar and wrap the golden Spark twice. Was it findable, exciting, and fair?
4. **Results, after each round.** Read the sheet:
   - Is the Best Loop card recognisably your ring?
   - Does the NEXT goal make you want another round?
   - In round 1 or 2, when it says UPGRADE READY, open the menu (Upgrades) and buy one. Can you feel Dash Boots or Herd Halo in the next round?
5. **Performance.** In round 3, press **F8** and photograph it. Note:
   - frame p50/p95, and the per-system ms lines (Ribbon, Creatures, HudParade, LoopFx, Decor, Movement, Camera);
   - server heartbeat avg and peak.

   If it still feels slow, also capture a MicroProfiler frame (Ctrl+F6); the Spark systems are labelled.
6. **Optional, 2 clients.** Test → 2 clients. Wrap one golden Spark together (one wrap each): the finisher should get GOLDEN and the helper an ASSIST.

## Additional things for you to evaluate this time

- **Personality.** Do the voices (placeholder pitches until uploaded), shivers and hop-spins make the Sparks feel alive or noisy? Rate 1–5.
- **Intensity curve.** Is there a moment in every 20 s that you're waiting for (bud, Stampede, FEVER, golden)? Where does the round sag?
- **Upgrade pacing.** Is the first upgrade at round 1–2 too fast or too slow? (Offline bot: 36–156 glow per round; costs 40/160/450.)
- **Herd Halo.** Its snap gain is +0.5 per level, deliberately smaller than the earlier plan's +1.0 (B2-11). Is it noticeable?
- **Huddle.** Does the huddle make catching too easy? The threshold is 55 % wrap; F9 → snap radius can make things harder to compare.
- **Camera.** Is the raised chase camera still right with a visible ribbon? Note your F9 camera distance and pitch.

## Please report

- The seconds to your first catch.
- Catches per round, rounds 1–3 (the results sheet).
- The F8 photo.
- A 1–5 score with a sentence for each: ribbon visibility, catch clarity, catch satisfaction, intensity, personality, progression pull, performance, "one more round?".
- Anything broken, confusing or ugly, with the round time.

## Known limitations (honest list)

- Not run in Studio. Rendering of the Beam ribbon, Highlights and the card drawing are unverified.
- Audio: every cue plays a built-in placeholder or stays silent until you upload the WAVs (the asset kit). Music is silent until uploaded.
- Textures: none are used; the ribbon, preview and effects are solid colours with glow. Texture art is a later polish item.
- Still hidden or off: other arenas, perks, Heat, the Daily Stampede, Static Puff, legends and the weekly remix. Stage 2 (PINCH walls, more arenas) has not started.
- Pacing and difficulty come from scripted bots, not people.
