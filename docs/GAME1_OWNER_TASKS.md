# Owner tasks for the pre-release test (consolidated)

Everything here needs the owner's Roblox account, so the agent cannot do it. Do it once, when the pre-release test is announced. Items are added as development needs them; nothing here is needed before then.

## 1. Game passes and developer products (about 15 minutes)

The game ships with every store item **disabled** (ID 0): the SHOP button stays hidden and the server refuses every purchase until real IDs are set. Nothing can be sold by accident.

1. Creator Hub → your experience → **Monetization → Passes**: create the four passes below. Name, price and description as written (the description is what players read).
2. **Monetization → Developer Products**: create the four products below.
3. In the repository, run:

```bash
python tools/set_monetization_ids.py --template
```

4. Open `build/monetization-ids.json` and paste each ID next to its key (leave 0 for anything you skip). Then run:

```bash
python tools/set_monetization_ids.py
```

```bash
python tools/build_studio_install.py
```

### Passes

| Key | Name | Price | Description |
| --- | --- | --- | --- |
| `double` | 2x Cash | 399 R$ | Every Spark in your pen earns double cash, forever. |
| `vip` | VIP | 349 R$ | +6 pen slots, +25% cash, a VIP crown tag and a rainbow lasso. |
| `mega` | Mega Lasso | 249 R$ | Carry 2 more Sparks per trip, +1 snap reach and a golden lasso. |
| `swift` | Swift Boots | 199 R$ | Run faster (+4) and your dash recharges 0.4 s sooner. |

Each pass needs a 512×512 icon (storyboards come with the store kit in H5).

### Developer products

| Key | Name | Price | Description |
| --- | --- | --- | --- |
| `cash_s` | Cash Pouch | 49 R$ | 10 minutes of your pen's income (at least $5K). The shop shows the exact amount. |
| `cash_m` | Cash Sack | 149 R$ | 35 minutes of your pen's income (at least $20K). |
| `cash_l` | Cash Vault | 399 R$ | 100 minutes of your pen's income (at least $60K). |
| `skip_zone` | Unlock Next Zone | 99 R$ | Opens your next zone right away. If every zone is open, pays 100 minutes of income instead. |

Prices are proposals from the research in [GAME1_HYPE_PLAN.md](GAME1_HYPE_PLAN.md); change them freely on Creator Hub. The shop reads live prices from the platform, so no code change is needed.

## 2. Verify on the live platform (during the pre-release test)

These could not be checked offline (the container cannot reach Roblox's documentation or services):

- Buy one cash product in a **published test place** (Studio test purchases are free). Confirm the cash arrives once, and that rejoining does not grant it again.
- Buy a pass and confirm the effect applies without rejoining.
- Re-check Creator Hub's current developer-product guidance. The server uses the `ProcessReceipt` callback and also honours a receipt `Status` field if one is present (only `Open` receipts are granted). If the docs now require `BindReceiptHandler`, tell the agent.

## 3. The pre-release test (about 45 minutes)

Follow [GAME1_PRERELEASE_TEST.md](GAME1_PRERELEASE_TEST.md). It uses a Studio-only test kit (F6 cash, F7 storms) so zones, rebirth and storms take minutes.

## 4. Store page and settings (about 30 minutes, after the test)

- Name, description, icon and thumbnails: [GAME1_STORE_KIT.md](GAME1_STORE_KIT.md).
- Audio uploads: [GAME1_BUILD2_ASSET_KIT.md](GAME1_BUILD2_ASSET_KIT.md).
- Experience settings: Max Players 6, genre, maturity questionnaire, private servers on.
- Approve the name and publish (the agent never publishes).
