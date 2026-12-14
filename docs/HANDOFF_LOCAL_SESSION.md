# Handoff: cloud session → local PC session (2026-12-14)

Read this first, then `AGENTS.md`, `docs/GAME1_PROGRESS.md` (top section) and `docs/GAME1_HYPE_DECISIONS.md` (H-1 … H-32). This file is the single entry point. Everything the cloud session knew is in the repo.

## 1. Where things stand

- **Branch:** `claude/meadow-stage1-checkpoint1` on `serag21/ProjectCascade`. All work is here; nothing has been merged to `main`. The last cloud commit is batch D (`ec9df8e`) plus this handoff. Do not touch `main`, `archive/*` or `backups/` (see AGENTS.md; the `.rbxl` backup and its SHA256 must be preserved).
- **Game:** "Lasso a Spark" (working title Spark Stampede). Draw a lasso loop around creatures (Sparks), bank them in a pen that earns cash per second (online and offline). Features:
  - 7 rarities, sizes and mutations;
  - 12 species across 3 zones (Pop Meadow, Fizz Canyon, Aurora Arcade);
  - Buddies with powers and an 84-cell Sparkdex with milestones;
  - rebirth, a daily gift, codes, Spark Storm and Mega Storm;
  - 56 trails, formations, bursts, tags and titles;
  - a shop (5 passes, 4 products) that ships hidden until real IDs exist.
- **Batch D (latest, from the owner's play feedback):**
  - harder Sparks: rarity-scaled awareness, nervous edging, Rare+ darting and ring breakout, static zaps;
  - dash bumps with clash, immunity and a settings opt-out;
  - Lucky Lasso catch-up luck;
  - income clarity: the counter says "from N Sparks ›" and opens PEN, which lists $/s per Spark;
  - BuilderSans HUD text, with the smeared button stroke fixed;
  - the trail expansion and the Neon Trail Pack pass.
- **Verified offline only:** `python tools/run_checks.py` gave 115/115 in the cloud (Linux), including 22 headless engine scenarios. **Nothing has ever run in Roblox Studio for the hype/C/D builds.** Feel, visuals, difficulty and performance are unverified until Studio.

## 2. What the owner is about to give you

The owner finished **Claude Design** (creature and look bible from `docs/CLAUDE_DESIGN_PROMPT.md`) and will paste its **implementation prompt** into this session. It describes the new creature looks, rarity forms and which attachments to use. Until it arrives, do the self-service work in §4. When it arrives:

1. Save it verbatim to `docs/design/CLAUDE_DESIGN_HANDOFF.md`, plus any exported files (JSON spec, PNGs) under `docs/design/` or `release/design/`, and commit.
2. Map it onto the existing data-driven pipeline. **Keep species ids** (`pip, bunvolt, cubloom, flutter, sunshell, ziptail, prickle, dunefin, crownlet, ribbubble, starwhirl, antlume`); saves, the Sparkdex and tests key on them.
   - Species shape data: **edit the JSON in `design/fable/data/`** (models, creatures), then run `python tools/gen_design_data.py` to regenerate `game/ReplicatedStorage/Spark/Design/*.luau`. Never hand-edit the generated Luau; `run_checks` verifies they match.
   - Builder: `game/StarterPlayer/StarterPlayerScripts/Spark/CreatureKit.luau` (parts, feet at the root, y = 0..h; sets `Accent`/`BodyColor` attributes).
   - Rarity effects: `game/StarterPlayer/StarterPlayerScripts/Spark/RarityFx.luau` (pure `layout`, `attach`, `step`; 20-part FX budget `Collection.FX_PART_BUDGET`; lite mode for pens and parades). Tests: `tests/SparkRarityFx.spec.luau`.
   - Animation and poses: `CreatureView.luau` (hover, flourish, posing flag 128).
   - Trails: `Progression.TrailDesigns` and `Progression.Trails`, built by `buildTrail` in `Main.server.luau`. If the design gives textures, set `Trail.Texture` and `ParticleEmitter.Texture` there.
   - Store art mirror: `tools/store_art/render.js` (re-render with three.js, then `tools/store_art/finalize.py`).
3. **Meshes and textures:** if the design calls for MeshParts or images, upload them with Open Cloud `asset:write` (`tools/roblox_cloud.py`; extend it for models and decals) or through Studio. Record asset IDs in a generated module like `AudioCatalog`/`MonetizationIds`, never hand-typed into several places. Keep a primitive fallback so the game still works with ID 0.
4. Budgets (from the design prompt): about 12 base parts and 20 FX parts per creature; meshes under 4k triangles (Common) and under 10k (Mythic/Secret); no flashing over 3 Hz; silhouettes that differ by shape (colour-blind safe).
5. Re-run the checks, rebuild the installer, update the docs, commit and push.

## 3. What is waiting on the owner (keep their steps to the minimum)

The owner is very busy. **Drive the steps yourself** with the local browser or Studio and stop only at the exact click or credential only they can give. Do not hand them a checklist.

| # | Item | What you can do yourself | The owner's minimal step |
| --- | --- | --- | --- |
| 1 | **Open Cloud API key scopes** (blocks store setup) | Open `https://create.roblox.com/dashboard/credentials` in the browser, find or create the key, select the scopes listed in `docs/GAME1_OWNER_TASKS.md` §1 (game passes, developer products, assets read/write, universe places write, legacy universe manage), restricted to universe **10769277416** (Project Cascade [DEV]). | Log in or 2FA if asked, and confirm save. Then the key value goes into **the local environment variable `ROBLOX_API_KEY`** (user-level, e.g. `setx ROBLOX_API_KEY …` typed by the owner, or pasted into a prompt that never echoes). **Never commit the key or print it.** |
| 2 | Run the store setup | `python tools/roblox_cloud.py status`, then `monetization --apply` (creates 5 passes and 4 products **not for sale**), `audio --apply --limit 10`, `store --apply`. All idempotent; IDs go to `release/cloud_ledger.json` (created on first apply). | None. |
| 3 | Icon and thumbnails if Open Cloud refuses the source language | Open Creator Hub → experience → Places/Basic Info in the browser and attach `release/art/icon.png` and `thumb_1..5.png` with the alt text from `tools/roblox_cloud.py` `THUMBNAILS`. | A file-picker click if the browser automation can't set the file. |
| 4 | Studio connection | Use the Roblox Studio MCP server (AGENTS.md "Repo and Roblox Studio integration"): select the Project Cascade [DEV] `studio_id`, check sync, install the build (`python tools/build_studio_install.py` → `build/install-spark.luau`, run in Edit mode). | Studio open with Assistant → Manage MCP Servers → "Enable Studio as MCP server" (one time). |
| 5 | **Studio playtest permission** | AGENTS.md (2026-10-27 owner rule): no Studio play mode or unattended testing without explicit permission for that task. **Ask once, in one sentence**, for permission to run play-mode tests through MCP. If granted, run `docs/GAME1_PRERELEASE_TEST.md` sections A–F yourself and capture errors and screenshots. | Yes or no. |
| 6 | Owner's own hands-on playtest | Prepare the build and a short what-to-try list (pre-release guide section B3 covers batch D). | About 15–45 minutes of play: the required release-candidate playtest. |
| 7 | Approvals (only the owner) | Have the exact commands ready. | Go-live of purchases (`roblox_cloud.py go-live --owner-approved --apply`), the name "Lasso a Spark ⚡" (`store --apply --set-name`), experience settings (Max Players 6, genre, maturity questionnaire), and **public release**. The agent never publishes or flips visibility. |
| 8 | Optional | — | Roblox ID verification raises audio uploads from 10 to 100 a month (account action). |

Never: buy assets, publish, enable monetization, or take account actions without explicit approval. No paid random rewards. Do not kill unrelated processes (Studio, games, GPU apps). See AGENTS.md "Mandatory operating correction".

## 4. Self-service work while waiting (in priority order)

1. **Set up locally:** pull the branch. Luau tools are gitignored (`.tools/`); download Luau 0.7xx for Windows from `github.com/luau-lang/luau/releases` into `.tools/luau/` (`luau.exe`, `luau-analyze.exe`, `luau-compile.exe`), then run `python tools/run_checks.py` and confirm 115/115 on Windows. Record any Windows-only failure honestly.
2. Open Cloud §3 items 1–3 (browser-driven, as above).
3. Studio connection and install (§3 item 4). Then ask for play-mode permission (§3 item 5).
4. Implement the Claude Design prompt the moment it arrives (§2). It has priority over everything except unblocking the owner's steps.
5. Known gaps (from the release checklist): Canyon and Aurora species use fallback behaviours (`Herd.FALLBACK`); thumbnails are renders, not real captures; audio is mostly placeholders until uploads.

## 5. Useful commands

```bash
python tools/run_checks.py
```

```bash
python tests/test_spark_headless.py --scenario ScenarioU_Interaction
```

```bash
python tools/build_studio_install.py
```

```bash
python tools/roblox_cloud.py status
```

Studio test kit (Studio only; live servers refuse it): F4 spawns a Legendary/Mythic/Secret, F6 gives cash for the next goal, F7 cycles storms.

## 6. Commit conventions

Small, recoverable commits on `claude/meadow-stage1-checkpoint1`. Update `docs/GAME1_PROGRESS.md` and the decisions log. Never fabricate test results; state what ran where (offline, Studio, live). No model names in commits. No PRs unless asked.
