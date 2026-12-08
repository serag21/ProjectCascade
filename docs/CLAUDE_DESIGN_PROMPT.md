# Claude Design prompt: Spark Stampede creature and look bible

How to use: open Claude Design, connect the GitHub repository **serag21/ProjectCascade** on branch **`claude/meadow-stage1-checkpoint1`**, and paste everything below the line. The repo has the live data the prompt refers to, so Claude Design can read it directly.

---

You are the art director for **Spark Stampede** (working title "Lasso a Spark"), a bright, family-friendly Roblox arcade game. Players run around luminous arenas, draw a glowing lasso loop around little creatures called **Sparks** to catch them, and bank them in a pen that earns cash every second. Rarer Sparks are worth far more and give **Buddy powers** when equipped. The game needs a finished, cohesive visual identity before we build final 3D meshes.

## Read first (in this repo)

- `game/ReplicatedStorage/Spark/Design/Creatures.luau`: the 12 species, their behaviours, silhouettes (`silhouette.read`), palettes, telegraphs and arenas.
- `game/ReplicatedStorage/Spark/Collection.luau`: Buddy powers (`POWERS`) and rarity effect tiers (`TIERS`).
- `game/ReplicatedStorage/Spark/Traits.luau`: rarities (Common, Uncommon, Rare, Epic, Legendary, Mythic, Secret), sizes (Tiny to Colossal), mutations (Gold, Rainbow).
- `game/StarterPlayer/StarterPlayerScripts/Spark/RarityFx.luau`: the current rarity effects (aura, halo, wings, orbs, beacon, Secret "void" look).
- `game/ReplicatedStorage/Spark/Progression.luau`: the 56 trails, 12 trail designs and 5 trail tiers.
- `release/art/*.png`: current store art rendered from the in-game primitive models (today's look).
- `docs/GAME1_PRODUCT_CHARTER.md` and `docs/GAME1_CREATURE_DESIRE.md`: product goals.

## The 12 species (keep the ids; names may improve)

| id | Name | Arena | Behaviour | Buddy power | Current read |
| --- | --- | --- | --- | --- | --- |
| pip | Pip Pop | Pop Meadow | clump (pods) | Snappy: snap reach | round bean, leaf-sprout ears, huge eyes |
| bunvolt | Bunvolt | Pop Meadow | hopper | Zoom Dash: dash recharge | tall lightning-bolt ears |
| cubloom | Cubloom | Pop Meadow | flock | Bloom Boost: pen cash | soft cube with a flower on top |
| flutter | Flutterwink | Pop Meadow | percher (flowers) | Rare Radar: points to rares | moth wings with eye spots |
| sunshell | Sunshell | Fizz Canyon | anchor | Sunny Savings: away cash | big spiral shell |
| ziptail | Zip Tail | Fizz Canyon | runner | Turbo Paws: run speed | teardrop body, comet tail |
| prickle | Prism Prickle | Fizz Canyon | cutter | Prism Payout: bank bonus | diamond body, crystal spines |
| dunefin | Dune Fin | Fizz Canyon | burrower | Deep Pockets: carry more | sand ray with a dorsal sail |
| crownlet | Crownlet | Aurora Arcade | leader | Royal Rally: cash per friend | pear body, crown, ruff |
| ribbubble | Ribbubble | Aurora Arcade | floater | Bubble Bounty: sale bonus | bubble body with ribbons |
| starwhirl | Starwhirl | Aurora Arcade | blinker | Wish Star: XP | spinning star around a face |
| antlume | Antlume | Aurora Arcade | charger | Storm Crown: storm cash | deer, glowing antlers |

## What I need from you

1. **Style guide (one page).** Shape language, proportions (chunky, toy-like, big readable heads and eyes), palette rules, how glow and emissive work, outline and contrast rules for phone screens, and what we avoid (no realism, no horror, no thin details that vanish on mobile, no strobing).
2. **A sheet per species (12).** Front, side, back and 3/4 turnaround. Signature pose. Expression set (calm, alert, fleeing, caught/happy). How its **behaviour reads visually** (for example, Bunvolt's ears flatten before a hop; Prism Prickle's spines flare before it cuts sideways). How its **Buddy power shows** when it follows the player (Flutterwink's antennae point to rares; Zip Tail leaves speed lines).
3. **Rarity ladder per species, beyond recolours.** Seven rarities, each adding real form and not just effects:
   - **Common:** base design.
   - **Uncommon:** an accessory or pattern.
   - **Rare:** a crest or second colour.
   - **Epic:** an evolved feature (longer tail, extra spines).
   - **Legendary:** ornate armour or plumage, a halo of light beads, small wings.
   - **Mythic:** an elemental transformation (crystal, flame, aurora body), larger wings, orbiting motes.
   - **Secret:** an inverted "void" version (dark body, neon cyan/magenta edges, starfield inside).
   - Show every rarity for **3 hero species** (Pip Pop, Zip Tail, Antlume). Show Common, Rare, Legendary and Secret for the rest.
4. **Mutations and sizes.** How Gold and Rainbow look (material, not just tint), and how Tiny and Colossal change proportion (Colossal is not just scaled up).
5. **Trail designs (12).** Ribbon, Speed Streak, Flame, Sparkle, Bubbles, Lightning, Twin Jet, Comet, Pixel Dash, Heart Puffs, Stardust Cloud, Prism. Show each at the 5 tiers (Classic, Bright, Vivid, Radiant, Prismatic), with a texture sheet or strip for the Roblox `Trail.Texture` and `ParticleEmitter.Texture`. Take inspiration from arcade car boost trails, but keep them original.
6. **Lasso and catch FX.** The ribbon loop, the "cinch" moment, the bank burst, the Lucky Lasso upgrade, the static zap (a Spark shocks a player who crowds it) and the player bump and clash.
7. **Arena key art.** One establishing image each for Pop Meadow, Fizz Canyon and Aurora Arcade, plus a landmark list so players never get lost.
8. **A machine-readable spec** (`creature_spec.json`). Per species and rarity: part list with primitive shapes, sizes in studs, colours as hex, materials (SmoothPlastic, Neon, Glass, ForceField), attachment points for wings/halo/tail, and animation beats (idle bob, flee lean, dart, pose, caught). This lets us build an improved version now from Roblox parts, and later as meshes.

## Hard constraints (Roblox and audience)

- Rendered in Roblox, often on phones: a creature reads at 40 studs on a 6-inch screen. Silhouettes must differ by shape, not only colour (colour-blind safe).
- Budget: at most 12 base parts plus 20 effect parts per creature. For future meshes, under 4k triangles for Common and under 10k for Mythic or Secret, with one 1024² texture.
- No flashing faster than 3 Hz, no full-screen flashes, gentle glow. Players are often children.
- Fully original. No resemblance to Pokémon, Palworld, Adopt Me, Pet Simulator, Grow a Garden, Steal a Brainrot, or any existing IP. No real-brand logos.
- Rarities must be readable at a glance in this order: grey → green → blue → purple → gold → pink-red → black/neon.

## Output format

Present it as a design board with a page per section. Export images (PNG) and the JSON spec, and keep every name consistent with the `id`s above.
