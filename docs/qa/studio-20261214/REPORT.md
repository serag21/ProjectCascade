# Studio session, 2026-12-14 (local PC, owner-approved)

First live Studio run of the hype build and the Claude Design creatures. The owner
approved Edit-mode screenshots and an attended play test for this session only.
Unattended and scheduled Studio testing stay disabled.

## Environment

- Windows 11 Pro 10.0.26300, Roblox Studio (installed build), place 127090454461830 (Team Create).
- Studio MCP reached through `tools/studio_mcp.py` (stdio to `%LOCALAPPDATA%\Roblox\mcp.bat`).
- Studio pid 35060, studio_id `424e1767-0679-4947-9cf7-48803fa47c11`, launched minimized
  at 19:53 local after CPU settled under 75% (RAM free 24.0 GB). It closed normally (save, `close_place`,
  CloseMainWindow) at about 20:45. Nothing was force-killed; the two StudioMCP helper
  processes that predate this session were left alone.

## What ran

| Step | Result |
| --- | --- |
| MCP permissions | `game-pass:write`, `developer-product:write`, `universe.place:write`, `legacy-universe:manage` turned on and saved in Assistant Settings > MCP Permissions. **The upload folder was not added**: the folder dialog guard refused navigation to `C:\Users`, so that click stays with the owner. |
| Install build `20adf0dddbd4-1a454a659152` | 66 scripts written in Edit mode and verified by SHA256 of `.Source`. The 1.1 MB installer exceeds one `execute_luau` call, so it was staged in 9 chunks through `_G` and installed in a final call. |
| Edit-mode creature lineup | All 84 variants (12 species x 7 rarities) built with the design art. Contact sheet: `edit-lineup-all-species.jpg`. Removed afterwards (`workspace.ArtCheck` nil). |
| Play test | 20:30:28 to 20:35:21 local, under `tools/studio_play_watchdog.py` (15 min deadline). Console: no errors; "Staged build booted; 3 arenas + Trial Grounds, 54 moving Sparks". HUD, timer, dash diamonds and 13 design-art models on the client. |
| Watchdog stop | Stop file at 04:35:19Z, `start_stop_play` stop sent, Edit mode verified on the first poll (`watchdog.jsonl`). First live proof of the watchdog's stop path. |
| Save | Place saved as version 40 after removing the lineup and checking that no scratch terrain was left. |

Pre-release test steps A-D beyond boot (first catch, pen, F4/F6/F7 kit, zones, storms) were
**not** exercised. The two-player test (F) and the shop (E) were skipped as planned.

## Findings

1. **Sparks sunk into the ground (fixed offline, needs a live check).**
   - The server places Sparks at `GroundMap.height`, but the visible terrain stood 1.5 to 2.0 studs higher. Raycasts beside three Sparks gave root -0.31 vs ground 1.69, -0.06 vs 1.73 and -0.48 vs 1.51. Only the tops of Pip and Cubloom showed (`play-sunk-pips.jpg`, `play-sunk-cubloom.jpg`).
   - `World.verifyGround` agreed. Every ray in every arena was more than 0.5 stud off: meadow 1359 rays, max 2.47; canyon 1150 rays, max 1.75; aurora 1332 rays, max 1.50.
   - Cause: voxel reads after a scratch carve showed `FillBlock` occupancy matching the map exactly (for example 0.65 for a -1.5 top). The smooth-terrain mesher draws the surface about half a voxel above the fill top.
   - Fix: `GroundMap.TERRAIN_LIFT = 2`. Every fill, including the base slab, is carved that much lower.
   - Tests: ScenarioM checks every per-cell fill top equals surface - lift; a mutation without the lift fails it with worst 2.0.
   - `verifyGround` now prints the signed mean offset, so the next play shows directly whether 2 is right.
2. **Meadow grass rendered pale lavender (fixed offline).**
   - Terrain material colours are global. All three arenas carved with the same Grass, LeafyGrass, Sand and Mud, so the last arena carved (aurora, ground 206,214,250) recoloured the meadow (`play-spawn-view.jpg`).
   - Fix: each arena now has its own four materials:
     - meadow: Grass, LeafyGrass, Sand, Mud
     - canyon: Sandstone, Rock, Salt, Ground
     - aurora: Snow, Slate, Limestone, Basalt
   - Water colour is also global and now follows the meadow only.
   - ScenarioM checks each material is coloured exactly once from its own palette and that each arena carves only its own materials. A mutation with shared Grass fails it.
3. **Blank navy slab beside the spawn (fixed offline).**
   - The meadow records board stands at (-16, 64), next to the spawn at (0, 66), but its text faced north into the arena. New players saw its blank back.
   - The board now has a mirrored back face, updated by the same `World.setRecords` call (ScenarioM checks both faces).
4. **Terrain grass decoration is tall (closed after the follow-up run, no change needed).** The place has animated grass decoration on the Grass material. In the meadow it reaches about Pip's height and adds to the hidden-Spark problem. Canyon and aurora no longer use Grass, so they lose it. Check the meadow after fixes 1 and 2; if Sparks still hide, lower `Terrain.GrassLength` or turn decoration off.
5. **Creature art in Edit mode.**
   - Shapes and the rarity ladder read as in the design renders (`docs/design/qa/renders/`).
   - Edit lighting is dull (ambient 70,70,70), so colours look flatter than with the runtime meadow lighting.
   - Eye glints and cheek blush are absent by design: the handoff's crowd guidance drops BillboardGui details.
   - Known primitive limits: Cubloom's star is a tilted flat plate and Bunvolt's ears are straight rods.

## Follow-up run: fixes verified live (same evening)

The owner approved one more short run. Studio pid 72960 ran from 21:08:39 to 21:11:08 local, minimized. The PC
was at 100% CPU from another session's below-normal-priority video render, with 20 GB RAM free; Studio peaked at 2.7 GB.

- **Build:** `c265a925e0f5-c3e4d00be494` installed in Edit mode; the lift and terrain materials were confirmed in `.Source`.
- **Play test:** 21:09:48 to 21:10:44 under the watchdog (10 minute deadline). The stop was sent and Edit mode verified on the first poll (`watchdog-run2.jsonl`).
- **Console:** no errors.
- **`verifyGround`, before -> after:**

  | Arena | Rays over 0.5 stud | Max deviation | Mean offset |
  | --- | --- | --- | --- |
  | Meadow | 1359/1359 -> 207/1359 | 2.47 -> 1.97 | +0.22 |
  | Canyon | 1150/1150 -> 16/1150 | 1.75 -> 0.97 | +0.01 |
  | Aurora | 1332/1332 -> 0/1332 | 1.50 -> 0.41 | +0.02 |

  The remaining meadow outliers are on its hills and basin edges, where the mesher smooths slopes.
- **Sparks on the client:** 16 design-art Sparks measured. Root minus ground is now -0.25 to +0.15 for walkers (was -1.5 to -2.0). Cubloom on a slope was -0.54. Flutter hovers by design.
- **Visuals:** the meadow is green, the records board reads from the spawn ("DAILY STAMPEDE - TODAY'S TOP 5"), and Pips stand on the grass (`play2-fixed-spawn-view.jpg`). From the gameplay camera the grass decoration does not hide Sparks, so finding 4 is closed with no change.
- **Save:** place version 41 has this build.

## Reproduce

```
python tools/build_studio_install.py
python tools/studio_play_watchdog.py --studio-id ID --place 127090454461830 --pid PID --minutes 15 --log build/watchdog.jsonl --stop-file build/watchdog.stop
python tools/run_checks.py
```

Images were captured with Studio MCP `screen_capture` and downscaled to 1600 px.
