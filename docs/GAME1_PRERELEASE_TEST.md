# Pre-release test (owner, about 60 minutes)

Build: the installer from `python tools/build_studio_install.py` on branch `claude/meadow-stage1-checkpoint1`. On 2026-12-15 the agent installed build `c6e7723` into the DEV place (saved as place version 42) and ran a short attended solo check: zone events on schedule, the new Canyon and Aurora areas walkable, no console errors (details in `GAME1_PROGRESS.md`). The latest build `10a5236e0c35-1342c41ed603`, with the two fixes made afterwards (the Legend leave message and name-tag anchoring), was installed at 20:37, boot-checked and saved as place version 43, so the place is ready as it is. For a newer build, run `python tools/build_studio_install.py`, then `python tools/studio_stage_install.py --studio-id <id>` in Edit mode. Everything that needs a person playing (feel, readability, fairness, 2–4 players) is first tested here.

**Studio test kit:** F6 gives the cash for your next goal. F7 cycles a forced storm → mega storm → off. F4 spawns a Legendary → Mythic → Secret Spark ahead of you. F3 brings your zone's Legend now (it stays 40 s). F2 starts your zone's First Spark contest now (real rewards and the real once-a-day crown rule). F8 shows the overlay with the build ID. The F-key shortcuts work in Studio only; live servers refuse them.

Mark each step ✅ / ❌ and write one line on anything that felt wrong. A screenshot beats a description.

## A. First minute (new player) — 5 min

Reset your test profile first (new Studio session; Studio saves are isolated).

1. Within 10 s of spawning you know to run a circle around the Sparks next to you.
2. Your first catch happens within 20 s.
3. Bank through the gate. The cash counter and the side buttons appear only now, with "Your pen is earning cash!".
4. The HUD never covers the timer, the parade bar or (on a phone) the thumbstick.

## A2. Camera (new after your 2026-12-18 test) — 3 min

4a. The default view is closer than before (35°, 26 studs). Is it too close, or about right?
4b. Hold the right mouse button and drag up and down: the camera tilts all the way from nearly top-down to eye level, and further to looking up past your shoulder. Left and right still turn.
4c. Scroll the wheel (or press I and O) to zoom from close to far. On a gamepad, R3 cycles close, normal and far. `[` and `]` jump between top-down, chase and eye level.
4d. At a low angle the camera slides along the grass and never goes under the ground.
4e. Settings → RESET CAMERA VIEW restores the default. (Your chosen view is saved to your profile. Studio keeps saves only for one play session, so "it comes back when I rejoin" can only be checked in the private published test place.)

## A3. Risk and creatures (new after your 2026-12-18 test) — 10 min

Follow the "Studio check" lists in [GAME1_RISK_AND_IMMERSION.md](GAME1_RISK_AND_IMMERSION.md):
- §2: the pit in each arena, the moving obstacles, the stampede trample, the Canyon crossing and the Daredevil Spark;
- §2b: creature reactions, emotes, the catch "eep", pen life and Reduced Motion.

For each, the question is: is it readable, fair and fun? Note anything that feels cheap or confusing.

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
    - **The place itself (first look, new 2026-12-15):** banded sandstone cliffs, the raised north shelf and central butte (walk up a ramp), the Arch bridge from the shelf to the butte, Soda Falls on the east edge, geyser vents, cacti. Run up a ramp, across the Arch and back down. Turn the camera to face a cliff: it should slide in front of the rock rather than hide you. Note anything you fall through, get stuck on, or can't see.
13. Canyon: each Spark plays differently. Note any that look broken, stuck or unfair.
    - **Sunshell:** walk up to one and it tucks into its shell (still, catchable). Dash into a tucked one and it slides away, bowling other Sparks.
    - **Zip Tail:** laps the canyon run fast and ignores you. The rest stone ahead glows about a second before it stops there for 1.5 s; ring it while it rests.
    - **Prism Prickle:** skitters in straight lines with sharp turns. With its spines out it cuts your ribbon ("SPINES!" the first time). Every third turn the spines go in for 2 s; loop it then.
    - **Dune Fin:** swims underground between sand mounds, uncatchable. The next mound glows first; it pops up there and basks for 3 s.
14. F6 twice more, unlock Aurora Arcade, travel.
    - **The place itself:** the frozen lake with its shimmering ice, the giant lantern (its flame changes colour with the round phase), the observatory dome, crystal spires, the raised north terrace (walk up the stairs), snowbanks with marquee lights. Check the ice doesn't flicker and the stairs feel smooth.

    Each Spark plays differently here too:
    - **Crownlet:** a court of three in single file. The leader's crown shines brighter gold. Catch the leader and the other two stand confused for 3 s ("The court is CONFUSED"). Catch a follower and the leader bolts.
    - **Ribbubble:** drifts away from you. Dash near it and it puffs up (catchable for a moment), then floats out of reach; a dark shadow on the ground shows where it will come down.
    - **Starwhirl:** circles its crystal spire fast. Loop most of the way round it and it spins up (a short violet line shows where it will blink), then blinks out through the gap, so close fast.
    - **Antlume:** lives on the raised terrace and takes two wraps. After the first ("ANTLUME REARS!") it rears and a red line on the ground shows its charge path; dodge sideways. The charge cuts ribbons. Then loop it while it stands winded. Alone, you should still get the second wrap in.
15. F6 until REBIRTH has a badge; rebirth. Cash and zones reset, the pen stays, and you head home at the round's end. (Do C2 before rebirthing, or unlock the zones again with F6.)

## C2. Zone events, teaming up, competing — 15 min

Steps 15a–15c work alone. Steps 15d–15f need a 2-player local server (Test → Clients and Servers → 2 players).

15a. In Fizz Canyon, about 26 s into a round: "FIZZ GEYSERS!". Three geysers bubble for 3 s, then erupt one after another. Sparks near a geyser are thrown and land together, dazed (easy to ring). Stand on a bubbling geyser and you're launched high, with no damage.
15b. In Aurora Arcade, about 27 s into a round: "AURORA STARFALL!". Six stars land 2.5 s apart, each with a shrinking ring 2 s ahead. Sparks near an impact are dazed for 3 s. You are never hit.
15c. Alone in any zone, press F3: "A LEGEND APPROACHES! … wrap it N times". When it arrives, ring it until it's caught. Alone it needs one wrap fewer than with company. After the catch it is in your pen as a Legendary, and you have 1 of 3 tokens toward that Legend's trail. Without F3 a Legend comes every 4th round, and in a new player's third round. In Aurora, the lake marker the Borealynx rests on (or heads to) glows: wait for it there.
15d. 2 players, F3: both of you ring the same Legend (the toast now says "together"). When the last wrap lands, both of you get it in the pen and a share of the score.
15e. 2 players, F2: "THE FIRST SPARK is coming!", then a beam and glints show where it will rest. It rests on a glint for about 2.6 s, then streaks to the next. Ring it at a rest; three rings catch it. The player with the most rings gets "YOU CAUGHT THE FIRST SPARK! Sparkbearer": a crown bonus, a cash gift, an aura for an hour and the Sparkbearer title. The other player gets "FIRST SPARK ASSIST" and an Ember.
15f. F2 again the same day: nobody wins one zone's crown twice in a UTC day. If today's winner rings most again, the crown goes to the other player (if they landed a ring) and the winner gets the assist. Without F2 the contest runs once an hour per zone (UTC :00 Meadow, :20 Canyon, :40 Aurora).
15g. Was anything confusing about who won, or why your ribbon vanished? Did any event feel unfair to the player who was alone?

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
