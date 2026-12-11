"""Self-test for tools/luau_risk_scan.py (stdlib unittest; no Luau runtime needed).

Each rule gets a positive fixture (must fire) and a negative fixture (must stay
quiet), plus parser checks for Luau if-expressions and long brackets, and a
regression run over game/ that must report no HIGH findings.

Usage: python tests/test_luau_risk_scan.py
"""
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import luau_risk_scan as scan  # noqa: E402


def run(source: str, name: str = "Main.server.luau", folder: str = "ServerScriptService"):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / folder / name
        path.parent.mkdir(parents=True)
        path.write_text(source, encoding="utf-8")
        return scan.scan([path])


def rules(findings):
    return sorted({f.rule for f in findings})


class ParserTests(unittest.TestCase):
    def balance(self, source):
        tokens, _ = scan.tokenize(source)
        scan.build_blocks(tokens)
        return scan.build_blocks.unclosed

    def test_if_expression_does_not_open_a_block(self):
        src = "local a = if x then 1 else 2\nlocal function f(y)\n\treturn if y then (if y > 1 then 'a' else 'b') else 'c'\nend\n"
        self.assertEqual(self.balance(src), 0)

    def test_long_brackets_and_comments_are_skipped(self):
        src = "--[[ while true do end ]]\nlocal s = [==[ function if then ]==]\nlocal t = \"end end\" -- end\n"
        tokens, _ = scan.tokenize(src)
        self.assertEqual([t.value for t in tokens if t.kind == "kw"], ["local", "local"])
        self.assertEqual(self.balance(src), 0)

    def test_every_repo_luau_file_balances(self):
        files = [p for d in ("game", "src", "tests", "tools") for p in (ROOT / d).rglob("*.luau")]
        self.assertGreater(len(files), 50)
        for path in files:
            with self.subTest(path=path.name):
                self.assertEqual(self.balance(path.read_text(encoding="utf-8")), 0)


class RuleTests(unittest.TestCase):
    def test_unvalidated_remote_param(self):
        bad = "remote.OnServerEvent:Connect(function(player, amount)\n\tif not allow(player) then return end\n\tcash[player] += amount\nend)\n"
        good = "remote.OnServerEvent:Connect(function(player, amount)\n\tif not allow(player) then return end\n\tif type(amount) ~= 'number' then return end\n\tcash[player] += 1\nend)\n"
        self.assertIn("remote-unvalidated-param", rules(run(bad)))
        self.assertNotIn("remote-unvalidated-param", rules(run(good)))

    def test_validator_call_counts_as_validation(self):
        src = "local function onAction(player, payload)\n\tlocal claim = Service.receive(payload)\n\tif Rules.allow(player) then use(claim) end\nend\nAction.OnServerEvent:Connect(onAction)\n"
        self.assertEqual(rules(run(src)), [])

    def test_rate_limit(self):
        bad = "r.OnServerEvent:Connect(function(player, a)\n\tif type(a) ~= 'string' then return end\nend)\n"
        self.assertIn("remote-no-rate-limit", rules(run(bad)))
        good = bad.replace("\tif type", "\tif os.clock() - last[player] < 0.1 then return end\n\tif type")
        self.assertNotIn("remote-no-rate-limit", rules(run(good)))

    def test_remote_function_and_invoke_client(self):
        found = rules(run("rf.OnServerInvoke = function(player)\n\treturn rf:InvokeClient(player)\nend\n"))
        self.assertIn("remote-function-server", found)
        self.assertIn("invoke-client", found)

    def test_datastore_rules(self):
        bad = "local store = DataStoreService:GetDataStore('p')\nstore:SetAsync('k', 1)\n"
        found = rules(run(bad))
        self.assertIn("datastore-setasync", found)
        self.assertIn("datastore-no-pcall", found)
        self.assertIn("datastore-no-bindtoclose", found)
        good = ("local store = DataStoreService:GetDataStore('p')\n"
                "local ok = pcall(function() return store:UpdateAsync('k', function(v) return v end) end)\n"
                "game:BindToClose(function() end)\n")
        self.assertEqual(rules(run(good)), [])

    def test_memory_double_definition_is_not_a_call(self):
        src = "local store = {}\nfunction store:UpdateAsync(key, f) return f(nil) end\n"
        self.assertEqual(rules(run(src)), [])

    def test_receipt_shape(self):
        bad = "MarketplaceService.ProcessReceipt = function(info)\n\treturn Enum.ProductPurchaseDecision.PurchaseGranted\nend\n"
        self.assertIn("receipt-shape", rules(run(bad)))
        good = ("local function processReceipt(info)\n\tif not save() then return Enum.ProductPurchaseDecision.NotProcessedYet end\n"
                "\treturn Enum.ProductPurchaseDecision.PurchaseGranted\nend\nMarketplaceService.ProcessReceipt = processReceipt\n")
        self.assertNotIn("receipt-shape", rules(run(good)))

    def test_loop_without_yield(self):
        self.assertIn("loop-no-yield", rules(run("while true do\n\tstep()\nend\n")))
        self.assertNotIn("loop-no-yield", rules(run("while true do\n\tstep()\n\ttask.wait(1)\nend\n")))
        self.assertNotIn("loop-no-yield", rules(run("while true do\n\tif done() then break end\nend\n")))
        self.assertIn("loop-no-yield", rules(run("repeat\n\tstep()\nuntil false\n")))
        # a break inside a nested loop does not end the outer one
        self.assertIn("loop-no-yield", rules(run("while true do\n\tfor i = 1, 3 do break end\nend\n")))

    def test_server_render_stepped(self):
        self.assertIn("server-render-stepped", rules(run("RunService.RenderStepped:Connect(f)\n")))
        self.assertNotIn("server-render-stepped",
                         rules(run("RunService.RenderStepped:Connect(f)\n", "C.client.luau", "StarterPlayer")))

    def test_connect_in_loop_and_remote(self):
        self.assertIn("connect-in-loop", rules(run("for _, p in ipairs(ps) do\n\tp.Changed:Connect(f)\nend\n")))
        src = ("r.OnServerEvent:Connect(function(player, a)\n\tif not allow(player) or type(a) ~= 'string' then return end\n"
               "\tplayer.CharacterAdded:Connect(f)\nend)\n")
        self.assertIn("connect-in-remote", rules(run(src)))

    def test_client_sends_value(self):
        client = ("StarterPlayer", "C.client.luau")
        self.assertIn("client-sends-value", rules(run("Remote:FireServer('Buy', {cash = cash})\n", client[1], client[0])))
        self.assertNotIn("client-sends-value", rules(run("Remote:FireServer('TestKit', {op = 'cash'})\n", client[1], client[0])))

    def test_deprecated_api(self):
        found = run("wait(1)\nspawn(f)\nlocal p = Instance.new('Part', workspace)\nx:connect(f)\ny:Remove()\ntask.wait(1)\n")
        self.assertEqual(sum(1 for f in found if f.rule == "deprecated-api"), 5)

    def test_suppression_comment(self):
        src = "-- risk-scan: ignore datastore-setasync, datastore-no-pcall\nstore:SetAsync('k', 1)\ngame:BindToClose(function() end)\n"
        self.assertEqual(rules(run(src)), [])


class RepoRegression(unittest.TestCase):
    def test_game_has_no_high_findings(self):
        high = [f for f in scan.scan([ROOT / "game"]) if f.severity == "HIGH"]
        self.assertEqual(high, [], "\n".join(f"{f.file}:{f.line} {f.rule}" for f in high))


if __name__ == "__main__":
    unittest.main(verbosity=1)
