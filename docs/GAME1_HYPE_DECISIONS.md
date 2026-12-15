# Hype release ("Lasso a Spark") — decisions log

Plan and roadmap: [GAME1_HYPE_PLAN.md](GAME1_HYPE_PLAN.md). Each entry gives the decision, the reason and how it was verified. Everything is offline evidence (fake engine, pure specs); nothing has been run in Studio.

## H1: pen, idle income and traits

**H-01 Catches become pets that earn.** Banked Sparks go into the player's pen. The pen keeps the best automatically; overflow and weaker Sparks are sold for 20 s of their income. Cash accrues per second on the server, plus offline income (100 % for up to 2 h). Reason: the top idle/collect games hook younger players with a visible, growing earner; our loop skill stays the way you fill it.
- *Offline:* `SparkTycoon.spec` (297 assertions); ScenarioP (25 checks: plot, plaza, deposit, income attribute, idle accrual, gift once, code once, junk payloads, slots, rebirth refused, offline income).

**H-02 Earned, transparent randomness.** Every Spark rolls rarity (7 tiers), size (5) and mutation (3) on the server at spawn. Odds are fixed tables in `Traits.luau` and will be shown in-game. No paid luck of any kind.

**H-03 Rarity makes Sparks wary, not uncatchable.** First pass gave rare Sparks up to +25 % flee speed. The 2-bot soak then had a round with 71 loop attempts and 1–2 catches: some rare Sparks outran a steady loop for a whole round. Now only Epic and rarer flee faster, +4 % to +12 %.
- *Offline:* ScenarioE soak passes 10/10 rounds across repeated runs (previously failed round 7 in about half the runs).

**H-04 New players spawn by their starters; returning players at their pen.** The Pen Plaza is ~60 studs from the starter trio. Spawning a first-time player there would delay the first catch, so the plaza spawn applies only once something has been banked.
- *Offline:* ScenarioB keeps its spawn and first-catch checks; ScenarioP checks the plot spawn.

**H-05 Economy pacing from a Monte Carlo model.** `tools/economy_sim.py` (200 seeded players, 18 catches per 2-min round). The first costs let a bot rebirth after one round plus gift and code, so costs were raised. Medians now: zone 2 at ~10 min, zone 3 at ~38 min, rebirth 1 at ~56 min, rebirth 2 at ~1.7 h.

**H-06 HerdNet v3.** Entries carry a traits byte (13 bytes, 68 entries per packet) so clients draw size, mutation tint, rarity tag and glow. Profile v4 adds the tycoon block; older saves migrate.

### Known gaps
- Trait rolls differ between some headless runs (two seed variants observed); the soak passes on both. Source of the nondeterminism not yet isolated.
- PenView and TycoonUi have no pure spec; they are exercised by ScenarioG client boot only.

## H2: monetization (disabled until the owner creates products)

**H-07 Ship disabled.** All IDs live in a generated `MonetizationIds.luau` and ship as 0. While every ID is 0 the SHOP button is hidden, `ProcessReceipt` is not bound and the server refuses every pass and product. The owner fills one JSON file and runs `tools/set_monetization_ids.py`, which refuses unknown keys, non-integers and duplicate IDs.
- *Offline:* `test_set_monetization_ids.py` (5 tests, including "the committed file equals the all-zero render"); `SparkShop.spec` checks every shipped ID is 0.

**H-08 Mega Lasso gives carry instead of ribbon lifetime.** Ribbon lifetime is one server-wide loop setting that validates every claim, so a per-player lifetime would weaken claim validation. Mega Lasso is now +2 carry, +1 snap reach and a golden lasso. All four passes are fixed, stated bonuses (`Shop.EFFECTS`).

**H-09 Receipts are idempotent and saved before acknowledging.** The PurchaseId is recorded in the profile, the profile is saved, and only then is `PurchaseGranted` returned. A failed save returns `NotProcessedYet`; the platform's retry finds the recorded id and only re-saves, so the reward is paid exactly once. Unknown products, absent players and malformed receipts return `NotProcessedYet`. A receipt with a non-`Open` status is acknowledged without a grant.
- *Offline:* ScenarioQ (31 checks): pass loading, verified pass purchase (the prompt event alone grants nothing), duplicate receipt, unknown product, absent player, failed save then retry paying once, receipts persisted, client shop panel with 3 prices + 1 owned + 4 products.
- *Not verified:* the real purchase flow, regional prices and the current receipt API (container cannot reach Creator Hub; listed in [GAME1_OWNER_TASKS.md](GAME1_OWNER_TASKS.md)).

**H-10 Never sell nothing.** Cash products show the exact cash they will pay right now (computed on the server). "Unlock Next Zone" pays 100 minutes of income if every zone is already open. The shop says purchases are optional.

**H-11 Cash analytics.** Cash events were logged as "Glow" in H1. `Services.economy` now takes a currency and transaction type: pen income, gifts, codes and sells log "Cash"; slot, zone and rebirth spends log Cash sinks; products log Cash sources with transaction type IAP.

## H3: zones, storms, leaderstats, odds

**H-12 Canyon and Aurora are live, cash-unlocked zones.** Both arenas are now built from their arena data (they were stubs). Travel is gated by the cash zone (`tycoon.zone`), not by banked count. Travel asked for mid-round is queued for the next round, so a round's score stays in one arena. A rebirth resets zones and sends the player home to the Meadow at the round's end. Zone species earn ×25 and ×600 (`Traits.ZONE_MULT`).
- World budget: 1,414 parts in the workspace with all three zones (budget check < 4,000 world parts in ScenarioA).

**H-13 Behaviour fallbacks for the 8 new species.** Their bespoke behaviours (anchor, cutter, burrower, leader, floater, blinker, charger, wild runner) aren't built yet. `Herd.behaviorOf` maps each to the closest existing wild behaviour (clump or hopper). Route habitats (Canyon's "the_run") spawn at the route's first point. Bloom Burst outside the Meadow spawns that zone's species. **Superseded 2026-12-14/15:** all eight bespoke behaviours are built (Herd.luau, Habitat.luau kits) and wired into Main: Shelf Sunshell tucks and slides when dashed, Prism Prickle's spines cut ribbons, Zip Tail laps THE RUN and rests at glowing stones, Dune Fin burrows between glowing mounds, Crownlet courts follow a leader (catch the leader: the court freezes; catch only followers: the leader bolts), Ribbubble puffs and floats downwind, Starwhirl orbits its spire and blinks out of near-closed rings, and Antlume rears, charges (cutting ribbons) and stands winded for the next wrap. Each has a client telegraph (pose codes, glowing features, charge and blink lines, float shadow, leader crown). The fallbacks stay only as a safety net (`Herd.FALLBACK`) for a habitat missing its kit.
- *Known gap:* bespoke Canyon/Aurora behaviours are later polish; the fallbacks are playable, not distinctive.

**H-14 Spark Storms on a fixed, free schedule.** `Storm.luau` is pure and clock-based, so every server agrees without messaging:
- **Spark Storm:** the first 60 s of every 15 minutes. Rare-and-up odds ×2.5, plus 4 storm-rolled Sparks per occupied zone.
- **Mega Storm:** Saturday 18:00–18:15 UTC (10:00 Pacific standard time). Odds ×5, income ×3, 6 extra Sparks, the first a guaranteed big Mythic.

The HUD shows a countdown to the next storm. Storm Sparks expire 10 s after the storm. There is no paid trigger. Reason: appointment play is the strongest return driver in the researched genre, and a fixed schedule is honest and cheap.
- *Offline:* `SparkStorm.spec` (79 assertions: weekday maths, 96 storms a day, mega precedence, warnings); ScenarioR (20 checks: zone refusal, $500K unlock, queued travel, Canyon herd, Mega Storm ×3 income, Mythic spawn, storm end, rebirth sends home, leaderstats).
- The soaks pass repeatedly with storms active (E 52 checks; L 112 checks).

**H-15 leaderstats.** The player list shows Rebirths (sort key) and abbreviated Cash, as genre players expect. These are display-only; the profile stays authoritative.

**H-16 Odds panel.** PEN → SEE ODDS shows every rarity at normal, storm and mega-storm odds, plus size and colour odds and their cash multipliers, from the same `Traits.odds` tables the server rolls with. The panel says odds never change with purchases.

## H4: first-minute clarity, mobile layout, juice

**H-17 The money HUD waits for the first bank.** A brand-new player sees only the catch loop. The cash counter, storm timer and side buttons appear once the first Sparks reach the pen, with a one-line pop ("Your pen is earning cash!"). Returning players see them at once. Reason: the 10 s / 20 s hook targets in AGENTS.md; six buttons and a $0 counter compete with the first catch.
- *Offline:* ScenarioG checks the HUD is hidden before the first bank and visible after.

**H-18 Responsive money HUD.** `MoneyLayout.compute` puts the counter and a 6-button column under the parade bar on desktop and tablet, and a compact 2×3 grid on phones (height < 520). The first layout overlapped the tablet thumbstick and ran off a 354 px-tall phone screen. The storm banner moved below the toast line.
- *Offline:* `SparkMoneyLayout.spec` (116 assertions) checks all three reference viewports: on screen, no overlap with HUD v2 elements or reserved thumbstick/jump areas, touch targets ≥ 30 px (phone) / 44 px.

**H-19 Rarity reveal.** Banking a Rare-or-better Spark shows a short centre card: rarity, species, $/s, with a sting (Legendary and up holds longer). One card at a time, no flashing, no scale pop in reduced motion. The bank pop also says when weaker Sparks were sold and for how much.

**H-20 Studio TestKit.** In Studio only, F6 adds the next goal's cost in cash and F7 cycles storm, mega storm and off, so the owner can test zones, rebirth and storms in minutes. Live servers refuse the action (tested in scenario S). No effect on players.

**H-21 Store setup by Open Cloud, nothing on sale until approval.** Passes and products are created with `isForSale=false` and the game keeps their IDs at 0 until `go-live --owner-approved`, which flips them on sale and writes the IDs in one step. Store art is rendered from the same part data the game builds creatures from, and is labelled as illustration until real captures exist.

**H-22 Receipts wait for the save.** Roblox calls `ProcessReceipt` when a buyer joins and does not retry `NotProcessedYet` until the next purchase or rejoin, so the handler yields (up to 120 s, while the buyer is in the server) for the profile to load.

## C: creature desirability

**H-23 Rarity is visible as light and behaviour.** Each rarity adds effects (Collection.TIERS) within a 20-part budget, and Legendary+ pose, hover and carry a sky beacon. Labels and recolours alone did not make a Legendary feel special.

**H-24 Buddies instead of trading.** Owning a great Spark changes how you play (12 capped powers). No trading or stealing, so nothing can be taken from a child and there is no grey-market value.

**H-25 Sparkdex rewards are permanent and stated.** Milestones give fixed % bonuses, Buddy slots and titles. No paid shortcuts.

**H-26 Announcements are rate-limited.** Zone 15 s, server 20 s, so a lucky streak never floods the screen.


## D: catch challenge, interaction, clarity, trails (2026-12-08)

**H-27 Sparks fight back, scaled by rarity.** The owner caught nearly the whole map with 1–2 misses. Wild Sparks now notice you from 1.3× farther (+7 % per rarity step), edge away before that range, and Rare+ dart sideways at seeded, unpredictable intervals. Rare+ break out of a held ring after 0.9–2.2 s. Starter and Daily Stampede Sparks are unchanged, so the first minute stays easy.
- *Offline:* SparkHerd spec (+17 checks); all 21 headless scenarios still pass with scripted bots.

**H-28 Static zap.** Crowding an Uncommon+ that is running from you zaps you: 55 % speed for 1.2 s. Each Spark zaps once per 5 s and you're immune for 2.5 s after, so it's a nudge, not a stun-lock. Starters and trials never zap.

**H-29 Bumps need a dash and reward timing.** Dashing into another player knocks them about 9 studs and cuts their ribbon. They get +1 dash so they can answer. If they dash within 0.35 s it's a clash: both bounce and nobody loses anything. Limits: 3 s immunity, an 8 s per-pair cooldown, exempt until you've banked 3 times, off in the Daily Stampede, and an opt-out setting. Nothing is ever stolen.
- *Offline:* ScenarioU covers hit, clash, immunity, opt-out, the new-player exemption and the zap slow/restore.

**H-30 Lucky Lasso.** Each kept catch has a 2 % chance (+1.5 % per unlucky catch, +10 % when you're trailing, capped at 25 %) to upgrade one rarity step, up to Legendary. It resets on any Rare+ catch. Earned in play, never sold, never shown as purchasable odds.

**H-31 Income explains itself.** "+$X/s from N Sparks ›" opens PEN, a first-time pointer explains offline earnings, "+$X/s from new Sparks" appears after each bank, and PEN lists each Spark's $/s. Fonts moved to BuilderSans. The smeared text came from a UIStroke on buttons applying to the text (now Border mode).

**H-32 Trails: 56 trails, 12 designs, 5 tiers.** Earned via rank (16), glow (21), achievements (8) and Sparkdex milestones (5, granted on completion). One optional guaranteed **Neon Trail Pack** pass (6 trails, listed by name, 149 R$ intended) is hidden until the owner creates it. No crates, no random paid trails. Particle accents are capped at 14/s and nothing flashes.

**H-33 Claude Design creatures in primitive mode.** The merged Claude Design showroom (`docs/design/CLAUDE_DESIGN_HANDOFF.md`) is the creature art for all 12 species × 7 rarities. `tools/gen_spark_art.py` bakes the spec's **primitive** geometry, with its final rotations, eyes and the merged Studio fixes, into `Design/CreatureArt.luau`. `SparkArt.plan` (pure) and `SparkArt.build` replace the legacy parts in `CreatureKit`. The legacy `Design.Models` parts remain only as a fallback. Why primitive: the handoff measured detailed mode at up to 90 real parts per Spark (3,600 across 84 variants) against 32 for primitive. Crowds stay primitive until real meshes and mobile benchmarks exist. The cost: Cubloom's star flower, Crownlet's points, Bunvolt's bolt ears and Starwhirl's blades read as plates and rods, not their board outlines. That is an art step (meshes), already in the release checklist.
- **Effects split:** static ornaments (scarf, crest, armour, plume, gems, element parts, Secret void edges) are design parts welded to the root. The animated aura, halo beads, wings and orbs stay in RarityFx, which keeps distance LOD, lite pens, reduced motion and the 20-part budget. RarityFx now takes the design's sizes and positions for them. The spec's baked hover lift is removed because CreatureView already lifts by `Hover`.
- **Scale:** `SparkArt.ART_SCALE = 0.75` keeps the herd at its previous on-screen size (median old/new height ratio). Species ids, saves, traits, the economy and the server are unchanged. The Silhouette map now covers all 12 species, so Canyon and Aurora get their own gaits instead of the orb hop.
- *Offline:* `tests/SparkArt.spec.luau` covers 1,260 variants (species × rarity × size × mutation): budgets, Body/Pupil contract, no baked hover, orthonormal rotations, and effect dimensions where the tier draws effects. ScenarioG checks that every herd model in the fake engine is design-built and within 1 + 12 + 20 parts. **Not yet seen in Studio.**

## E: zone events, teaming up and competition (2026-12-14, offline)

The owner asked for areas, teaming up, competition and events, finished from start to finish. Every zone now has its own event, every zone has a co-op Legend, and every zone hosts a competitive hourly contest. All three are optional and never block solo progress. Switches: `Config.ZoneEvents` (`geysers`, `starfall`, `legends`, `firstSpark`). Pure rules: `ZoneEvents.luau` and `Legends.luau`. None of this has run in Studio yet.

**H-34 The First Spark (competition).** Once an hour per zone, at UTC :00 (Meadow), :20 (Canyon) and :40 (Aurora), the same on every server, a white-gold Spark rests on five glints in turn. It rests 2.6 s on each (catchable) and streaks 2 s between them (not catchable). A light beam shows up to 60 s ahead and the glints 10 s ahead. The first valid loop round it at a rest lands a ring and sends it on at once. Three rings catch it; loops within 0.15 s of each other go to a photo finish. Each ring is worth 40 round points.
- The catcher is crowned. Their rewards are 5 minutes of their income as cash (at least $1,000), 150 round points and the **Sparkbearer** aura: a framed name tag and soft white-gold motes, seen by everyone, for an hour or until the next First Spark in that zone.
- Everyone else who rang it gets an **assist**: 2 minutes of income (at least $400), 90 points and +1 Ember.
- One crown per zone per UTC day. A player who already holds today's crown in that zone is passed over: the next ringer is crowned and they take the assist.
- Earned looks: the Sparkbearer title at 1 crown, the Firstlight trail at 3 crowns (any zones), the Emberlight trail at 4 Embers. They are derived from the saved counters, never sold.
- The course starts only while the zone's round is between 5 s and 80 s and at most 50 s after the mark; otherwise that hour is skipped (no hopping between zones to farm it). The golden finale is skipped during a course, so there are never two gold targets.
- Why: appointment play brings players back (like the storms), and a race for one Spark is the purest competitive moment that still works solo. A player alone simply wins it.
- *Offline:* `SparkZoneEvents.spec` (marks, start windows, course phases, photo finish, crown with the daily cap, rewards and sanitize); ScenarioV (two players: beam, glints, A rings twice and B once, A crowned, B assisted, aura, cash, announcement; then a second course where A is passed over and B is crowned).

**H-35 Legends (teaming up).** Every 4th round in each zone, plus a player's third round if they have never met one, the zone's Legend walks its route for 40 s from t = 68 s, announced at t = 58 s. A loop round its whole body is a **wrap**, and wraps are shared. When the last wrap lands, everyone who wrapped it gets an album stamp, a Legend Token, round points for their share of the wraps (at least half the Legend's value) and the Legend in their pen at Legendary rarity.
- Grandbloom (Meadow, needs 4): grazes the legend walk at 4 studs/s, +2 per wrap; each wrap shakes 3 Pips loose.
- Thunderhoof (Canyon, needs 3): leads 8 Zip Tails round THE RUN at 28 studs/s and slows to 22 for 2 s after each wrap.
- Borealynx (Aurora, needs 3): glides between three lake markers, rests 3 s on each, and blinks to the next marker when wrapped.
- Pen income: Grandbloom $320/s, Thunderhoof $13,000/s, Borealynx $408,000/s, so a Legend out-earns that zone's best native Legendary. Three Tokens of one Legend unlock its trail (Petal Parade, Thunder Run, Boreal Veil). The Legend Tamer title needs all three.
- **Solo-completable:** a player alone in the zone needs one wrap fewer (minimum 2). The number is fixed when the Legend is announced. A scripted bot landed only 2 of the Thunderhoof's 3 wraps alone in 40 s, which is why this rule exists.
- *Offline:* ScenarioV covers two players sharing a Grandbloom catch (4 wraps, both pens, tokens, Pips) and one player alone catching the Thunderhoof (2 wraps, Zip Tail stampede, slow reaction) and the Borealynx (2 wraps, blink reaction). It also checks Legend Tamer. *Not verified:* whether a human can make the Thunderhoof ambush in time. Tune its speed in Studio if not.

**H-36 Each zone's own event.**
- **Fizz Canyon, Fizz Geysers:** from t = 30 s, three geysers 4 s apart. Each shows a 3 s ring, then erupts. Sparks within 9 studs are tossed 10 studs and dazed for 3 s, and players standing on it are launched 34 studs up.
- **Aurora Arcade, Starfall:** from t = 30 s, six stars 2.5 s apart, each with a 2 s ring. Sparks within 8 studs are dazed for 3 s, and players within 6 studs are nudged outward.
- Dazed Sparks are easy to loop, so the event rewards reading the telegraph. Events never take anything from a player.
- The design's crater "pinch wall" for the starfall is visual only for now.
- *Offline:* ScenarioV (toast, 3 telegraphs and 3 eruptions at the right spacing, the launch; 6 telegraphs and 6 impacts).

**H-37 Events use the zone's own Sparks.** The golden finale and the stampede runs pick from the zone's species. Canyon and Aurora events no longer bring Meadow Pips. *Offline:* ScenarioV saw 14 Canyon runners, 0 Meadow species.

**H-38 Standing still is not a gap in your path.** Found by ScenarioV, and pre-existing: standing still moved the last path sample's time forward, which opened a hole behind it. So walking, pausing 1–4 s (say, waiting at a glint), then looping was rejected as "path-gap". Standing now adds a keep-alive sample every 0.5 s. *Offline:* a new `SparkLoopService.spec` case fails on the old code and passes now.

**H-39 Arrival and catch announcements have separate rate limits.** They shared one 15 s per-zone limit, so catching a Legendary within 15 s of its arrival banner was never announced. *Offline:* ScenarioT.

**H-40 Studio test keys F2 and F3.** In Studio only, F2 starts a First Spark course in your zone now and F3 calls your zone's Legend now. Live servers refuse both, like F4, F6 and F7.

**H-41 Legend art is a stand-in.** The three Legends use hand-built primitive models (`LegendArt.luau`, 13–14 parts each, about 9 studs tall in the wild and a third of that in pens), with a glow, a light and a "LOOP ITS WHOLE BODY" tag in the wild. Claude Design has not drawn them yet; their art is an open art task.
