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
