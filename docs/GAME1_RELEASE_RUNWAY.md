# Release runway: what stands between the build and a public launch

Updated 2026-12-18 after the owner's first hands-on test. The owner and the agent agree: no public launch yet. This page lists each remaining gap, what is already prepared, and the single next step. "Agent" means work Claude does offline or in an approved Studio session. "Owner" means steps only the owner can take.

| # | Gap | Status | Next step | Who |
| --- | --- | --- | --- | --- |
| 1 | Camera too far, no tilt | **Fixed offline** (`0837176`): turn + tilt −25..80°, zoom 10–60, saved view | Feel it in Studio | Owner (next test) |
| 2 | Not enough risk | **Built offline**: a pit per arena (a fall spills your parade, you respawn at a checkpoint), moving obstacles, stampede trample, a crumbling crossing, the Daredevil Spark | Owner judges look, fairness and fun in Studio | Owner |
| 3 | Something missing for immersion | Ideas ranked in [GAME1_RISK_AND_IMMERSION.md](GAME1_RISK_AND_IMMERSION.md) §3. Creature personality **built offline** (§2b) | Owner picks which ideas to build next (suggested: sound, then a bigger Stampede) | Owner |
| 4 | **No sound** (asset IDs blank, SS-05) | 27 original WAVs generated and verified; `tools/roblox_cloud.py audio --apply --limit 10` uploads them in priority order | Owner grants Studio's MCP permissions (about 1 minute, [GAME1_OWNER_TASKS.md](GAME1_OWNER_TASKS.md) §1); agent uploads in an approved Studio session. Roblox allows 10 uploads a month without ID verification, 100 with it | Owner → Agent |
| 5 | Purchases not created | 5 passes and 4 products specified; `roblox_cloud.py monetization --apply` creates them not for sale | Same permissions as #4; go-live only after a separate owner approval and a test purchase | Owner → Agent |
| 6 | Never played with 2–4 real players | Fake-engine 4-player soak passes; a partial 2-client run in October | 2-player Studio run (Test → Clients and Servers) with the owner; then a private friends test | Owner + Agent |
| 7 | Never played on a phone | Touch layout and controls built (SS-08); camera pinch/drag added | Studio device emulator in an approved session; a real phone in the private friends test | Agent → Owner |
| 8 | Saves never tested on a live server | Persistence passes 17 offline tests; Studio uses isolated memory | Publish to a **private** test place, then join, bank, leave and rejoin | Owner publishes privately; agent checks |
| 9 | Store images are illustrations | Icon, 4 thumbnails and storyboard in `release/art`; trailer beats in [GAME1_STORE_KIT.md](GAME1_STORE_KIT.md) | Agent captures real screenshots in an approved Studio session after #2 lands | Agent |
| 10 | Roblox publishing rules | — | Owner: ID verification, or a real-money Roblox purchase since 2025-01-01, is required to publish publicly. Also the Content Maturity questionnaire (draft answers below). Check the current rules on Creator Hub | Owner |
| 11 | Experience settings | — | Max Players 6, genre, private servers (Creator Hub) | Owner |

## Suggested order
1. Agent: finish #2 and #3 offline (no PC load beyond low-priority tests).
2. **One approved Studio session, about 25 minutes:**
   - install the new build and read it back (2 min);
   - a supervised solo check of the camera, pits, obstacles and the stampede in all three arenas (10 min);
   - device-emulator check of phone controls (5 min);
   - capture real screenshots for the store (5 min);
   - save, close and clean up.
   If the MCP permissions (#4/#5) are granted by then, the same session uploads the first 10 audio files and creates the store items not for sale.
3. Owner plays the new build. Then a 2-player run together (#6).
4. Owner publishes to a private test place for saves (#8), the phone (#7) and a friends test.
5. Fixes from that, then the owner decides on public launch (#10, #11) and, separately, on purchases going live.

## Draft answers for the Content Maturity questionnaire (owner to confirm)
These are suggestions based on what is in the game today. Answer on Creator Hub using its current wording, and re-check if features change.
- **Violence.** None or minimal: no weapons, no damage or health loss. Players can dash-bump each other (it can be turned off in Settings) and get knocked back by obstacles. Creatures are caught with a ribbon loop and kept in a pen, unharmed.
- **Blood, gore, fear, horror.** None. Falling into a pit fades out and respawns you at a checkpoint.
- **Crude humour, strong language, romance, alcohol and drugs.** None in game content.
- **Gambling.** None. **Paid random items: none.** Every pass and product is a guaranteed, listed item. Random rarities are earned in play only.
- **Social.** Standard Roblox chat; no game-specific chat, voice or user-generated content.
