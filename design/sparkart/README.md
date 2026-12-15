# Spark creature art (Claude Design, merged showroom revision)

Source of the in-game creature look. Read `docs/design/CLAUDE_DESIGN_HANDOFF.md` first.

- `creature_spec.json`: 12 species × 7 rarities, sizes, mutations and trails. **Edit this**, then run `python tools/gen_spark_art.py` to regenerate `game/ReplicatedStorage/Spark/Design/CreatureArt.luau`. `run_checks` fails if that module is stale.
- `builder/`: the standalone showroom builder, kept for review and provenance. The game does not run it. `game/StarterPlayer/StarterPlayerScripts/Spark/SparkArt.luau` reproduces its primitive mode from the generated data.
- `SparkShowroom-Merged.rbxlx`: the review place (all 84 variants). It is local only, because `.gitignore` excludes place files; the copy is also in the owner's ZIP. Open it in Studio to compare. Rebuild with `rojo build builder/sparkart.project.json`, which needs the spec modules from `builder/tools/mk_lua_spec.py`.
- Visual reference: `docs/design/qa/renders/`. Studio part and animation audit: `docs/design/qa/*.json`.
- Not in git: the trail and particle export atlases (`reference/spark_stampede_exports.zip`, 16 MB) in the owner's `SparkStampede-Ready-for-Claude-Code.zip` (`C:\Users\serag\source\repos\SparkShowroom-20261212\`).
