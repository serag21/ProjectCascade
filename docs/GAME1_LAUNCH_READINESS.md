# Launch readiness — Creator Hub settings, rating answers, store media (2026-12-11)

Companion to [store kit](GAME1_STORE_KIT.md) (name, description, icon and thumbnail storyboards), [owner tasks](GAME1_OWNER_TASKS.md) (Open Cloud key, item creation) and [release checklist](GAME1_RELEASE_CHECKLIST.md). This file covers what those do not: the experience settings to choose, the content-rating questionnaire answers derived from the code, place-file hygiene, and an A/B media plan. **Nothing here has been applied. Publishing, ratings and settings are the owner's actions.** Wording of Creator Hub screens changes often; check each item against the live screen.

## 1. Before the first public publish (blocking)

| # | Item | Why |
| --- | --- | --- |
| 1 | Remove `ServerStorage.CascadeRecovery` (archived horror scripts/models moved there on 2026-10-25) from the place you publish. Keep it in the protected local backup only. | Horror assets in a "Minimal" kids game can contradict the questionnaire and trip moderation; they also ship dead code. |
| 2 | Complete the Maturity & Compliance questionnaire (section 3). | Roblox restricts playability of unrated games for **all** players ([content maturity docs](https://create.roblox.com/docs/production/promotion/content-maturity)). |
| 3 | Install the latest `game/` build with `tools/build_studio_install.py` and read back hashes (existing process). | The published place must match git. |
| 4 | Owner's pre-release test ([GAME1_PRERELEASE_TEST.md](GAME1_PRERELEASE_TEST.md)) plus the risk checks in [GAME1_RISK_PLAYTEST.md](GAME1_RISK_PLAYTEST.md). | Nothing has run in Studio since the hype batches. |
| 5 | Decide shop go-live separately: `MonetizationIds.luau` IDs stay 0 (shop hidden) until you approve. | AGENTS.md: no monetization without owner approval. |
| 6 | Turn **off** "Enable Studio Access to API Services" unless you need it. | Studio already uses an in-memory store (`Main.server.luau` IsStudio branch); turning API access off means no Studio session can ever touch production profiles. |

## 2. Experience settings (recommended)

| Setting | Recommendation | Reason |
| --- | --- | --- |
| Max players per server | 4 | Design target (1–4); herd density scales with players; RC package says 4. |
| Server fill | Roblox optimized | Lets friends follow into the same server (friend bonus +10% each). |
| Private servers | Enable, **free** at launch | Parents and friend groups want a quiet server; free private servers remove a paywall for co-op. Revisit a small monthly price after retention data. |
| Genre / subgenre | Simulation › Tycoon-collection style (or the closest "Collecting" option shown) | Matches pen + income + rarity loop that players search for. |
| Devices | Computer, Phone, Tablet. Console only after a gamepad pass in the pre-release test (section F). | Phone layout is tested offline; gamepad paths are not verified. |
| Avatar type | R15, player choice of body; keep scale limits default | Dash and bump physics were tuned on default rigs; extreme scales change hitboxes. Test a tiny and a tall avatar once. |
| Text chat | Roblox default TextChatService | No custom chat or user text shown to others (the CODES box is local and never displayed), so no extra filtering is needed. |
| Voice chat | Off | Nothing needs voice; keeps the questionnaire simple. |
| Allow copying | Off | |
| Third-party teleports / sales | Off | Not used. |
| Social links (experience page) | Optional, after launch | Any in-game mention of external links would need PolicyService checks; none exist today, keep it that way. |
| Localization | Turn on automatic translation for page text | Free reach; game text is short and icon-led. |

## 3. Maturity & Compliance questionnaire — answers derived from the code

The questionnaire now uses IARC questions plus Roblox questions. Answers below come from reading `game/` on `claude/overnight-spark-1211`; re-check if content changes.

| Topic | Answer | Evidence in code |
| --- | --- | --- |
| Violence | None (no damage, no weapons). If asked about "cartoon contact": players can bump each other (no health loss, opt-out in Settings) and a Spark's static "zap" slows you 1.2 s. | `tryBump` / `hit()` in `Main.server.luau`; zaps call `Challenge.miss` and `scatter`, never `TakeDamage`. |
| Blood / gore | None | — |
| Fear / horror | None (bright arcade). Make sure item 1 above is done. | Legacy Cascade lives only on the archive branch and in `src/` (not installed). |
| Sexuality / romance / dating | None | — |
| Gambling (real or simulated) | No. Random rarity applies to Sparks earned by play; there is no wagering, no casino mechanic and nothing random is sold. | `Shop.luau` policy header; `Shop.PRODUCTS` are fixed amounts; Lucky Lasso is earned (H-30). |
| Language | None | All strings are authored. |
| Controlled substances | None | — |
| Crude humor | None | — |
| Digital purchases | **Yes**: game passes (5) and developer products (4), all guaranteed, odds never affected. Answer "yes" once the shop is enabled. | `Shop.PASSES`, `Shop.PRODUCTS`. |
| Paid random items | **No** | Charter + `Shop.decide` grants only fixed rewards. |
| Cash-convertible rewards / NFTs | No | — |
| User communication | Only Roblox's own chat (default settings). No custom chat, no user-generated text shown to others. | `grep TextBox game/` → only the local codes box. |
| Social hangout | No (it is an objective game, not a hangout) | — |
| Free-form user creation | No | — |
| Sensitive issues | No | — |
| Cross-experience content / media sharing / AI interaction | No | — |

Expected label: **Minimal** (possibly Mild if a reviewer counts bumps/zaps as cartoon conflict). Both labels are eligible for Roblox Kids (5–8) and Roblox Select (9–15) per the docs above, which is the target audience.

## 4. Store media A/B plan

The 5 thumbnails and icon in `release/art` follow the store kit. Use thumbnail/icon experiments in Creator Hub (if your account has the A/B testing option; otherwise rotate weekly and compare CTR on the Creator Dashboard). Change one variable at a time.

| Test | A (current) | B (variant to capture in Studio) | Read after |
| --- | --- | --- | --- |
| Icon | Pip mid-hop with pink loop, "LASSO!" | Same Pip, **Legendary with wings and halo**, no text | 7 days or 10k impressions |
| Thumbnail 1 | The loop around 5 Sparks | Close-up of the cinch moment with a **Mythic** inside the loop and "+MYTHIC!" pop | 7 days |
| Thumbnail order | lasso → pen → storm → zones → legends | legends first | 7 days |
| Title tag | none | `[⚡STORM]` only on storm-heavy weekends (store kit rule: only while true) | weekend |

Shot list for B captures (Studio, F4 spawns Legendary/Mythic/Secret; reduced motion off; hide HUD with the photo mode toggle): (1) Legendary Pip, three-quarter view, wings open, meadow sunset grade; (2) ribbon closing on a Mythic with confetti burst; (3) four avatars around a storm-lit pen; (4) Sparkdex page 80% full; (5) 9:16 vertical crops of 1 and 2 for short-video use.

## 5. Description notes

`release/store_description.txt` is **981 of 1,000 characters**. Any new line must replace one. If you need room, a tighter variant (659 characters):

> Run circles around glowing Sparks to lasso them, then bank them at the gate!
>
> ⚡ Every Spark joins YOUR pen and earns cash, even while you're away (up to 2 h).
> 🌈 Rare, Epic, Legendary, Mythic and Secret Sparks: Legendaries grow wings, Mythics fly!
> 🐾 Pick a BUDDY with a power: faster dash, Rare Radar and more.
> 📖 Fill the Sparkdex for permanent rewards.
> 🌩️ SPARK STORM every 15 min. 🌈 MEGA STORM Saturdays 18:00 UTC: x3 cash!
> 🏜️ Unlock Fizz Canyon and Aurora Arcade. 🔁 Rebirth for +50% cash.
> 🎁 Daily Gift and codes: LASSO, SPARKS, STAMPEDE. 👫 Friends: +10% cash each (max +30%).
>
> Odds are in-game (PEN → SEE ODDS). Purchases are optional and never change odds.

Every claim was checked against code on 2026-12-07 (store kit); "+50% per rebirth" is `Tycoon.REBIRTH_BONUS = 0.5`.

## 6. Day-one operations

- Watch Creator Dashboard: D1 retention, session length, funnel steps (`join → first_catch → first_bank → first_round_complete`, `ScenarioF` checks the numbering), and custom `exploit_*` counters (one aggregated event per session).
- Error report: Creator Dashboard › Error Report for server/client script errors.
- DataStore: watch for "save failed" warnings; a DataStore outage over about 2 minutes kicks players by design (lease safety, see issue SS-38).
- Keep one hot-fix branch; ship changes to `Config.Creatures` order or Encounters only at a UTC day boundary (SS-32).
- Sponsored ads: hold until D1 retention is known; spend first on the best thumbnail from section 4.
