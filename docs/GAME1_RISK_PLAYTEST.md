# Risk playtest checklist (about 30 minutes, add-on to the pre-release test)

[GAME1_PRERELEASE_TEST.md](GAME1_PRERELEASE_TEST.md) checks fun and features. This list checks the things most likely to lose saves, money or players at launch. Each line names what to do, what you should see, and the code it exercises. Use Studio's local server with 2 clients unless a line says "published test place" (DataStore and purchases need a real, private, unpublished-to-public place). Tick each box; write down anything odd in `docs/GAME1_ISSUES.md`.

## A. Saves and sessions (published private test place, 10 min)

- [ ] **Quick rejoin.** Play 1 minute, leave, rejoin within 5 seconds. Expect: you load normally (possibly after a few seconds on Loading), cash and pen intact. If you are kicked, the message should say the last server is still saving. *(join load retry, `Main.server.luau` join; `Persistence:load` "locked")*
- [ ] **Server hop.** Two devices/accounts: join a friend's server from another server immediately after leaving the first. Same expectation.
- [ ] **Shutdown.** Earn cash, then use Creator Hub "Shut down all servers". Rejoin: the cash earned in the last 30 s is still there. *(BindToClose → finalize, 25 s deadline)*
- [ ] **Offline income.** Leave for 10+ minutes, rejoin: Welcome-back amount appears and is about 10 min of income (cap 2 h). *(`Tycoon.offline`)*
- [ ] **Two sessions at once.** Same account in two servers (Studio cannot do this; use a phone + PC). The second should be kicked or wait, never both earning. *(lease)*

## B. Purchases (published private test place, only if you approved go-live; 8 min)

- [ ] Buy each pass once with test Robux; the benefit appears without rejoining. Rejoin: still there.
- [ ] Buy a Cash Pouch; cash rises once. Spam-close the purchase dialog during processing; never paid twice.
- [ ] Buy from the experience page's Store tab **before** joining, then join: the item is granted after load. *(processReceipt waits up to 120 s for the profile)*
- [ ] Unlock Next Zone when all zones are open: you get the stated fallback cash, never nothing.

## C. Multiplayer fairness (Studio, 2 clients, 6 min)

- [ ] Player 2 sees player 1's Static Puffs **faded**; only their own are solid and only their own zap them. *(new client fade in `Client.client.luau`)*
- [ ] Both players lasso the same Spark at once: only one gets it, no error in Output.
- [ ] Dash bump with bumps **off** in Settings for one player: they are never bumped.
- [ ] Friend bonus: two friends in one server each show +10% (needs real friended accounts; published place).
- [ ] Player leaves mid-round with Sparks in the parade: no errors; rejoin shows banked Sparks only.

## D. Abuse (Studio, 3 min)

- [ ] Press F6/F7/F4 (TestKit) in a **published** client: nothing happens (server refuses outside Studio).
- [ ] Mash the dash and every menu button for 10 s: no server errors, cash unchanged except for legitimate actions. *(rate limits in the Action handler)*
- [ ] Redeem LASSO twice: second says "Code already used".

## E. Phone performance (real phone, 5 min)

- [ ] Open the F8 overlay (Studio) or watch smoothness on a mid-range phone during a Spark Storm with 4 players: no long freezes, HUD buttons not covered by the thumbstick.
- [ ] Pen Plaza with 4 full pens visible plus a storm: still playable. *(up to 48 pen models + 54 herd creatures + rarity effects)*
- [ ] Reduced motion on: no bobbing statics, fewer particles.

## F. First 60 seconds with someone new (ask a younger player if you can, 5 min)

- [ ] Do not explain anything. Note when they first move (target ≤10 s), first catch (≤20 s), first bank (≤60 s).
- [ ] After the first bank, six side buttons appear at once (PEN, GIFT, CODES, REBIRTH, ZONES, SHOP). Watch whether they get distracted from catching. If yes, see idea 2 in BACKLOG ("Overnight ideas").
- [ ] Ask them what the money is for. If they can't say, the income caption/pointer needs to be louder.

## Static checks before every install

```
python3 tools/luau_risk_scan.py          # 0 HIGH expected
python3 tests/test_luau_risk_scan.py
python3 tools/run_checks.py              # full suite; needs .tools/luau
```
