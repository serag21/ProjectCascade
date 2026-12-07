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
