# Game #1 — durable production log

## Owner's first hands-on test, and the work it started (2026-12-18)

- **Studio for the owner (21:52):**
  - Before launch: RAM had 25 GB free and the GPU was nearly idle, but the CPU sat at 97–100%. The load was Windows Defender (~16%), Windows services (~14%), other sessions' Python jobs, the Govee lighting app (spiking to ~12%) and Blender.
  - Windows sees only 8 of the Ryzen 9 9950X3D's 32 threads. That is consistent with Gigabyte's X3D Turbo Mode BIOS setting (owner informed; not confirmed).
  - Studio opened at normal priority. The DEV place was listed in Edit mode after 54 s, with all 70 scripts matching build `10a5236e0c35-1342c41ed603`.
  - The game-level `SparkSourceMode` attribute reads nil after a reload; the per-script readback is unaffected.
  - The owner played, then closed Studio. At 22:22 no Roblox process remained.
- **Owner feedback:**
  - The camera is too zoomed out and can't tilt (SS-56).
  - Wants risk: obstacles, falls that cost what you carry, respawning elsewhere (SS-57).
  - "Something missing" for immersion (SS-58).
  - Agreed: no public launch yet. The gaps and their order are in [GAME1_RELEASE_RUNWAY.md](GAME1_RELEASE_RUNWAY.md).
- **Done offline:** camera rework `0837176` (turn and tilt −25..80°, zoom 10–60, saved view). Tests: movement 107 assertions and 24/24 headless scenarios; validate, lint and API checks pass.
- **In progress offline:**
  - the risk system (pits, checkpoints, a spilled parade, moving obstacles, stampede trample, crumbling crossing, daredevil ledge);
  - creature personality (visual only), on its own branch until reviewed.
- **Not done:** nothing new has been seen in Studio. The next approved session is planned in the runway (about 25 minutes).

## Build installed for the owner's test (2026-12-15, 20:36–20:41)

The owner approved the reinstall. Studio ran about 5 minutes at BelowNormal priority. The GTA6 clipping session was told before and after.
- **Install:** build `10a5236e0c35-1342c41ed603` (`1342c41`), with both fixes below.
  - This was the first live use of the hardened `tools/studio_stage_install.py`: all 10 chunks were confirmed on the first try, and the installer replied after 7 s.
  - An independent read-back matched 70/70 scripts (SHA256 attribute, byte size, enabled) and `BuildInfo`.
- **Boot check:** one short play session under `tools/studio_play_watchdog.py` (6-minute limit). It ended on my stop file, verified in Edit mode.
  - Clean boot with the same GroundMap lines as before.
  - No console errors or warnings.
- **Fixes confirmed live:**
  - Meadow's Legend, the Grandbloom, was forced with F3 and needed 3 wraps solo. It wandered off at 42.7 s with "The next Legend comes in 3 rounds". That is correct: the server was in round 0, and the next scheduled Legend is round 3 (SS-51).
  - Every name tag on the field (1 Legend tag, 3 rarity tags) carried `SizeOffset (0, 0.5)` (SS-52).
- **State handed back:**
  - The DEV place was saved as private place version 43 (a save, not a publish).
  - Studio closed in 1 s. No Roblox or helper processes of mine are left. Two StudioMCP servers from a Codex session on 12/12 were left alone.
- **Ready for the owner's pre-release test:** open Project Cascade [DEV] in Studio and follow `docs/GAME1_PRERELEASE_TEST.md` (A–G with C2).

## Attended Studio check: install and solo play test of Canyon and Aurora (2026-12-15, 19:30–20:05)

The owner approved about an hour of Studio. It ran alongside the GTA6 clipping and Mind Mechanic sessions, coordinated with both.
- Studio ran at BelowNormal priority: about 3 GB RAM, 2–3% CPU and under 1 GB VRAM.
- Both play sessions ran under `tools/studio_play_watchdog.py`, which stops play normally and never force-kills.
- Both ended verified in Edit mode. Studio was then closed. Nothing was published.

- **Launch and install:**
  - The Studio updater replaced the minimized launch with a normal window. It never took focus.
  - Studio draws nothing while its window is minimized or off-screen, so it was moved off-screen briefly (no rendering) and then placed back at its own size behind all other windows, never focused. Screenshots then worked at about 54 fps.
  - New `tools/studio_stage_install.py` sent build `8588bc724a57-c6e772360ef0` (`c6e7723`, 70 entries) through Studio MCP in 10 chunks.
  - All 70 scripts read back with matching SHA256 and byte counts and were enabled; `SparkSourceMode=GitExplicitInstall`.
  - Saved as private place version 42 (`save_place`, not a publish).
- **Boot:** no game errors or warnings in either session ("3 arenas + Trial Grounds, 54 moving Sparks"). The only other console lines were Studio's Assistant plugin notices.
- **Events, solo, all on schedule (times in round seconds):**
  - **Fizz Geysers:** announced at 26.1, telegraph at 27.1 (3 s, radius 9), eruption at 30.0. Three vents went in turn, 4 s apart. The radius-9 warning disc is easy to see on screen.
  - **Aurora Starfall:** six telegraphs from 28.1 to 40.6, each about 1.9 s ahead, radius 8.
  - **Legends forced with F3:** Thunderhoof in Canyon and Borealynx in Aurora, each needing 2 wraps solo with 40 s on the clock.
    - The Borealynx left at 54.1.
    - In session 2 a scheduled Borealynx arrived at t=68 with the banner "BOREALYNX • WRAPS 0/2 • 37s".
    - The lake marker under the Borealynx was lit in 78 of about 80 samples, one marker at a time, and went dark afterwards.
  - **Others:**
    - The First Spark (F2) started and "got away (0/3 rings)" after about 23 s.
    - The Golden Spark finale, Stampede, Bloom Burst and a Spark Storm also ran.
- **Walking the new areas:** I walked with Studio's virtual keyboard.
  - In Canyon: up the east ramp onto the y12 shelf (y 15.3) and back.
  - In Aurora: up the east stairs onto the y8 terrace (y 11.1) to the observatory.
  - Screenshots show the butte, the striped shelf cliff, the Arch fading as an occluder, cacti and vents. In Aurora they show the terrace, stairs, lake, observatory, spires and lanterns.
  - Everything was bright and readable, with no holes or stuck spots on those walks.
- **GroundMap check:** max deviation was 1.97 studs in Meadow, 11.5 in Canyon and 8.0 in Aurora.
  - Probing showed both large values are samples lying exactly on a collider edge, not holes: the butte rim at radius 12, and the terrace cliff at z=-40.
  - Elsewhere terrain is within about 1 stud (SS-53).
- **Found live, fixed offline afterwards:**
  - **Legend leave message (SS-51):** after an off-schedule Legend it always said "The next Legend comes in 4 rounds", but a regular one can be a round away; one came the very next round. `ZoneEvents.legendAfter` now gives the real count, and spec cases cover 24 cycles.
  - **Rarity and Legend tags (SS-52):** they are fixed-size billboards centred above the creature, so at a distance they slid down over its body. They now anchor by their bottom edge (`SizeOffset (0, 0.5)`, per the Roblox BillboardGui reference). Not yet seen live.
- **Not covered here (left for the owner's pre-release test, A–G with C2):**
  - Species telegraphs: no creature reached those states without a player herding it.
  - Camera feel when turning to face a cliff.
  - Whether a person can catch a Legend alone in one visit (SS-41).
  - Live 2–4 player sessions: Studio MCP starts solo play only.
  - Audio.
- **Studio MCP limits found:** see SS-54.
- **Staging installer hardened afterwards (offline):** `tools/studio_stage_install.py` handles lost MCP replies now.
  - Each chunk writes its entries by index, so sending a chunk twice is harmless.
  - The staged count is read back after every chunk, and a chunk that didn't land is sent once more.
  - The installer runs only when exactly slots 1..N are filled.
  - Entries are split only after a `sha256` field, and each must be one whole entry, so a changed installer format is refused up front.
  - `tests/test_studio_stage_install.py` (8 cases) runs the generated Luau in the Luau VM. It covers a clean install, a re-sent chunk, a missing chunk and format changes, and splits the real 70-entry installer.
  - The changed tool has not been run against Studio yet.
- **Checks:** `python tools/run_checks.py` on the final tree passed 126/127. It ran 20:15–20:18 local (04:15–04:18 UTC on 2026-12-16); the report is `docs/qa/latest-checks.json`.
  - That covers the new staging test, every Luau suite and all headless scenarios.
  - The one failure is the Windows supervisor fixture suite. It is load-sensitive, and the PC was busy with other sessions' video encodes (SS-55).
  - A run before the tool change gave 125/126 with the same single failure.
- **To see the two fixes in Studio:** done at 20:37 as build `10a5236e0c35-1342c41ed603` (same game content); see the section above. The note that follows was written before that install: the installer for build `10a5236e0c35-7cd0d936d808` (70 entries) was in `build/`, but not installed. Run `python tools/studio_stage_install.py --studio-id <id>` in Edit mode, or rebuild first with `python tools/build_studio_install.py`. Allow about 5 minutes of Studio. The saved place version 42 still holds `c6e7723`.

## Offline batch: zone events, Canyon/Aurora species and world art (2026-12-14 → 15)

Owner request: as much autonomous work as possible toward a publishable game (multiple areas, teaming up and competing, events), without opening Studio or using the PC's GPU, then pause for approval. Everything below is **offline only**: specs, the fake-engine headless scenarios and static checks. None of it has been seen in Studio.

- **Zone events** (`2e49adc`, solo rule `644a4a6`):
  - **First Spark contest:** hourly per zone (UTC :00 Meadow, :20 Canyon, :40 Aurora). Ring it three times for the Crown, once per zone per UTC day. Rewards: a cash gift, a 1-hour Sparkbearer aura, assists, Embers, and the Firstlight/Emberlight trails.
  - **Co-op Legends:** every 4th round, plus an early first meeting for new players. Alone, a Legend needs one wrap fewer.
  - **Fizz Canyon geysers and Aurora starfall.**
  - **Profile v5:** event stamps, tokens and titles.
- **Eight Canyon/Aurora species behaviours** (`e1f0099`): Sunshell, Prism Prickle, Zip Tail, Dune Fin, Crownlet, Ribbubble, Starwhirl and Antlume, wired into Main. That includes ribbon cuts, glowing rest stones and mounds, the Crownlet court freeze or bolt, and the two-wrap Antlume.
- **Fixes:**
  - Bloom Burst feeders froze after feeding (SS-42).
  - A solo player could lose the Antlume's first wrap (SS-44, `8d90a59`).
  - Standing still left a gap in the path that rejected the next ring (SS-36).
  - Spawn and catch announcements shared one limiter (SS-37).
- **Canyon and Aurora world art** (`4536f9f`):
  - Canyon: cliffs, the y12 shelf and butte, ramps, the Arch, Soda Falls and geyser vents.
  - Aurora: the y8 terrace and stairs, the frozen lake, the lantern, the observatory, spires, lake markers, and snowbank berms with marquee posts.
  - Client decor for both, and GroundMap layers.
  - Part counts are Canyon 1437 and Aurora 1417 against a budget of 2600. The Meadow is byte-identical.
- **Readability** (`869a5d6`, `f81bf9b`, `c6e7723`):
  - The camera pulls in front of terrain and cliff faces.
  - The lake marker the Borealynx rests on glows.
  - New telegraphs: the Antlume charge line, the Starwhirl blink line, the Ribbubble float shadow, and the Crownlet leader's shining crown.
  - A far-away burrowed Dune Fin is drawn sunk.
- **Pacing:** `tools/economy_sim.py` reruns unchanged. Canyon takes a median 10 min and Aurora 38 min at 18 catches per round, or 18 and 54 min at 8 catches. It ignores Legend and First Spark income (SS-50).
- **Docs:** test guide sections C and C2 (world look, telegraphs, events), release checklist, store description events and calendar, H-13, issues SS-44..50.
- **Studio installer:** `python tools/build_studio_install.py` builds `8588bc724a57-c6e772360ef0` (70 entries, including LegendArt, ZoneFx, Legends, Habitat and Decor). Not installed.
- **Checks:** `python tools/run_checks.py` in a clean detached checkout at `c6e7723` passed 126/126 (2026-12-15 08:09–08:11 UTC; report `docs/qa/latest-checks.json`). That includes all 24 headless scenarios and the Windows supervisor suite. The earlier full run at `e1f0099` was 125/126: ScenarioW's solo second Antlume wrap failed, which was the real bug SS-44, now fixed. Helper-level runs: ScenarioW passed 3/3 with the terrace and 3/3 without after the Antlume fix (33 checks; 34 with the leader check), ScenarioV 66, ScenarioM 297, SparkCreatureView 5835 assertions, SparkMovement 66.
- **Next (needs the owner's approval to open Studio):**
  - Install the build in Edit mode.
  - Look at Canyon and Aurora, the cliffs and the camera.
  - Run a short attended play test with the watchdog.
  - Then the owner's pre-release test (A–G, with C2).

## Local PC session: Studio link, store setup path, Claude Design creatures (2026-12-14)

Branch `claude/meadow-stage1-checkpoint1`, taken over from the cloud session ([handoff](HANDOFF_LOCAL_SESSION.md)).

- **Windows checks:** first run 111/115. Fixed: CRLF checkouts (`.gitattributes` now forces LF) and cp1252 text encoding in the design tools and `roblox_cloud.py`. `tests/test_studio_supervisor.py` still fails on Windows: 0.2 s subprocess deadlines, `os.rename` onto existing files, deleting open files. That supervisor guards unattended Studio testing, which stays disabled; it passes on Linux.
- **Studio MCP:** not registered with this Claude Code install. `tools/studio_mcp.py` drives `%LOCALAPPDATA%\Roblox\mcp.bat` over stdio. Studio was launched minimized on place 127090454461830 (Edit mode only, no play). It already had batch D's content (`441722445641`), so nothing was installed or saved. The place was then closed and Studio exited normally.
- **Store setup without an API key:** `roblox_cloud.py --via-studio STUDIO_ID` sends the same requests through Studio's `open_cloud_invoke`. Reads work. Writes need the owner to grant `game-pass:write`, `developer-product:write`, `universe.place:write` and `legacy-universe:manage` and to approve the upload folder `C:\Users\serag\ProjectCascadeUploads`, all in Studio Assistant > Settings > MCP Permissions. Nothing has been created yet; nothing is on sale.
- **Claude Design creatures (H-33):** the merged showroom art is now the in-game creature look, in primitive mode with the design's rarity ornaments, plus RarityFx effects at design dimensions. Source: `design/sparkart/`. Visual reference: `docs/design/qa/renders/`. Offline: `SparkArt.spec` (1,260 variants) and ScenarioG design assertions. **Not yet rendered in Studio.**
- **Checks (Windows, Luau CLI from `.tools/luau`):** `python tools/run_checks.py` gave 118/119. The only failure is the Windows-only supervisor suite above. The headless engine suite failed intermittently; its summary now names failed scenarios. It was ScenarioL_Soak4x20 (see the fix below).
- **First live Studio run (owner-approved, attended; [report](qa/studio-20261214/REPORT.md)):**
  - The four MCP write permissions are granted. The upload folder still needs the owner's click.
  - Build `20adf0dddbd4` was installed in Edit mode (chunked through `_G`, SHA256-verified) and saved as place version 40.
  - All 84 creature variants rendered in Edit mode.
  - A 5-minute play test ran under the new `tools/studio_play_watchdog.py`. It booted clean, and the watchdog's stop path was verified live.
  - Studio was used about 50 minutes and closed normally.
- **Fixed offline from that run:**
  - Sparks stood 1.5-2 studs under the visible terrain. Fix: `GroundMap.TERRAIN_LIFT`, and `verifyGround` now prints the signed mean offset.
  - The meadow was recoloured by aurora's palette, because terrain material colours are global. Fix: per-arena terrain materials.
  - The records board showed a blank back at the spawn. It now reads from both sides.
  - The soak scenario's intermittent failure was the per-tick state message sitting at its 2 KB budget (2,040-2,051 B). Mastery counters now travel only when they change.
  - Verified live the same evening (place version 41). The verifyGround mean offset is +0.22 in meadow, +0.01 in canyon and +0.02 in aurora. Sparks stand on the ground, the meadow is green and the board is readable. No console errors.
  - `python tools/run_checks.py`: 120/120, including new watchdog tests. The Windows supervisor suite passed this run but has failed on Windows before.
- Next:
  - The owner adds the upload folder `C:\Users\serag\ProjectCascadeUploads` (Assistant Settings > MCP Permissions > bottom > Add directory).
  - Then the agent runs monetization, audio and store setup, with nothing on sale.
  - After that: the rest of the pre-release test, then the store art re-render (`tools/store_art/render.js` still mirrors the legacy parts).

## Hype release, H1–H3: pen, income, traits, store, zones, storms (2026-12-07)

Branch `claude/meadow-stage1-checkpoint1`. The owner removed intermediate playtest gates; work runs through H1–H5 to a release candidate ([plan](GAME1_HYPE_PLAN.md), [decisions](GAME1_HYPE_DECISIONS.md)).

- Pen Plaza with 6 plots, auto-keep-best pens, per-second and offline income, rarity/size/mutation traits, cash HUD with PEN, GIFT, CODES, REBIRTH and a SHOP placeholder.
- `python3 tools/run_checks.py`: 101/101 passed (offline; not Studio).
- H2 monetization: 4 passes, 4 developer products, idempotent receipts saved before acknowledging, client SHOP with live prices and exact rewards. Ships disabled until the owner sets IDs ([owner tasks](GAME1_OWNER_TASKS.md)). Checks: 106/106.
- H3 retention: Canyon and Aurora live as cash zones (queued travel, behaviour fallbacks), Spark Storm every 15 min and weekly Mega Storm, leaderstats, odds panel, ZONES panel. Checks: 108/108.
- H4: money HUD hidden until the first bank, responsive phone layout (tested on all reference viewports), rarity reveal card. Checks: 110/110.
- H5 (done offline): store kit (`docs/GAME1_STORE_KIT.md`), pre-release test script (`docs/GAME1_PRERELEASE_TEST.md`), consolidated owner tasks, release checklist hype section, Studio-only TestKit (F6 cash, F7 storm cycle; refused on live servers, scenario S). 110/110 offline checks.
- R1 release prep (2026-12-07, offline + read-only live API): checked `ProcessReceipt` against the official Roblox docs and fixed the join path (the server now waits for the buyer's save instead of returning NotProcessedYet, which Roblox would not retry until rejoin); removed the undocumented receipt `Status` branch. Found and fixed invisible Canyon/Aurora Sparks: CreatureKit had models for only 4 of 12 species; all 12 now have data-built models (design validator + spec). Added `tools/roblox_cloud.py` (Open Cloud: passes/products created NOT for sale, audio uploads in priority order under the 10/month unverified limit, store media, gated go-live) with offline tests; the live key reads the universe (PRIVATE) but lacks write scopes. Store art rendered from the game's part data into `release/art` (`tools/store_art/`). Store description claims re-checked against code (Mega Storm time now stated in UTC; friend bonus cap stated). 111/111 checks.
- C creature desirability (2026-12-07, offline): rarity effects by tier (aura, light-bead halo, wings, orbiting motes, hover, sky beacon, Secret void look), Legendary+ show-off poses, rare arrival and capture announcements, 12 Buddy powers with Sparkdex-earned slots, 84-cell Sparkdex with permanent milestone rewards, NEW! reveal with Buddy power, parade followers show real traits. Studio-only F4 spawns a Legendary/Mythic/Secret. See [creature desirability](GAME1_CREATURE_DESIRE.md). 115/115 checks. Store art then regenerated from the final look (pen, storm, new legends thumbnail) and the description updated.
- D (2026-12-08, offline), from owner feedback: harder Sparks (awareness by rarity, nervous edging, Rare+ darting and ring breakout, static zaps), clean dash bumps with clash and opt-out, Lucky Lasso catch-up luck, income clarity (counter caption opens PEN, per-Spark $/s, first-time pointer), BuilderSans HUD text and a fixed smeared stroke, 56 trails in 12 designs plus a hidden guaranteed Neon Trail Pack, a Claude Design prompt (`docs/CLAUDE_DESIGN_PROMPT.md`) and research notes (`docs/research/market_research_2026-12-08.md`). New ScenarioU. See H-27 to H-32. `python3 tools/run_checks.py`: 115/115 (offline; nothing run in Studio).
- 2026-12-14: work moves to a **local PC session** (needs Studio and the browser). Entry point: [HANDOFF_LOCAL_SESSION.md](HANDOFF_LOCAL_SESSION.md). Claude Design finished the look bible; its implementation prompt comes next.
- Next: owner adds Open Cloud key scopes; agent creates items/uploads; owner's comprehensive pre-release test in Studio (nothing has run in Studio yet), then fixes from that test, then owner approval before any public release.

## Build 2: response to the owner's Checkpoint 1 playtest (2026-12-06)

Same branch, `claude/meadow-stage1-checkpoint1`. The owner reported an invisible ribbon, hard and unclear catching, poor performance, and too little personality, intensity and progression. Build 2 was organised as four internal verification gates, each committed with the full offline suite green:

| Gate | Commit | Content |
| --- | --- | --- |
| A, fundamentals | `a99bdb5` | visible Beam ribbon, catch preview, huddle, guided first catch, tuning, performance pass and instrumentation |
| B, personality and intensity | `5ab4597` | chain-tier ribbon colours and FEVER, creature voices, idle emotes, Golden Runaway finale |
| C, progression | `847ef36` | loop-keyed upgrades, results recap with one next goal, Best Loop card, loop-worded goals |
| D, handoff | — | asset kit, playtest guide, checks, installer |

- Decisions with reasons and verification: [GAME1_BUILD2_DECISIONS.md](GAME1_BUILD2_DECISIONS.md).
- Owner guide: [GAME1_BUILD2_PLAYTEST.md](GAME1_BUILD2_PLAYTEST.md).
- Uploads: [GAME1_BUILD2_ASSET_KIT.md](GAME1_BUILD2_ASSET_KIT.md).
- Evidence: `docs/qa/latest-checks.json`.

**Offline only; nothing has been run in Studio and nothing was published.**

## Fable route stage 1: Meadow core-feel slice, Checkpoint 1 (2026-11-21)

Branch `claude/meadow-stage1-checkpoint1` from `34780fb`. All eight stage-1 packages are implemented offline and committed: WP-01 `ef8b0dd`, WP-02 `a43812a`, WP-05 `40937b5`, WP-03 + WP-04 `b6dc2a6`, WP-06 `201e12f` (first integrated slice), WP-07 `e4b0db6`, WP-08 `3315f01`. Handoff, test ports and coverage changes: [GAME1_CHECKPOINT1.md](GAME1_CHECKPOINT1.md). Evidence: `docs/qa/latest-checks.json`. **Not run in Studio.** The next step is the owner's Checkpoint 1 playtest; stage 2 waits for it.

Updated 2026-11-04 (cloud production session, branch `claude/awesome-brown-27rwqo`). **OFFLINE ONLY (cloud container, no Studio). SCHEDULING PAUSED. UNATTENDED STUDIO TESTS DISABLED. Not a release candidate. Commits NOT pushed: GitHub returned 403 for both git and the connector (issue SS-23).**

## Final production plan execution — 2026-11-05/06

All eight phases of `FINAL_PRODUCTION_PLAN.md` implemented offline, each committed, pushed and verified on `claude/awesome-brown-27rwqo`:
771a36b (P1 cycles/fairness), e42f7ab (P2 living herd), bb33ff7 + 7c829ab (P3 feel/audio/menu, P4 Daily Stampede), 49401cb (P5 trial settlement, claim-on-results, economy v2), 055eda4 (P6 signatures/Starfall/layouts, P7 Weekly Remix), then the Phase 8 commit (security/telemetry, frozen funnel, soak + budgets, perf overlay, competitor comparison, docs, RC package).

- **Evidence:** `python3 tools/run_checks.py` → 60/60, sources unchanged, 13/13 headless scenarios (`qa/latest-checks.json`).
- **Soak (fake engine, 4 players × 20 cycles):** instances ≤ 3,821, herd ≤ 43 per arena, non-herd flat; per client herd 3.5 KB/s, state 1.6 KB/tick, total 9 KB/s. It caught a real 2.9 KB/tick state overrun, which is now fixed.
- **Audit fixes found during Phase 8:** Stampede Season runs handed out canyon Zip Tails in other arenas (SS-35); vacuous soak network checks (fixed and guarded).
- **Owner-facing:** [final assessment](GAME1_FINAL_ASSESSMENT.md), [RC package](GAME1_RC_PACKAGE.md), [playtest guide v2](GAME1_PLAYTEST_GUIDE.md), [competitor comparison](research/competitor_comparison_2026-11-05.md).
- **Not done (needs Studio or the owner):** V1–V12, audio upload, media capture, platform questionnaire, G4/G5. Not release-ready until then.

## Final direction review — 2026-11-05

- Branch preserved: all 19 session commits pushed and verified on GitHub (`claude/awesome-brown-27rwqo`, tip `b5b78bc` before this review).
- Research (search-summary based; Roblox sites, chart trackers and Reddit not fetchable here): `research/direction_review_2026-11-05.md`. Key evidence: Roblox discovery now weights 28-day retention; Fisch shows a felt catch skill plus bestiary works; seeded dailies keep leaderboards fair; documented failures to avoid (pay-to-win, crowding, repetition, exploits, performance collapse, griefing loss, streak FOMO).
- Code audit findings: 32 of 49 rank-ups grant nothing; Aurora reuses Meadow's gate and all arenas share one layout; creatures move at 10 Hz with no animation; no music; all 7 tabs visible at minute one; new players meet hazards 20–25 s after their first bank; **AFK exploit** (`roundXp(0)=60`).
- Output: `FINAL_PRODUCTION_PLAN.md` (launch scope, inventory, 16 system specs with acceptance tests, first-session sequence, mastery curve, failure-mode table, engine-validation matrix V1–V12, phased implementation order with cut line), decisions D10–D27, restructured `BACKLOG.md`. No code changed in this review.

## Cloud production session — 2026-11-04

Scope: autonomous milestone work requested by the owner (mastery depth, long-term progression, presentation, QA). No Studio, desktop control, GPU work, publishing, monetization or account actions. Protected backup and Cascade archive untouched.

- **Merged** `wip/spark-interrupted-20261103` (biome arena events, PB split checkpoints) after review; completed its interrupted supervisor change (25 supervisor tests pass).
- **Design spec v2** (`GAME1_DESIGN_SPEC.md`): critique of v1, pillars, verbs, round arc, arena identities, progression, acceptance criteria A1–A12. Durable `PROJECT_CHARTER.md`, `BACKLOG.md`, `DECISIONS.md`, `RUN_STATE.json` at repo root. Market snapshot `research/market_research_2026-11-04.md` (search-summary based; chart sites blocked by network policy).
- **Mastery depth (server-authoritative):** dash-through multi-catch on the movement-validated dash path; x4 STAMPEDE chain tier (tiers every 5 catches); personal Static Puffs (pop with dash, zap otherwise); zaps/sweeps scatter carried sparks back into the arena (recatchable, no saved progress lost); Spark Gate herding with flank ASSIST (Meadow/Aurora); Stampede Run lanes (Canyon); golden finale (any species → Gilded collection); haul and finale bank bonuses; buzzer forfeits unbanked style; herd density scales with players; first-encounter coaching hints.
- **Choices and difficulty:** eight perk side-grades (each with upside and downside), 2–3 slots by rank; Heat 0–5 personal difficulty ladder unlocked by Silver medals; loadout/heat locked during a round.
- **Long-term progression:** rank 1–50 (sqrt-score XP), 25 achievements with titles, daily (3) and weekly (3) goals with no streaks, 21 earned/guaranteed-price trails, records per arena × heat, optional all-time/weekly leaderboards (OrderedDataStore; memory doubles in Studio), AnalyticsService funnel/economy events. Profile schema v2 with v1 migration.
- **Economy calibrated** by `tools/economy_model.luau` driving the real modules; first run showed runaway inflation (rank 50 in 3.5 h, upgrades maxed in 3 rounds). Rebalanced medals (300/1,000/2,500/5,000), XP curve, upgrade costs, trail prices; 22 pacing bounds in `tests/SparkEconomy.spec.luau`. Known post-14 h glow surplus documented (`GAME1_ECONOMY.md`).
- **Client overhaul:** combo meter, floating tags, encounter visuals, golden compass, results breakdown with XP/rank/unlocks, seven-tab menu (Play/Goals/Album/Upgrades/Style/Records/Settings), per-arena colour grade, unverified built-in placeholder SFX.
- **World:** canyon lane landmarks, records boards; creature/static parts welded to one anchored root (≈20× fewer replicated CFrames, to be confirmed in Studio).
- **QA tooling:** `tools/run_checks.py` (portable fail-closed runner), `tools/lint_luau.py` (official luau-analyze undefined-global gate + module-member check), `tools/check_api_names.py` and a headless fake-Roblox engine (`tests/engine`, `docs/qa/HEADLESS_ENGINE.md`) that boots the real server and client scripts with API-dump validation. It found and we fixed: rejoin inheriting herding credit, scattered sparks never expiring, Replay swallowed by the shared rate limiter. The economy model and runner also caught balance-test drift and a NaN analytics guard.
- **Evidence:** `python3 tools/run_checks.py` → **44/44 passed**, sources unchanged during run (`qa/latest-checks.json`, Linux, Luau 0.744). Includes 9/9 headless scenarios (boot, onboarding, full round, 4-player contention/leave/rejoin, 10-round soak with flat instance counts, production DataStore path with injected failures, client boot, remote abuse). **None of this is Studio, physics, rendering, audio, device or human evidence.**
- **Next:** owner fixes GitHub write access; then follow `GAME1_PLAYTEST_GUIDE.md` (install, solo, 2/4 clients) and report; tune dash path radius, gate difficulty and static readability from real play.

## Previous state (2026-10-29)

Updated 2026-10-29 PDT. **OFFLINE ONLY. SCHEDULING PAUSED. UNATTENDED STUDIO TESTS DISABLED. New mastery gameplay is staged, not activated. Not a release candidate.**

## Latest manual offline batch — October 28–29 PDT

- Reviewed commits 0d178b2, 7ad1bca and 0f65326, complete AGENTS/charter/progress and incident report. Three independent agents audited transactions, added mastery progression, and hardened cleanup. No Studio MCP call, desktop control, graphical simulation or GPU workload was used. The protected backup hash and Cascade archive SHA match recorded values; last installed playable source remains befffcf.
- Fixed two integration defects: stale Playing state accepted actions past the exact 110-second deadline; a late first bank could enable an already-active sweep without warning. Actions now check the deadline directly; settlement precedes movement/hazards. Hazard eligibility starts a fresh grace/warning timeline. Settlement banks/records once, with persistent round receipts preventing duplicate mastery counters.
- Added Arena Rally: six ordinary Sparks banked at the gate in a 45-second arena window, solo or together. Each still-active contributor earns eight glow once at completion; no personal-skill inflation, starter/automatic-bank credit or repeat payout. Disconnect retains team progress but removes award eligibility. Arenas have independent windows. Values remain balance hypotheses, not measured fun.
- Added one bounded advisory catch outline/label using the server's pure targeting geometry and stable tie-breaking. Precision has shape/text cues, no extra flashing. A chain countdown clarifies six-second timing. Rally status and five finite skill milestone quests are integrated into menus/HUD. Persistent precision/dash counters, chain/challenge goals and per-arena medals extend mastery progression without resetting collection.
- Offline QA: **28 checks passed**, zero failed; 11 game scripts plus installer compile, exact Main-function integration **16 cases** (engine objects mocked), targeting/rally **8,461 assertions**, progression **265**, existing suites, and supervisor **19 tests**. [Commands, timestamps, environment and source hashes](qa/latest-checks.json). Installer generated locally only. Runner failure propagation was already verified in the previous batch and was not redundantly rerun.
- Supervisor milestone **87bdfb2** fixes telemetry/log-write cleanup bypasses, validates identity at observation and stop, propagates launcher deadlines, and reports startup/report failures. Live entry remains hard-disabled. MCP delivery, real OS identity binding, GPU sampling, multiplayer ownership, hung-Studio containment and total-storage-failure/readiness safeguards remain unverified. [Requirement matrix](GAME1_TEST_SUPERVISOR.md).
- Scheduling initially read PAUSED. After queued heartbeats arrived, configuration read ACTIVE on October 29; evidence does not establish who or what changed it. Restored PAUSED through the supported automation tool under the owner's standing instruction, preserving the restrictive prompt and schedule fields. Tool response confirmed PAUSED; no resumption is authorized.
- Remaining engine work: render/occlusion/mobile readability, input/physics/latency, hazard feel, actual 1/2/4-client rally/contention, platform persistence, audio binding/playback and device performance. G3/G4 remain open. This is an integrated offline candidate, not a release candidate or live cleanup certification.

## Owner correction and current work — takes precedence over historical testing notes

- Owner reported the abandoned simulation consumed resources for hours, Studio hung, and they force-closed it. The transcript has an unclosed local server/three-client session followed by a usage-limit error, with no independent cleanup. Local server logs span 23:57:31Z boot to a 01:58:28Z hang report. A graphics warning does not prove the cause of later display instability. [Incident audit](GAME1_WORKFLOW_CORRECTION.md).
- No foreground Computer Use, window focus, physical input, Studio launch/play or GPU-heavy work in this corrective session. Native MCP inventory/state reads found the intended place in **Edit**, instance f45da579-dc54-4292-b9ff-9cfe9a3c8aa2. No new activation. Do not use earlier Studio IDs without rechecking.
- Owner's protected evening backup rehashed unchanged: 81596f787935f27ca2edf661f5eed4486dac2a71ba559b19f16ef916eb572254, 136090 bytes. Never overwrite/move/delete it. Cascade archive is intact. Branch codex/playable-before-workflow-correction-20261027 preserves befffcf, the last installed source milestone.
- 0d178b2 commits the operating rules and audit, preserving pending historical reports/screenshots. 7ad1bca adds an independent cleanup-only worker and ten offline fault tests, including launcher exit/termination, timeout, identity mismatch, resource ceilings and stop verification. **Live mode is hard-disabled.** Real MCP/PID binding, GPU monitoring and hung-engine containment are not proven; this is not authorization for unattended tests. [Supervisor limits](GAME1_TEST_SUPERVISOR.md).
- New staged gameplay: server-owned precision/dash timing score, six-second chains with x3 cap, recoverable misses, rotating challenges, bronze/silver/gold results, persistent personal/per-arena bests, opt-in session scores, and a telegraphed infield sweep. Saved collection/glow are unaffected by mistakes. UI explains the loop; all code remains offline. [Mastery design](GAME1_MASTERY.md).
- Offline evidence: **24 checks passed, zero failed**, 2026-10-28 15:12:48–15:13:04 UTC, tested dirty 7ad1bca snapshot with exact source hashes and no source changes during the run. Includes Challenge 3970 assertions, mastery/profile/hazard integration 2246 assertions and supervisor ten tests. The deliberate runner failure returned exit 1 as expected. [Exact report](qa/latest-checks.json). No new live gameplay, audio, mobile, actual DataStore or device-performance result is claimed.
- The owner-paused automation was confirmed PAUSED and its stale prompt replaced with explicit offline-only/no-launch/no-desktop restrictions. Queued heartbeats do not authorize resumption. Only the owner can authorize scheduling again.

### Prior multiplayer batch, now accurately recorded

Build befffcf was installed with eight readbacks (Main f912bb57c605d70e205e79a41deda9de01bb5bf540a2182b0bcee5bd85a6f897). Local server a018c177-8cbf-4aba-a313-8c575991029b hosted Player1/Player2 plus a later Player3. The first two independently caught/banked one Bunvolt through real MCP E input (4 glow each), and each hid the other's private starters. Mixed Playing/Results phases and replay were observed. A scripted chase captured six distinct normal creature IDs for Player1; Player2's round ended during that diagnostic, so it did not prove same-target contention. The third client joined, but no four-client test completed. Normal shutdown was NOT verified. These partial results do not close G3 and must not be repeated unattended.

## Recovery and source

- Initial tree clean; main safely fast-forwarded from bcaabc6 to origin/main 6e8c535. Safety branch codex/safety-before-spark-sync-20261025 retained.
- Local and remote archive archive/cascade-pre-game1-pivot-20261024 remain bcaabc660d98619716cd51fbc99bd38c053635f2. Never rewrite them.
- Four live Cascade scripts exported verbatim into backups/cascade-studio-20261025/ with path/class/RunContext manifest. Original source remains in src/. In the tested Studio session, legacy scripts were disabled and Baseplate/SpawnLocation/hello script moved into ServerStorage.CascadeRecovery, not destroyed.
- Verified development place 127090454461830, universe 10769277416, title Project Cascade [DEV]. Initial Studio ID ec0f5394-bf5e-44ef-8784-457cf593fa2b; re-list each session.
- All three Cascade Script Sync roots positively mapped to absolute repository paths. Disposable ModuleScript synced Studio→disk then disk→Studio; cleanup propagated. See GAME1_STUDIO_WORKFLOW.md.
- **Git game/ is Spark's source of truth.** Run python tools/build_studio_install.py for compiled explicit Edit-mode installer and hash manifest in ignored build/. Spark is deliberately not Script Synced. All eight initial deployed scripts read back matching repository source exactly. No public publish performed.

## Implemented milestones

- 73ff312: 12 creatures, 3 biomes, 3 upgrades, quests, deterministic earned mutations, sanitized profiles, retry/session-lease persistence.
- 4a5c616: current top-earning mirror and Sep/Oct sampled concurrency research; release gates; draft store copy/storyboard. Revenue not inferred from concurrency.
- 0ae6852: six original synthesized WAVs, generator/provenance/hashes. **IDs blank: authored soundtrack not audible in game yet.**
- e39c3e6: three themed procedural arenas, twelve silhouettes, reproducible mock constructor smoke.
- 0321166 / 6fd5a1d: authoritative captures/banking, 110s rounds, shared events, herd behavior/obstacle avoidance, movement validation, serialized final saves, responsive HUD/menu/controls/parades/settings.
- bd23b31: live backup, installer/workflow, pure 1/2/4-contender simulation.
- 7b0cf69/da87ae0: rescue, starter placement, QA attributes and stable UI paths. The later bounded injected-fall test below verified one rescue case, not death/rejoin coverage.

## Latest completed implementation batch — 2026-10-26/27

- f1bc3f5: pending loads and detached departure saves remain tracked through shutdown; late loads release their leases; closing stops new progression. Save status acknowledges only the persisted revision, so an older write cannot mark newer rewards Saved. Eleven extracted-production-helper tests pass; actual engine shutdown/DataStore latency remains unverified.
- 3e8b28a: mobile action buttons avoid reserved thumbstick/jump areas; narrow titles/tabs scale; gamepad menus/results receive focus and restore selection after refresh. Eleven canvas-size cases pass geometric checks, not rendering or actual touch/gamepad interaction. See GAME1_CLIENT_QA.md.
- 4bf1556 and subsequent installer hardening: complete preflight before source writes, duplicate/class/sync/stale-source checks, readback, Edit-mode rechecks, transactional source/attribute/parent/enabled restoration on failure. Forty-five mocked assertions pass, including deliberate rollback failure reporting. A partial-source-write rollback has now also been rehearsed in a reopened local Studio backup; details below.
- tools/run_checks.ps1 now includes compilation, all Spark Luau suites, production lifecycle harness, world/layout mock smoke and audio checks, with timestamp/HEAD/dirty/source hashes/exit codes. Final run at 2026-10-27 05:22:53–05:23:35UTC passed all19 checks (0failed); intentional child failure returned exit1 and was correctly recorded as failed. No tested source changed during the run. See docs/qa/latest-checks.json for exact commands, hashes and outputs.
- b191aa8 and 862e91a: reject expired lease acknowledgments after delayed DataStore responses; Main gates progression on the last acknowledged absolute lease deadline. Seventeen persistence tests and twelve lifecycle helper tests pass. Real platform latency/takeover remains unverified.
- e0e90a2: finite owner-only first catches, no replay refill, and ordinary herd clearance from the bank prevent stationary starter farming. Rules suite expanded to 2,045 assertions. Current solo input evidence supports the limited camping case below; multiplayer ownership and overlapping starter visuals still need live review.
- 45144f8: client visibility hides other players' private starter creatures; eleven event-double assertions and later two-client visibility checks passed. See current correction notes for the incomplete multiplayer batch.
- Latest complete runner: **20 checks passed**, zero failures, 2026-10-27T23:53:27.7074851Z–23:53:32.0634716Z. Report records dirty HEAD 862e91a with client visibility changes, exact source hashes and no source changes during the run; intentional child failure returned exit 1 as expected. This is the tested snapshot subsequently committed as the visibility milestone, not a claim that later dash edits passed.
- Durable issue ledger: docs/GAME1_ISSUES.md. Offline fixes are not marked engine-verified closure.

### Studio recovery and latest source activation

On October26, opened Project Cascade [DEV] in Studio a9042237-c870-4f83-ab86-16e43de5712d and verified place127090454461830/universe10769277416. Initial Spark sources were still present; newer patches were not installed. The local Download a Copy dialog became unresponsive while naming pre-refresh-place-20261026.rbxl. The target file does not exist; **no full-place backup success is claimed**. Escape timed out, process64196 reported Responding=False, and a read-only MCP state query remained stalled and was canceled. No forced process termination or public save/publish was performed.

At 2026-10-27 05:22UTC MCP returned an empty studios array. That temporary blocker is superseded by the following verified recovery; the failed filename above must not be confused with the successful evening backup.

- Full local backup `backups/cascade-studio-20261025/pre-refresh-place-20261026-evening.rbxl` exists: 136,090 bytes, SHA256 `81596f787935f27ca2edf661f5eed4486dac2a71ba559b19f16ef916eb572254`. Its filesystem last-write time is 2026-10-27T05:46:23.8077187Z. Metadata is committed in `backups/cascade-studio-20261025/full-place-backup.json`.
- Reopened that file in Studio `9198099a-cc34-49ee-b49a-5a1b27082b61` as a local PlaceId/UniverseId 0 copy. Injecting a table into the installer's final Source assignment produced `ProtectedString expected, got table; rollback failures=0`. All twelve saved source snapshots, SourceSHA attributes and BaseScript enabled states matched after rollback. Closed without saving; backup hash unchanged. This proves the tested partial-write failure path, not process-crash recovery or every rollback failure mode.
- Current development instance `4273c080-67ba-410b-ad51-3522335b16b1` is Project Cascade [DEV], PlaceId 127090454461830 / UniverseId 10769277416. Reverified all three absolute Cascade sync roots, then a disposable `SparkSyncProbe` passed Studio→disk and disk→Studio exact-string checks and deletion cleanup. No System32 mapping observed.
- Generated and installed commit **862e91a**, then read back all eight Spark sources matching repository source with normalized line endings. Git `game/` remains the single source of truth. No public publish or production DataStore writes performed.
- Detailed actions, constraints and screenshots: [October 27 live report](qa/2026-10-27/live-studio.md).

## Tests actually performed

Official Luau 0.744 under ignored .tools/luau. Reproducible commands:

```
.tools/luau/luau.exe tests/SparkProfile.spec.luau
.tools/luau/luau.exe tests/SparkPersistence.spec.luau
.tools/luau/luau.exe tests/SparkRules.spec.luau
.tools/luau/luau.exe tests/SparkSessionSimulation.spec.luau
powershell -NoProfile -ExecutionPolicy Bypass -File tests/SparkWorldSmoke.ps1
python tools/generate_audio.py --verify
python tools/build_studio_install.py
```

- Profile8 tests; latest focused Persistence17 tests, Rules2,045 assertions and Lifecycle12 tests passed. Pure failure injection, sanitization, lease exclusion and duplicate protection covered; see commit-specific scope above.
- Pure 1/2/4-contender simulation: 12,456 assertions, 70 player-rounds, 1,680 unique captures passed. **Not separate Studio clients or Main engine orchestration.** See docs/qa/SparkSessionSimulation.md.
- Mock construction: 609 instances / 565 Parts / 123 colliders for world; 206 Parts for one of each species; 27 yields. **Not rendering/performance evidence.**
- Six audio format/peak/DC/edge/hash checks pass; 3,218,682 bytes. **No audible QA/platform playback yet.**
- Eight production scripts compile; initial deployed source readback matched. Compilation is not runtime proof.

### Actual solo Studio run — 2026-10-25

Studio0.744, verified place, build bd23b31 (Main0321166, Client6fd5a1d), isolated memory persistence, no production DataStore writes.

- MCP Play exposed Client/Server. HUD, three arenas, 54 moving creatures booted. Inspected client/server console contained no reported game errors in this run.
- Actual MCP W/E and character_navigation: Bunvolt caught/carried, return to bank awarded exactly4 glow, dash feedback observed. Album opened with real pointer input and showed1/12 discovered, Bunvolt1 banked.
- Observed log after join: first_action11.091s; first_catch20.456s; first_bank38.853s; first_round110.184s. **Action10s/reward20s gates were missed in this first test**, which included tool-inspection delays. Starter placement then tightened; retest pending.
- Rendered album screenshot saved at docs/qa/2026-10-25/album.png; other inline screenshots inspected but not all saved.
- Instant MCP clicks/keyPress did not reliably activate UI. Explicit mouseButtonDown→150ms wait→mouseButtonUp→200ms wait successfully fired MouseButton1Click/Activated. Use stable GUI paths from da87ae0. Temporary QA instance renames/signals were play-only diagnostics.
- Quests tab click issued; claim/upgrade/replay not verified. No real multi-client/mobile/DataStore/audio/ten-round soak/physical-device performance tests yet.

### Actual solo Studio runs — October 27 continuation, build 862e91a

Two fresh solo sessions used isolated memory profiles. Inputs were actual MCP keyboard actions; menu transactions below used observed native UI clicks. Reported funnel times are telemetry elapsed from server join, not an independently measured visible-spawn or human-comprehension benchmark.

- Run 1: first_action 0.464s, first_catch 0.464s, first_bank 0.514s; first_round 110.009s. Reached two banked catches / 9 glow; ten additional stationary E pulses left both values unchanged. This bounded case supports the camping fix, not every exploit scenario. No game errors were reported in the inspected console window.
- Run 2: viewport focus delayed input; first_action 36.196s, first_catch 36.197s, first_bank 36.198s; first_round 110.046s. After focusing the game viewport, movement/capture pulses reached three banked catches, 12 glow, three discovered species and zero remaining starters. The delayed run is retained as a failed timing sample, not discarded as a pass.
- Native quest UI: first-haul claim changed 12→22 glow; repeated click left 22 unchanged. First-round claim changed 22→37. Native upgrade UI: boots purchase changed 37→17 glow and level 0→1; another unaffordable purchase attempt left 17 / level 1 unchanged. Screenshots: [quests](qa/2026-10-27/quests-claimed.png), [boots](qa/2026-10-27/boots-upgrade.png).
- Actual native Chase Again click hid Results and started Playing with timer 1:48; 17 glow, three species, three banked, zero starters and one completed round were retained. Client state confirmed boots level 1, dash cooldown 2.65 and both quests claimed. The replay did not refill starter allowance. First-upgrade/replay telemetry at 28,167.895s / 28,212.321s reflects a long interrupted idle session, not first-session pacing.
- **Historical dash defect:** accepted Shift feedback produced no meaningful movement (69 observations, z min=max=38). The subsequent planar-actuator test below demonstrated displacement; befffcf committed that fix and cleanup on correction/teleport. Broader regression is pending.
- Follow-up live build: 45144f8 plus uncommitted Main planar LinearVelocity dash fix, all eight source readbacks matched. Actual Shift input moved the character from z 38 to 27.259985, with peak speed 65.8760 across 61 inspected samples; two samples observed the actuator. Subsequent E/S capture/bank awarded 4 glow / one catch, and server inspection found no remaining SparkDashVelocity or attachment. Inspected console reported no game errors. This closes the reproduced zero-displacement case; high-latency, collision, multiplayer and repeated-dash lifecycle tests remain open. Exact hashes and scope are in the live report.
- Diagnostic-run first_action 13.070s / first_catch 30.772s / first_bank 33.758s include focus/instrumentation delays and are not a fresh-hook success sample. Actual 2/4-client, platform persistence, device/audio and ten-round engine tests remain outstanding.
- Explicit engine-script diagnostics on that follow-up build: replicated foreign-starter probe hid all 15 parts and one billboard in the real client; injected fall from y=-30 rescued to y=2.998046875 with health 100 and unchanged 4 glow / one banked catch; malformed/unearned request batch (including 100 first-haul requests) left progression unchanged, and subsequent actual E input reached 7 glow / two catches. Probes were removed. This is single-client script injection, not actual two-player or death/rejoin coverage; detailed inputs are in the live report.

## Gates and next work

| Gate | Status |
| --- | --- |
| G0 | Identity/archive/full local backup/mappings/two-way probe verified; local-copy partial-write rollback rehearsed; eight-source activation readback verified |
| G1 | Live captures/banking, 110s rounds, quest idempotence, boots debit, replay and repaired dash displacement observed; broader movement regression and independent comprehension pending |
| G2 | Broad implementation exists; audio binding, gameplay/art polish and complete live audit pending |
| G3 | Offline suites and partial solo/two-client evidence; four clients, contention, cleanup, soak, device and engine persistence incomplete. Live testing disabled |
| G4 | NOT READY; no owner candidate playtest requested |
| G5 | NOT AUTHORIZED |

1. Continue offline game development and integration tests: creature variety, arena-specific challenges, animation/readability, co-op scoring and progression balance.
2. Keep engine tests and new source activation queued. No GUI launch or play mode during the initial correction. Independent cleanup prototype is not live certification.
3. Future owner-approved supervised test must first prove exact process ownership, independent normal stop, stopped-state verification and resource monitoring. Keep unattended use disabled if hang cleanup cannot be made safe.
4. Prepare original audio bindings and packaging offline; audible/mobile/performance/soak tests remain pending. No publication, account changes, Robux or monetization.

## Continuation

Desktop heartbeat continue-spark-stampede-production is **PAUSED BY OWNER**. Confirmed and retained paused; prompt now prohibits queued launches or desktop control. No automatic resumption. Manual offline work may continue under the corrected rules. Subagent usage limits interrupted this correction too; root completed the supervisor prototype and gameplay integration without launching Studio. No credentials, Robux spending, monetization or public publishing.
