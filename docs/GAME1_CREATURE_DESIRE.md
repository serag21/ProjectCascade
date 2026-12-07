# Creature desirability (phase C)

Goal: the Sparks themselves are a reason to play. Rarity should show in how a Spark looks, moves and behaves, and owning a good one should change how you play, not only how much cash you earn.

## Research, and where we differ

| Game | What players chase | What we take | What we do differently |
|---|---|---|---|
| Steal a Brainrot | Secret tier, mutations with auras and an emoji above the head, stacking multipliers | Rarity readable at a glance from across the map | No stealing or trading; rarity is light, motion and behaviour, not just a label |
| Pet Simulator 99 | Huge/Titanic tiers, Golden/Rainbow/Shiny variants, an index | A collection index with permanent rewards | Every rarity of every species is a goal (84 cells); no paid eggs or random paid rewards |
| Grow a Garden | Server-wide weather and mutation events | Shared moments that make a server talk | Rare arrivals and catches are announced; storms stay free and scheduled |

Our identity: you **lasso** Sparks with skill, and rarity changes what the Spark does (poses, flight, light) and what it does for you as a **Buddy**.

## What was built

**Looks (client, `RarityFx.luau`, budget 20 effect parts, checked by spec)**

| Rarity | Effects |
|---|---|
| Common | plain |
| Uncommon | a few sparkles |
| Rare | sparkles, soft glow, rarity tag |
| Epic | neon accents, pulsing aura disc, more sparkles |
| Legendary | ring of light beads above the head, light wings, sky beacon, show-off pose |
| Mythic | everything above plus orbiting motes, hovers off the ground |
| Secret | void body with neon edges and a white outline, five motes, hover |

Pens, parades and Buddies use a "lite" version (welded, no per-frame cost, no beacon). Reduced motion slows and shrinks the movement.

**Behaviour (server)**

- Legendary and better stop every 6-7 s for a show-off pose (rear up, loop, or phase-spin by tier). They stay catchable during the pose, so watching for it pays off. HerdNet flag `posing=128`.
- A wild Legendary is announced to its zone; Mythic and Secret to the whole server, with a light pillar where it appeared. Catching one announces "<name> lassoed a Legendary Pip!". Rate-limited (zone 15 s, server 20 s).

**Buddies (server-authoritative)**

Pick a Spark from your pen as a Buddy. It floats beside you (everyone sees it) and lends its species' power. Strength scales with rarity and colour, capped. One Buddy per species counts.

| Species | Power | Cap |
|---|---|---|
| Pip Pop | Snappy: +snap reach | +1.2 |
| Bunvolt | Zoom Dash: faster dash recharge | 0.35 s |
| Cubloom | Bloom Boost: +pen cash | +12% |
| Flutterwink | Rare Radar: arrow to the nearest Rare+ | 160 studs |
| Sunshell | Sunny Savings: more away cash | +60 min |
| Zip Tail | Turbo Paws: +run speed | +3 |
| Prism Prickle | Prism Payout: each bank pays seconds of pen cash | 24 s |
| Dune Fin | Deep Pockets: +carry | +2 |
| Crownlet | Royal Rally: +cash per other player here (max 3) | +12% each |
| Ribbubble | Bubble Bounty: sold Sparks pay more | +60% |
| Starwhirl | Wish Star: +round XP | +30% |
| Antlume | Storm Crown: +cash during storms | +60% |

You start with 1 Buddy slot; Sparkdex milestones add two more. Buddies are never auto-sold when the pen is full.

**Sparkdex**

Every species at every rarity (84 cells). Milestones give permanent, stated rewards: +2% to +50% cash, Buddy slots and titles. Opened from PEN → OPEN DEX, together with Buddy picking. A first-ever species/rarity shows **NEW!** on the reveal card, and every reveal names the Buddy power the Spark would lend.

## Store art (regenerated after the in-game look was built)

`tools/store_art/render.js` mirrors `RarityFx` (same tiers, feet-rooted layout, width cap, wings, grounded aura under hovering Sparks). Updated: pen and storm thumbnails, new `thumb_5_legends` (Epic → Legendary → Mythic → Secret). Store description gained Buddies and Sparkdex lines (981 of 1000 characters, checked by `tests/test_roblox_cloud.py`). Rendering the art found and fixed three in-game layout bugs: effects were centred on the feet instead of the body, wings faced sideways (invisible from the front), and wide species got oversized wings.

## Fairness

Everything is earned in play. Odds never change with purchases. No paid random rewards, no trading. Powers are small and capped, and the Daily Stampede board is unaffected (trial mode ignores Buddies).

## Verification (offline)

- `tests/SparkCollection.spec.luau`: tiers, budget, powers, Sparkdex, milestones, Buddy rules.
- `tests/SparkRarityFx.spec.luau`: effect layout is finite and bounded, the pose opens the effects up, reduced motion calms them.
- `tests/engine/ScenarioT_Collection.luau`: bank → Sparkdex, pick/refuse/swap/junk Buddy payloads, persistence across rejoin, Legendary pose on the wire, arrival and capture announcements, rate limit.
- Not verified yet: how it looks and performs in Studio (no Studio run so far). Studio-only F4 spawns a Legendary → Mythic → Secret ahead of you for the owner's test.
