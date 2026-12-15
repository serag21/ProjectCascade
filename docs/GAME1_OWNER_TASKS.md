# Owner tasks before release (consolidated)

Most store setup is now automated with Roblox Open Cloud (`tools/roblox_cloud.py`). What is left for you is one permission change, the pre-release test, and the final approvals. Nothing here makes the game public or puts anything on sale.

## 1. Grant Studio's MCP permissions (about 1 minute; the only blocking step)

Since 2026-12-14 no API key is needed. The agent sends the Open Cloud requests through Roblox Studio's own MCP connection (`python tools/roblox_cloud.py <command> --via-studio STUDIO_ID`), signed with your Studio login. Reads already work. In Studio, open **Assistant Settings → MCP Permissions** (the wording Studio’s tool uses) and:

- allow the scopes `game-pass:write`, `developer-product:write`, `universe.place:write` and `legacy-universe:manage` (`asset:write` and the read scopes are already allowed);
- add the upload folder `C:\Users\serag\ProjectCascadeUploads`. The tool copies icons, thumbnails and audio there before uploading, so it is the only folder that needs approval.

The older API-key route still works if you prefer it (`ROBLOX_API_KEY` set in the environment, key restricted to Project Cascade [DEV] with the same scopes).

## 2. What the agent runs once those permissions are granted

```bash
python tools/roblox_cloud.py status
```

```bash
python tools/roblox_cloud.py monetization --apply
```

Creates the 5 passes and 4 products below with their icons, all **not for sale**. The game keeps them hidden (IDs stay 0 in `MonetizationIds.luau`) until go-live. It is idempotent: items are matched by name, and IDs are kept in `release/cloud_ledger.json`.

```bash
python tools/roblox_cloud.py audio --apply --limit 10
```

Uploads the original WAVs in priority order (Meadow music first). Roblox allows 10 audio uploads a month without ID verification and 100 with it. The full set is about 30 files, so it takes 3 months unverified or 1 run verified. Your choice: ID verification is an account action only you can take, and it is optional.

```bash
python tools/roblox_cloud.py store --apply
```

Uploads the description and, if Open Cloud allows it for your source language, the icon and 5 thumbnails with alt text. The place name stays "Project Cascade [DEV]" unless you approve the rename (`--set-name` → "Lasso a Spark ⚡").

### Passes (text and prices come from `Shop.luau` and `tools/roblox_cloud.py`)

| Key | Name | Price | Description |
| --- | --- | --- | --- |
| `double` | 2x Cash | 399 R$ | Every Spark in your pen earns double cash, forever. |
| `vip` | VIP | 349 R$ | +6 pen slots, +25% cash, a VIP tag and a rainbow lasso. Forever. |
| `mega` | Mega Lasso | 249 R$ | Carry 2 more Sparks per trip, +1 stud snap reach and a golden lasso. Forever. |
| `swift` | Swift Boots | 199 R$ | Run speed +4 and your dash recharges 0.4 s faster. Forever. |
| `trails` | Neon Trail Pack | 149 R$ | 6 exclusive trails, yours forever: Neon Pulse, Sunfire, Frostbite, Jelly Jet, Storm Cell and Candy Rainbow. Looks only. |

### Developer products

| Key | Name | Price | Description |
| --- | --- | --- | --- |
| `cash_s` | Cash Pouch | 49 R$ | Instant cash: 10 minutes of your pen's income (at least $5,000). |
| `cash_m` | Cash Sack | 149 R$ | Instant cash: 35 minutes of your pen's income (at least $20,000). |
| `cash_l` | Cash Vault | 399 R$ | Instant cash: 100 minutes of your pen's income (at least $60,000). |
| `skip_zone` | Unlock Next Zone | 99 R$ | Unlocks your next zone right away. If every zone is open, you get 100 minutes of income (at least $60,000) instead. |

Prices are proposals from [GAME1_HYPE_PLAN.md](GAME1_HYPE_PLAN.md). Change them on Creator Hub any time; the shop reads live prices.

## 3. The pre-release test (about 45 minutes)

Follow [GAME1_PRERELEASE_TEST.md](GAME1_PRERELEASE_TEST.md) (Studio-only test kit: F6 cash, F7 storms). The shop stays hidden in this test because items are not for sale yet.

## 4. Decisions and approvals (only you)

- **Go-live of purchases.** After you approve, the agent runs `python tools/roblox_cloud.py go-live --owner-approved --apply`: puts the 9 items on sale and writes their IDs into the game. Then test one purchase of each kind in a published private test place: the cash arrives once, a rejoin does not grant it again, a pass applies without rejoining.
- **Name.** Approve "Lasso a Spark ⚡" (or another) for the store page.
- **Icon and thumbnails**, if Open Cloud refused them: upload `release/art/icon.png` and `release/art/thumb_1..5.png` on Creator Hub → Places/Experience → Basic Info, with the alt text listed in `tools/roblox_cloud.py` (THUMBNAILS). These are illustrations built from the game's own models; swap in real Studio captures when available.
- **Experience settings:** Max Players 6, genre, the maturity questionnaire, private servers.
- **Public release.** The agent never publishes or changes visibility.

## Verified against Roblox documentation (2026-12-07)

Source: the official creator-docs repository (`MarketplaceService.yaml`, `developer-products.md`, Open Cloud OpenAPI spec).

- `ProcessReceipt` is still the required grant path (not `PromptProductPurchaseFinished`). It is called when a purchase completes and **when the buyer joins a server**, and a `NotProcessedYet` result is only retried on the next purchase or rejoin. The server now **waits for the buyer's save to load** before deciding, instead of returning `NotProcessedYet` at join (which would have left Store-tab purchases ungranted and could get the products flagged). Tested in scenario Q.
- Receipts carry no documented `Status` field; the old "only Open receipts" branch was removed so an unknown field can never acknowledge a purchase without granting it.
- A purchase can run on two servers at once if the buyer hops servers mid-callback; the session lease plus the PurchaseId record in the save covers this.
- Developer products sold from the Store tab must be **Listed** and pass Roblox's ongoing `ProcessReceipt` check; game passes need no receipt handling.
