# Start here — Spark Stampede implementation handoff

The two showroom revisions are already merged in `builder/`. Apply no patch. This was prepared outside the game repository so the original Claude Code session can own production implementation on `claude/meadow-stage1-checkpoint1`. The branch was at `07d99b203861` when this package was prepared. Start from its current verified tip and follow its `AGENTS.md` and `docs/HANDOFF_LOCAL_SESSION.md`.

## What to integrate

The merged files combine Claude Design v2’s polygon wedges, bent tubes, rarer markings and composite squash with the Studio fixes to Pip Pop’s scarf, Prism Prickle’s eyes, rarity wings, face accents, signature poses, animation replay and ground auras. Round accents have one implementation using the local depth-tested marks with v2 sizing. Shaped accents such as Bunvolt’s badge and Zip Tail’s stripe use v2 geometry in detailed mode. All three builds use the same creature-spec JSON.

Map the art onto the existing data-driven pipeline and preserve all existing species IDs, save data and gameplay. The branch handoff points to `design/fable/data/`, `CreatureKit`, `RarityFx`, `CreatureView` and the trail catalog. The standalone `Showroom.*.luau` scripts are for review. The original Claude Design package and its add-only patch are included under `reference/` for provenance. Use the merged builder as the source for the port.

The detailed wedge-and-tube assemblies are suitable for inspection. For production crowds use the primitive fallback or an equivalent capped renderer until true meshes and mobile benchmarks are available. The merged builder accepts `{geometry="primitive", details=false, outline=false}`. With that option, all 84 models respect the actual 12 base and 20 effects budgets. Detailed mode respects those counts at the design-record level and reaches **90 real BaseParts** in one variant versus **32** for primitive mode. Across all 84, detailed uses 3,600 real parts versus 1,539 primitive. Proxies, wedge/tube pieces and shaped accents explain the difference. Treat the original v2 part audit as a spec check.

## Evidence and remaining work

- Roblox Studio 0.750 rendered every merged variant in an isolated Edit place with the camera about 40 studs from the grid center. The four `qa/renders/merged-comparison-*.jpg` sheets show board against actual render. Each individual species render is also included. The star flower, lightning ears, pointed crown and sails read more faithfully. The cubical Prickle body/spines, Sunshell’s raised shell discs, blunt pinwheel tips and subtle low-rarity cues still need art polish.
- Studio checked all 84 variants in detailed and primitive modes and all five animation states per detailed model. See `qa/geometry.json` and `qa/animation.json`. The supplied mock also passed, including composite shrink and reset. Luau compilation and the Rojo build passed. Regenerating the 13 spec data modules reproduced the same bytes.
- The merged build’s verification covers Edit renders and animation stepping. A previous supervised solo run covered the pre-merge showroom only. Its timing is included separately and is not a benchmark for the 3,600-part merged display. Reprofile merged animation and visibility on desktop and a representative mobile target before selecting the production detail level.
- Trail and particle references are in `reference/spark_stampede_exports.zip`. Preserve the existing game’s trail catalog and record any asset IDs through the project’s normal pipeline. Exact crystal/gem, shell, and tapered silhouette meshes remain an art step. Follow the existing rules for asset uploads, Studio testing and publishing.

## Run the standalone place

Open `SparkShowroom-Merged.rbxlx` in Studio. For a source rebuild, run `rojo build builder/sparkart.project.json -o SparkShowroom-Merged.rbxlx` with Rojo 7.7.1. The portable mock is `python builder/tools/lua_mock_test.py` and requires `lupa`. Follow the project’s supervisor rules for any automated Play session.
