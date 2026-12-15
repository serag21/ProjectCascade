# Spark Stampede: art-to-Roblox handoff (for the Claude Code implementation session)

## Context (restated on purpose)
- Game: **Spark Stampede** (Roblox, family-friendly arcade, repo `serag21/ProjectCascade`). Working title "Lasso a Spark".
- An art director pass produced a design board (22 boards) and `creature_spec.json`: 12 species x 7 rarities (84 variants), mutations, sizes, 12 trails x 5 tiers, lasso FX, 3 arenas.
- `SparkArt/` (this package) builds every variant from that spec as primitive parts. Codex ran it in Roblox Studio and compared it with the boards. Codex's local fixes are NOT in this package; they live in the Studio project on Serag's machine.

## Hard rules (do not break)
- <= 12 base parts and <= 20 effect parts per creature. Plates and bent tubes are built from wedge/cylinder pieces under ONE proxy part; the audit counts spec records, so pieces do not count. Real MeshParts will replace them later (< 4k tris Common, < 10k Mythic/Secret, one 1024^2 texture).
- Nothing flashes faster than 3 Hz, no full-screen flashes, gentle glow (players are children).
- Readable on a phone at 40 studs: silhouettes must differ by shape, not only colour.
- Fully original. No lookalikes of existing games, no real brand marks.
- Forward is -Z. Spec positions are already Roblox model-local.

## Already done in this v2 package (tested against a mocked API only, NOT in Studio)
1. `SparkShapes.luau` (new): flat polygon plates become a real outline (ear-clipped triangle fan of thin WedgeParts); bent tubes (`curvePoints` + `taperEndDiameters`) become tapered cylinder chains with ball joints. This targets the five worst departures Codex listed: Cubloom flower (square plate), Prism Prickle spikes, Bunvolt lightning ears (straight rods), Crownlet crown points, Starwhirl blades. Also fixes Pip leaf ears, Dune Fin sails and the straight rods on Mythic elemental accents.
2. `SparkBuilder`: the builder used to silently skip every record flagged `asDecal` / `kind == "Decal"` / `countsAsPart == false`. That is why Uncommon looked like Common (Zip Tail stripe, Bunvolt badge, Cubloom sprinkles, Flutterwink dots, Dune Fin waves, Crownlet pearls, Ribbubble and Starwhirl freckles, Sunshell bands). They are now built as accents (group `accent`, not counted in the budget). Surface dots are drawn 1.7x the design radius.
3. `SparkAnimator`: squash/caught also scales the composite pieces.
4. Mock test passes: audit ok, 84 builds match spec counts, sizes and mutations build, all five animation states run.

## Merge plan (Codex edited the same files locally)
- Codex's list of local fixes: Pip Pop scarf was buried, Prism Prickle eyes inside its flat face, Mythic/Legendary wings nearly invisible or detached, eye glints, cheeks, spot accents, per-species preview pose in the showroom, caught animation size reset, aura kept level while leaning.
- Take Codex's `SparkBuilder.luau`, `SparkAnimator.luau`, `Showroom.server.luau` as the base, then apply `v2_changes.patch` / copy `SparkShapes.luau` on top. Expected conflicts: `makeFromRecord` (decal skip + new composite branch), the build loop (pieces welding, accent counting), `_applySquash`.
- Where Codex added its own "spot accent" code, keep ONE implementation: prefer the new accent branch in `makeFromRecord` unless Codex's looks better in the renders.
- Keep Codex's eye, cheek, wing and scarf placement fixes. If a Codex fix touches a plate or tube, re-check it, because those are now composite pieces.

## Next work, in order
1. Merge as above and run the Showroom in Studio. Compare each species against `board_<species>.png`.
2. Silhouette check at 40 studs (camera pulled back): Cubloom star flower, Prism Prickle spikes, Bunvolt bolt ears, Crownlet crown points, Starwhirl blades must read as their board shapes. Then Pip leaf ears, Dune Fin sails, Mythic elemental accents.
3. Uncommon vs Common must be tellable at a glance on Bunvolt, Cubloom, Zip Tail. If still weak, raise the accent factor (1.7) or add a contrasting rim colour.
4. Wire trails from `Meta` (12 designs x 5 tiers) using `spark_trail_strips.png` / `spark_particle_sprites.png` atlases (white on transparent, tinted by colour). Texture assets still need uploading to Roblox for asset ids.
5. Replace composite pieces with MeshParts once meshes are modelled; `polygon2D`, `curvePoints`, `taperEndDiameters` stay in the spec as the mesh brief.

## Known gaps
- Mutation `rainbow` recolours composite pieces per record; `gold` upgrades Ball parts to Metal only on the proxy-less records.
- Size proportion changes (colossal limbs, tiny eyes) are approximations on top of uniform scaling.
- Not yet run in Studio on this v2: expect small orientation surprises on wedges (math verified numerically against Roblox's wedge shape).
