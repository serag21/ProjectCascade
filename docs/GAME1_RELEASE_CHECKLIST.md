# SPARK STAMPEDE — release checklist

## Hype release "Lasso a Spark" — 2026-12-07 (offline only)

Plan: [GAME1_HYPE_PLAN.md](GAME1_HYPE_PLAN.md). Decisions: [GAME1_HYPE_DECISIONS.md](GAME1_HYPE_DECISIONS.md). Owner: [GAME1_OWNER_TASKS.md](GAME1_OWNER_TASKS.md), [GAME1_PRERELEASE_TEST.md](GAME1_PRERELEASE_TEST.md), [GAME1_STORE_KIT.md](GAME1_STORE_KIT.md).

- [x] H1 pen, idle and offline income, rarity/size/mutation traits (offline).
- [x] H2 store: 4 passes, 4 products, idempotent receipts, ships disabled (offline).
- [x] H3 cash zones (Canyon, Aurora), Spark Storm and Mega Storm, leaderstats, odds panel (offline).
- [x] H4 first-minute progressive disclosure, responsive phone layout, rarity reveal (offline).
- [x] H5 store kit, update calendar, pre-release test guide, Studio test kit (offline/docs).
- [ ] Owner pre-release test in Studio (guide above), all sections A–G. Started 2026-12-18 on `1342c41`: first impressions led to the camera fix (SS-56) and the risk and immersion work (SS-57/58); see [GAME1_RELEASE_RUNWAY.md](GAME1_RELEASE_RUNWAY.md).
- [x] R1 release prep (offline): `ProcessReceipt` re-verified against Roblox docs and fixed to wait for the buyer's save on join; models for all 12 species (Canyon/Aurora Sparks were invisible); Open Cloud tool `tools/roblox_cloud.py` (passes/products created not for sale, audio in priority order, store media, gated go-live); store art in `release/art` (icon, 4 thumbnails, 8 item icons).
- [x] C creature desirability (offline): rarity effects and poses, Buddies with powers, Sparkdex milestones, announcements ([doc](GAME1_CREATURE_DESIRE.md)). Visual quality and performance in Studio not yet checked.
- [x] D owner-feedback batch (offline): harder Sparks with darting and zaps, dash bumps with clash and opt-out, Lucky Lasso, income clarity, BuilderSans HUD, 56 trails in 12 designs, and a 5th pass (Neon Trail Pack, guaranteed, hidden until created). Feel and difficulty not yet checked in Studio (pre-release guide section B3).
- [ ] Owner adds Open Cloud key scopes (GAME1_OWNER_TASKS.md §1); agent then creates items, uploads audio and store media.
- [ ] Owner approves go-live of purchases; a real purchase of each kind in a published private test place.
- [ ] Audio uploads complete (10/month unverified); thumbnails replaced with real Studio captures when available.
- [ ] Experience settings: Max Players 6, genre, maturity questionnaire, private servers.
- [x] Known gap fixed offline (2026-12-14/15): Canyon and Aurora Sparks have their eight bespoke behaviours and telegraphs (SparkSpecies, SparkHerd, SparkCreatureView specs; ScenarioW 34 checks). Studio look and feel: owner test steps 13–14.
- [x] Zone events (offline, 2026-12-14): hourly First Spark contest per zone, co-op Legends every 4th round (solo-completable: one wrap fewer alone), Fizz Canyon geysers, Aurora starfall; earned trails, titles and tokens (SparkZoneEvents spec; ScenarioV 66 checks). All four ran on schedule with no console errors in an attended solo Studio check on 2026-12-15; readability and fairness with a person playing: owner test section C2.
- [x] Canyon and Aurora world art (offline, 2026-12-15): cliffs, shelves, the Arch, terrace, landmarks, decor and boundaries within part budgets (ScenarioM 297 checks); camera pull-in at cliffs. Seen in an attended Studio check on 2026-12-15 (solo walks up the Canyon ramp and the Aurora stairs, no holes or stuck spots); still to be judged in the owner test (SS-45).
- [ ] **Owner approval before any public release.**


Created 2026-10-25; updated 2026-11-05. **Release candidate: offline build only. NOT release-ready until V1–V12 pass in Studio. Public publishing and monetization: NOT AUTHORIZED.**

## Final production plan execution — 2026-11-05 (offline only)

Plan: `FINAL_PRODUCTION_PLAN.md` Phases 1–8. Owner-facing summary: [final assessment](GAME1_FINAL_ASSESSMENT.md) · [RC package](GAME1_RC_PACKAGE.md) · [playtest guide v2](GAME1_PLAYTEST_GUIDE.md). "Offline" means the real scripts pass the Luau specs, the exact-production-function integration harness and the headless fake engine. It is **not** Studio evidence.

- [x] Phase 1 round architecture and fairness (synced cycles, podium, Sit out/AFK, non-collision, assists, staged threats, Profile v3): offline.
- [x] Phase 2 living herd (HerdNet + CreatureView): offline; herd ≈3.5 KB/s, state ≈1.6 KB/tick, total ≈9 KB/s per client in the 4-player × 20-cycle fake-engine soak.
- [x] Phase 3 feel, UI, audio, first session, accessibility: offline; 15 cues + 3 music loops generated and verified (`--verify`, `--reproduce`), **not uploaded or heard**.
- [x] Phase 4 Daily Stampede (seeded course, normalized rules, retry/leave, daily board): offline (ScenarioJ, ScenarioG trial path).
- [x] Phase 5 progression density, goals, claim-on-results, economy model v2: offline (`GAME1_ECONOMY.md`).
- [x] Phase 6 Species Signatures, Aurora Starfall, per-arena obstacle layouts: offline (ScenarioK).
- [x] Phase 7 Weekly Remix: offline (`SparkRemix`).
- [x] Phase 8 security additions, exploit telemetry, frozen analytics funnel, 20-cycle × 4-player soak with budgets, Studio-only perf overlay (F8), competitor comparison, store copy v3, trailer v3, shot list, playtest guide v2, RC package: offline/docs.
- [x] V1 install + readback in Studio (builds `c6e7723` and `1342c41`, 70/70 SHA256 readbacks, 2026-12-15; repeat for each newer build) · [ ] V2 dash-through reliability · [ ] V3 herd smoothness · [ ] V4 presentation bar · [ ] V5 synced cycles with 2/4 clients · [ ] V6 Daily Stampede parity · [ ] V7 audio uploaded and balanced · [ ] V8 real DataStores in a test universe · [ ] V9 mobile/gamepad devices · [ ] V10 performance budgets on devices · [ ] V11 supervised 4-client soak · [ ] V12 owner RC playtest (G4).
- [ ] Media captured from the real game (icon, thumbnails, trailer).
- [ ] Experience questionnaire / maturity label; optional badges; private friend beta (owner).
- [ ] G5 publish decision (owner). Monetization remains a separate approval.

## Cloud production session — 2026-11-04 (offline only)

New offline-implemented systems (dash-through, statics, Spark Gate, Stampede Run, golden finale, buzzer, perks, Heat, rank, achievements, daily/weekly goals, trails, leaderboards, analytics, client overhaul) are **not** checked off below: every G1–G3 item requires live Studio evidence. Offline evidence: 44/44 checks including 9 headless fake-engine scenarios (`qa/latest-checks.json`, `qa/HEADLESS_ENGINE.md`), economy bounds (`GAME1_ECONOMY.md`). Owner procedure: `GAME1_PLAYTEST_GUIDE.md`.

- [x] Design specification with acceptance criteria (`GAME1_DESIGN_SPEC.md`).
- [x] Economy model and pacing bounds from the real modules (`GAME1_ECONOMY.md`).
- [x] Store description draft v2 matching the new mechanics, pending QA (`GAME1_PACKAGING.md`); monetization proposal only (`GAME1_MONETIZATION_PLAN.md`).
- [ ] Session branch pushed to GitHub (blocked: 403, issue SS-23).
- [ ] New mechanics installed and played in Studio (B-01/B-02).

## Operational gate added October 28 PDT

- [x] Foreground desktop control and unattended Studio launches prohibited in AGENTS; queued automation prompt corrected and kept PAUSED.
- [x] Owner's evening backup rehashed unchanged; prior playable source preserved on a recovery branch.
- [x] Independent cleanup worker tested offline, including launcher termination and bounded failure reports. Live entry point refuses execution.
- [ ] Exact Studio/process ownership, independent MCP stop and stopped-state verification proven in an explicitly approved engine test.
- [ ] GPU/CPU/resource containment and hung-engine cleanup proven without touching unrelated apps.
- [ ] Owner authorizes any future scheduling resumption. **Until then: offline only, no unattended play.**

New mastery/score/sweep, rally, target preview and skill milestone code is staged offline and has not been activated. Twenty-eight offline checks include 16 production transaction cases and 19 cleanup fixture tests; none certify live operation. Earlier checkmarks do not establish quality of these new mechanics. See [incident audit](GAME1_WORKFLOW_CORRECTION.md) and [mastery scope](GAME1_MASTERY.md).

This is a gate ledger, not a test report. An unchecked item is not passed. Implementation, static inspection, pure-module tests, scripted engine tests, real client interaction and human usability feedback are different evidence classes. When checking an item, link the dated report/artifact and exact commit. See `GAME1_PROGRESS.md` for the latest production state; this document initially records requirements without claiming tests that another agent may be running.

## G0 — recoverable source and Studio

- [x] Local modifications preserved; `origin/main` synchronized without discarding changes; resulting commit recorded. Evidence: [dated production log](GAME1_PROGRESS.md) and [sync record](GAME1_STUDIO_WORKFLOW.md); initial live build bd23b31, not the newest staged build.
- [x] `archive/cascade-pre-game1-pivot-20261024` exists locally/remotely at the expected snapshot; no archive rewriting. Evidence: [dated production log](GAME1_PROGRESS.md) and [sync record](GAME1_STUDIO_WORKFLOW.md); initial live build bd23b31, not the newest staged build.
- [x] Intended Studio `studio_id`, process, place identity, local file and server state recorded. Current instance4273c080-67ba-410b-ad51-3522335b16b1, place127090454461830, universe10769277416; see [October27 live report](qa/2026-10-27/live-studio.md).
- [x] Existing place saved/backed up before latest source refresh; backup location/recovery procedure recorded. [Backup metadata](../backups/cascade-studio-20261025/full-place-backup.json); reopened full copy136,090bytes with unchanged SHA256 after rehearsal. Initial pivot preservation used archive/script exports and in-place recovery objects.
- [x] Actual Script Sync destinations inspected; no target resolves under Windows/System32 or outside the chosen repo root. Evidence: [dated production log](GAME1_PROGRESS.md) and [sync record](GAME1_STUDIO_WORKFLOW.md); initial live build bd23b31, not the newest staged build.
- [x] Disposable **file → Studio → file** probe observed in both directions, with exact paths and cleanup. Evidence: [dated production log](GAME1_PROGRESS.md) and [sync record](GAME1_STUDIO_WORKFLOW.md); initial live build bd23b31, not the newest staged build.
- [x] Single source of truth documented and enforced; staged implementation does not compete with live Studio edits. Evidence: [dated production log](GAME1_PROGRESS.md) and [sync record](GAME1_STUDIO_WORKFLOW.md); initial live build bd23b31, not the newest staged build.
- [x] Repeatable deployment and rollback verified for the tested failure path. Eight-source862e91a readback matched the intended place; partial-source-write rollback restored12 snapshots in its reopened local backup with0 rollback failures. This does not establish crash recovery or every failure mode. [Evidence](qa/2026-10-27/live-studio.md).

## G1 — playable first loop, not a delivery milestone

- [ ] Enter solo directly into a coherent arena, facing targets and an unmistakable next action.
- [x] Actual movement, dash, steering/capture and banking performed in a real client. Initial dash feedback without movement was reproduced, then a planar actuator fix moved z 38→27.259985 with peak speed 65.8760; normal capture/bank worked afterward. Broader regression remains pending. [Live evidence and exact source hashes](qa/2026-10-27/live-studio.md).
- [ ] Visible interaction ≤10s and first reward ≤20s, measured from spawn; sample count and video/log timestamps provided.
- [ ] Independent tester understands solo objective ≤60s; record method and observation, not an invented score.
- [ ] First satisfying complete round ≤120s from spawn, including result presentation; replay works immediately.
- [ ] Captures, inventory, currency, upgrades and unlocks are server-authoritative.
- [ ] Client and server output inspected after the complete round; errors fixed and retested.

## G2 — complete launch content

- [ ] Three visually distinct arenas with coherent art, stable landmarks, obstacle routes and safe navigable boundaries.
- [ ] Twelve authored creature silhouettes visible at gameplay scale, with legible traits and differentiated behavior.
- [ ] Character/creature motion, capture animation, bank celebration and restrained finale VFX reviewed in rendering.
- [ ] Music, UI/capture/bank SFX and positional event audio audible, balanced and tracked in an asset-provenance ledger.
- [ ] No unlicensed or unapproved paid assets; no missing/deleted audio assets in actual engine output.
- [ ] Album/index, selected collection display/parade, three meaningful upgrades, milestone/quest progression and replay goals work.
- [ ] Entire HUD, onboarding, upgrade/shop display, quest view, album, results and settings are complete.
- [ ] Touch, desktop and feasible gamepad controls documented; no critical function requires hover or a physical keyboard.
- [ ] Reduced motion/VFX, music and SFX settings persist and actually alter rendering/audio.
- [ ] Persistent profiles restore coins, collection, upgrades, quests, settings and return state.
- [ ] Load errors never overwrite prior data or allow misleading permanent progression; save errors show honest UI state.
- [ ] First-session events instrumented; test telemetry separated from future live cohorts.

## G3 — required QA matrix

| Run | Minimum procedure | Required evidence | Status |
| --- | --- | --- | --- |
| Fresh solo | Default profile; move, dash, catch, bank, finish, upgrade, replay | Timed action log, client/server output, screenshots/video | PARTIAL: 862e91a catches/banks, 110s results, actual quest claims, boots debit/idempotence and replay observed. Follow-up dash fix has measured solo displacement and cleanup; complete new-build loop regression pending. [October27 report](qa/2026-10-27/live-studio.md) |
| Two clients | Same-target race, both bank, one late joins, one disconnects | Both client views, server inventory totals, no duplicate catch | NOT RUN / evidence pending |
| Four clients | All moving/catching; mixed round phases; one disconnect/rejoin | Per-client state and objective completion; server errors | NOT RUN / evidence pending |
| Ten-round soak | Ten consecutive complete rounds, arena/events rotation, replay every round | Round count, timings, instance/memory/network trends, no softlock | NOT RUN / evidence pending |
| Death/respawn | Respawn carrying creatures and near round completion | Defined carry policy, restored HUD/control, no double reward | PARTIAL: script-injected fall rescued from y=-30 to y≈3 with unchanged progression/health100; actual death, carried creatures and near-round-end cases pending |
| Rejoin/save | Bank, upgrade, claim quest; leave and reconnect | Exact before/after persisted values, session-lock behavior | NOT RUN / evidence pending |
| Failure injection | Failed load, throttled save, transient retry, shutdown, competing session | Reproducible pure/integration commands and assertions | Pure/profile/persistence/lifecycle tests passed; engine integration pending. [Report](qa/latest-checks.json) |
| Remote abuse | Wrong types, NaN/infinity, floods, invalid IDs, out-of-range capture/bank | Rejection evidence; legitimate controls remain usable | PARTIAL: engine-injected wrong Action type, NaN/infinite Biome, unknown upgrade/quest and100 unearned quest requests left progression unchanged; real E capture worked afterward. Broader security cases pending |
| Mobile | Portrait/landscape and representative low-end target; real touch controls | Device/resolution, HUD images, frame time and memory | NOT RUN / evidence pending |
| Accessibility/audio | Reduced motion, SFX/music off/on, color/shape clarity | Real rendered/audio observations, persistent settings | NOT RUN / evidence pending |

No QA row may be marked passed by checking source alone. Synthetic players do not substitute for separate running clients. An emulator result must be labeled as an emulator result; it does not establish physical-device performance.

### Every test report must include

- UTC timestamp and user-local date; exact commit, command or tool action, test environment/Studio version/place identity and profile setup.
- Expected and observed outcome; actual duration/sample count; error excerpts or explicit inspected log window.
- Evidence location: screenshot/video, structured metrics, test output or saved reproduction.
- Failed/blocked/not-run cases with reason and next action. Missing tools are blockers, not passes.
- Whether player input was actual client input, engine script injection or pure mocked logic; what that method cannot prove.

Performance acceptance is not satisfied by an unmeasured claim of stable frame rate. Establish representative device and numeric budgets, measure frame-time distribution during busiest events with four players, and compare instance count/memory before and after the soak. Record graphics quality and network conditions. Investigate growth and optimize before candidate status.

## G4 — reviewable candidate

- [ ] All P0/P1 launch blockers closed with retest evidence; durable issue tracker reflects remaining nonblocking issues.
- [ ] Icon/thumbnail files exist and match actual release quality; screenshot and trailer footage captured from current build.
- [ ] Store copy accurately describes available mechanics; no implied rewards, monetization or features that do not exist.
- [ ] Provenance, accessibility/audio review, package inventory and rollback steps complete.
- [ ] Owner experience/channel identity verified; no accidental public publish while preparing.
- [ ] **Owner actually plays the coherent release candidate** and records approval or actionable feedback.
- [ ] Feedback fixed/retested; candidate commit and archived artifacts recorded.

## G5 — separate owner authorization required

- [ ] Explicit owner confirmation for public publication recorded.
- [ ] Any Robux spending separately authorized; no paid asset purchase inferred from build authority.
- [ ] Any monetization enablement separately authorized; guaranteed cosmetics only unless policy review and additional approval permit otherwise.
- [ ] Publish/smoke check performed only after authorization; recovery candidate retained.
- [ ] Live funnel/retention dashboard verified; first seven days monitored for crashes, save failures and early exits.

## Current honest blockers

October28 PDT: foreground control and unattended play are disabled; scheduling remains paused. The cleanup worker passes ten offline fault tests but is not live-certified. Twenty-four offline checks pass for the staged mastery build; it has not been activated. Earlier solo and partial two-client results do not close contention, four-client, shutdown, soak, audio, platform persistence, device or packaging gates. No human-comprehension or candidate-quality claim is implied. See [incident audit](GAME1_WORKFLOW_CORRECTION.md), [issue ledger](GAME1_ISSUES.md) and [production log](GAME1_PROGRESS.md).
