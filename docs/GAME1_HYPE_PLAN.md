# Game #1: hype-release plan ("methodology 2")

Owner direction (2026-12-06): ship Game #1 as a **fast, trend-driven "hype" game** aimed at the younger Roblox audience. It should spike, earn for a few months and fund a longer-lived Game #2. There are no intermediate owner gates; the owner is involved only for necessary manual tasks, irreversible decisions, the pre-release test and publish approval.

**One line kept from the owner brief.** The game is built to be immediately exciting and to monetize well. It will **not** use designs meant to mislead children:
- no hidden odds or paid luck;
- no fake countdown sales or fake scarcity;
- no "pay or lose it" pressure;
- no confusing currency conversion.

Three reasons. Roblox removes and demotes such experiences, and its 2026 paid-random-item rules and age policies apply. Discovery now ranks on **28-day retention**, which tricks hurt. And it would not be fair to the players. Aggressive, transparent monetization (2× income, VIP, cash packs, a speed pass) is what the current top hype games sell anyway.

## 1. What the research says (Dec 2026)

- **Chart shape.** The December 2026 charts are led by catch-and-pen collection games such as "Snipe For Animals" (#10 debut, about 91k average players) and "Steal an Egg" (#2). The loop is: get the creature with a skill action, bring it back, and it earns money per second. Long rarity ladders (Common → Secret → Divine …) are stacked with size and colour mutations (Gold, Rainbow), and players unlock zones with cash. ([RoStats Dec 2026](https://rostats.io/charts/2026-12), [Trendoday](https://trendoday.com/roblox/trending/2026/12/05), [Snipe For Animals wiki](https://snipeforanimals.com/animals))
- **What they sell.** Hype games sell a few clear game passes: 2× Money (299–399 R$), VIP (about 375 R$) and growth/speed passes (about 467 R$). They also sell scaled speed and cash packs as developer products. ([Steal a Brainrot passes](https://game-ace.com/blog/roblox-game-ideas-that-actually-work/), [Steal an Egg passes](https://allthings.how/steal-an-egg-how-to-get-gamepasses-in-roblox/))
- **Speed and scale.** Grow a Garden reached 1 B visits in 33 days, and its revenue came from speeding up an idle element. ([Wikipedia](https://en.wikipedia.org/wiki/Grow_a_Garden), [Game Developer](https://www.gamedeveloper.com/business/roblox-s-grow-a-garden-had-nearly-22-million-concurrent-users-in-july))
- **Discovery.** Since June 2026, Recommended For You weights play-through rate, first-play bounce, play days, playtime, and Day 1 / 2–7 / 8–28 retention. Intentional co-play counts. Gameplay-video thumbnails raised plays by 30–41 % in a Roblox test. ([DevForum](https://devforum.roblox.com/t/recommended-for-you-algorithm-improvements-that-better-value-long-term-retention/4684575), [Roblox newsroom](https://about.roblox.com/newsroom/2026/06/optimizing-discovery-great-games-reach-millions-players-roblox))
- **Creator Rewards.** A game earns 5 R$ per active spender per day if it's one of the first three experiences they play for 10+ minutes. A **daily reason to open the game first** therefore pays directly, even without purchases. Audience Expansion pays for new and returning players brought in through Share Links. ([Creator Rewards docs](https://create.roblox.com/docs/creator-rewards))
- **Live events.** Weekly scheduled "admin abuse" events are the main hype tool in these games: free boosts, a countdown banner, and timing right before an update. Critics note they spike play but can hollow out normal days. ([Steal an Egg schedule](https://www.eldorado.gg/blog/steal-an-egg/steal-an-egg-admin-abuse-schedule-explained/), [Beebom](https://beebom.com/admin-abuse-might-save-dying-roblox-games-but-hurts-them-in-the-long-run/))
- **Policy.** Paid random items need odds shown before purchase, and `PolicyService.ArePaidRandomItemsRestricted` must be honoured (UK under-18s are blocked). ([Paid random items policy](https://create.roblox.com/docs/production/monetization/paid-random-items))
- **Earnings reality.** Median developer payout is about $1.4k a year, top-1000 developers average about $980k, and the top 50 games take 51 % of hours. Most hype clones earn nothing. The edge comes from a **visibly different hook** plus fast iteration. ([gamedevreports](https://gamedevreports.substack.com/p/roblox-top-100-roblox-developers))

**Our edge.** Every competitor's "get it" action is a click or a shot. Ours is **drawing a lasso ring around a herd**: one ring can catch eight, and Stampedes, golden runaways and huddles are built in. That's a visible, clip-worthy differentiator, and we already have it working offline. It keeps "skill + collection" (charter) inside a proven money loop.

## 2. The product: working title "Lasso a Spark"

Final name is an owner choice. Candidates: **Lasso a Spark**, **Lasso For Sparks**, **Spark Stampede: Lasso & Collect**. Internally it stays SPARK STAMPEDE.

**Loop (the first 60 seconds):**
1. Spawn in **your pen** on the Pen Plaza.
2. Run north into the Meadow and draw a ring around glowing Sparks.
3. Each Spark shows a rarity tag, for example "RARE • $12/s".
4. Run back through the gate ring to bank. Your Sparks fly into your pen and start **earning cash every second**.
5. Spend the cash on a longer lasso, faster dash, more pen space and new zones.
6. **Rebirth** for a permanent multiplier.

The round clock stays (110 s rounds). Bloom Burst, Stampede and Golden Runaway keep a must-be-there moment every 25 s. Results are skipped when you're mid-catch, and income never stops.

**Economy objects:**
- **Spark** = species × rarity × size × mutation.
  - Rarities: Common, Uncommon, Rare, Epic, Legendary, Mythic, Secret.
  - Sizes: Tiny, Normal, Big, Huge, Colossal.
  - Mutations: none, Gold, Rainbow, plus Golden Runaway Sparks.
  - All are earned randomness, rolled by the server when a Spark spawns. **Rarer Sparks flee faster and glow**, so the rarity ladder is also a skill ladder.
- **Pen:** displays your best Sparks (12 slots, up to 36). Any catch that doesn't fit is auto-sold or replaces your weakest Spark, so there's no inventory chore. Income is shown above the pen for everyone (social flex).
- **Cash** (shown as `$1.2K`, `$3.4M`): earned per second, plus offline income (100 % for 2 h, then nothing), the daily gift and codes.
- **Sinks:** lasso upgrades, dash upgrades, pen slots, zone unlocks, rebirth.
- **Zones:** Pop Meadow (start) → Fizz Canyon → Aurora Arcade. The arenas already exist in the design data; zones unlock with cash and hold richer species.

**Retention hooks (aimed at the discovery signals):**
- **Daily Gift:** a calendar with no streak loss. Missing a day restarts nothing.
- **Offline income** gives a reason to come back.
- **Spark Storm every 15 minutes:** a 60 s server-wide frenzy with 2× spawns and better rarity weights for everyone, free.
- **Mega Storm:** weekly (Saturday 10:00 PT) scheduled admin-abuse-style hour, automated with no live admin. Includes a guaranteed Mythic spawn and 3× income, and launches with each update.
- **Friends bonus:** +10 % income per friend in the server (max +30 %), which drives intentional co-play.
- **Codes** (`LASSO`, `SPARKS`, update codes). Wikis and YouTube make "<game> codes" pages, which is free acquisition.
- **Album:** collection by species × rarity, Gold and Rainbow badges.
- **Leaderboards:** income/s, rebirths, and best loop. Skill and paid boards are separate.

## 3. Monetization catalog (guaranteed, transparent, no paid randomness)

| Product | Type | Price (proposal) | Effect |
| --- | --- | --- | --- |
| 2× Cash | Game pass | 399 R$ | Pen income ×2, forever |
| VIP | Game pass | 349 R$ | VIP tag and rainbow lasso, +6 pen slots, ×1.25 income |
| Mega Lasso | Game pass | 249 R$ | Carry +2 Sparks per trip, snap reach +1, golden lasso (changed in H2: lifetime is a server-wide loop setting, so it was replaced by carry; see H-08) |
| Swift Boots | Game pass | 199 R$ | Walk +4, dash recharge −0.4 s |
| Cash pack S/M/L | Developer product | 49 / 149 / 399 R$ | Exactly 10 / 35 / 100 minutes of your current income (shown before buying) |
| Unlock Next Zone | Developer product | 99 R$ | Unlocks the next zone now; if every zone is already open it pays 100 minutes of income instead (H-10) |
| Private server | Platform | 0–25 R$ | Play with friends |

- **Not included:** luck or rarity boosts, paid eggs or spins, a paid Storm trigger, countdown sales, or a pay-to-win score. Any paid randomness needs owner approval *and* a fresh policy review (AGENTS.md).
- **Prompt rules:**
  - Never during a catch or at a failure moment.
  - A shop button is always visible.
  - At most one gentle contextual offer per session (for example after the first rebirth), and only after the first completed round.
- **Purchase handling:** `ProcessReceipt` is idempotent (receipt IDs saved in the profile), pass ownership is cached and re-checked, and purchase success is logged to AnalyticsService.

## 4. Roadmap (internal gates only)

Every phase ends with a green `python3 tools/run_checks.py`, a commit and a push. Studio is never driven by the agent (AGENTS.md safety rules stand), so in-engine verification happens once, at the pre-release test.

| Phase | Content | Gate |
| --- | --- | --- |
| H1 | Pen Plaza, pen data, idle income, rarity/size/mutation rolls and tags, HerdNet v3 trait byte, auto-keep-best, offline income, cash HUD | Economy spec plus a headless round: catches land in the pen and income accrues |
| H2 | Shop UI and the Marketplace module (passes, products, receipts), disabled until IDs are set; codes; daily gift; friends bonus | Receipt idempotency, pass effects and refusal tests |
| H3 | Zones (Canyon, Aurora) via cash unlock, their species families, rebirth, Spark Storm and Mega Storm | Zone gate, rebirth math, storm schedule tests |
| H4 | Juice for the hype audience: big number popups, rarity reveal sting, pen fountain, leaderboards; mobile layout pass; perf budgets | Soak 6 × 20 rounds, instance and network budgets |
| H5 | Store kit: name options, description, icon and thumbnail storyboards, trailer beats, update calendar (8 weeks), consolidated owner checklist | Release checklist complete except owner items |
| RC | **Owner pre-release test** with the consolidated manual tasks | Owner approval before any public release |

## 5. Owner tasks, consolidated (done once, at RC)

1. Create the game passes and developer products (exact steps: [GAME1_OWNER_TASKS.md](GAME1_OWNER_TASKS.md)); paste their IDs into `build/monetization-ids.json` and run one command.
2. Upload the audio (asset kit) and the icon and thumbnails.
3. Set Max Players to 6, the genre and the age questionnaire, and enable private servers.
4. Play the pre-release test (about 45 min, guide provided).
5. Approve the name and publish.
