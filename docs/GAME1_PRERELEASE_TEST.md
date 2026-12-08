# Pre-release test (owner, about 45 minutes)

Build: the installer from `python tools/build_studio_install.py` on branch `claude/meadow-stage1-checkpoint1`. Nothing here has been run in Studio by the agent; this test is the first engine run of the hype release.

**Studio test kit:** F6 gives the cash for your next goal. F7 cycles a forced storm → mega storm → off. F4 spawns a Legendary → Mythic → Secret Spark ahead of you. F8 shows the overlay with the build ID. The F-key shortcuts work in Studio only; live servers refuse them.

Mark each step ✅ / ❌ and write one line on anything that felt wrong. A screenshot beats a description.

## A. First minute (new player) — 5 min

Reset your test profile first (new Studio session; Studio saves are isolated).

1. Within 10 s of spawning you know to run a circle around the Sparks next to you.
2. Your first catch happens within 20 s.
3. Bank through the gate. The cash counter and the side buttons appear only now, with "Your pen is earning cash!".
4. The HUD never covers the timer, the parade bar or (on a phone) the thumbstick.

## B. Pen and money — 8 min

5. Open PEN: your Sparks are listed; the count and $/s look right.
6. Walk south to the Pen Plaza: your Sparks stand in your plot, your name and income on the sign.
7. Let cash tick for 30 s; it rises smoothly, no jumps backwards.
8. PEN → SEE ODDS: the table is readable.
9. Catch a Rare or better (use F7 to force a storm): the reveal card appears and goes away by itself.
10. GIFT: claim it once; a second claim is refused.
11. CODES: LASSO works once.

## B2. Creatures and Buddies — 8 min

11a. Press F4: "A Legendary … appeared" line, a light pillar, and the Spark has a bead halo, light wings and a beacon. Within a few seconds it stops and rears up (show-off pose). Catch it: "lassoed a Legendary" line.
11b. F4 again (Mythic: hovers, motes orbit) and again (Secret: dark body, neon edges). Do they look clearly better than an Epic? Is anything too bright or cluttered?
11c. Bank them: the reveal card says NEW! and names the Buddy power.
11d. PEN → OPEN DEX: tick count, milestones, the grid. MAKE BUDDY on a Spark: it floats beside you. Try a second species: refused with a hint (1 slot).
11e. Rejoin: the Buddy is still there.

## B3. Catch challenge, bumps, luck, trails — 10 min

12a. Walk straight at a Common: it edges away before you're close. A Rare+ darts sideways unpredictably once it runs. Does catching still feel fair? (Target: you miss some, but never feel cheated.)
12b. Ring a Rare+ and hold it: after ~1–2 s it bursts out. Close fast and it's caught. Push into a running Uncommon+: "ZAP! Slowed" for about a second.
12c. After the first bank, a box points at the cash counter and explains it. The counter reads "+$X/s from N Sparks ›". Tap it: PEN opens with each Spark's $/s. Banking more shows "+$X/s from new Sparks".
12d. Is the HUD text crisp now (BuilderSans, no smeared outline)? Check on a phone in the emulator too.
12e. 2-player local server, once each player has banked 3 times: dash into the other player. They slide away, their ribbon cuts, and they get "+1 dash". Dash into each other at the same moment: "CLASH!" and nobody loses. Turn off "Player bumps" in Settings: you can't be bumped.
12f. Over a few rounds you should see "LUCKY LASSO!" upgrades now and then, more often if you're trailing.
12g. Menu → Style → Trails: rank, glow, achievement and Sparkdex groups. Equip a Flame, a Twin Jet and a Pixel Dash: each looks different, and none of them flash.

## C. Zones and rebirth — 8 min

12. F6, then ZONES → UNLOCK Fizz Canyon → TRAVEL. If a round is running, you travel when it ends.
13. Canyon: every Spark is visible (Sunshell, Zip Tail, Prism Prickle, Dune Fin have new models) and moves (simpler behaviours for now; note any that look broken or stuck).
14. F6 twice more, unlock Aurora Arcade, travel, look around.
15. F6 until REBIRTH has a badge; rebirth. Cash and zones reset, the pen stays, and you head home at the round's end.

## D. Storms — 5 min

16. F7: "SPARK STORM!" banner, horn, extra Sparks appear. The timer reads ⚡ STORM.
17. F7 again: MEGA STORM, income ×3 in the counter, a Mythic appears somewhere in your zone.
18. F7 again: storm off. The HUD shows the next storm countdown.

## E. Shop (only after you approve go-live; otherwise skip) — 8 min

19. SHOP appears only after `tools/roblox_cloud.py go-live --owner-approved --apply` puts the items on sale and writes their IDs, and the build is reinstalled.
20. In a **published private test place**, buy a Cash Pouch: cash arrives once, the shop line says the exact amount beforehand.
21. Buy a pass: the effect applies without rejoining (VIP: crown tag, rainbow lasso, +6 slots).

## F. Friends and devices — 10 min

22. Start a 2-player local server (Test → Clients and Servers): both get separate plots; a friend bonus needs real friends, so expect none in Studio.
23. Device emulator, a phone in landscape: the money buttons form a 2×3 grid above the thumbstick; panels fit.
24. Reduced motion in Settings: the reveal card and the pens stop bouncing.

## G. Verdict — 1 min

- Would a 10-year-old keep playing after 5 minutes? Why or why not?
- One thing to fix before launch.
