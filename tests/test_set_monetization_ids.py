"""Self-test for tools/set_monetization_ids.py against a temporary target.

The shipped MonetizationIds.luau must equal the tool's all-zero render (so the
generator and the committed file never drift), good input renders and compiles,
and bad input is refused without writing.
Usage: python tests/test_set_monetization_ids.py
"""
from pathlib import Path
import json
import platform
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import set_monetization_ids as tool  # noqa: E402

COMPILER = ROOT / ".tools" / "luau" / ("luau-compile.exe" if platform.system() == "Windows" else "luau-compile")


class Test(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())
        self.target = self.dir / "MonetizationIds.luau"
        self.target.write_text("ORIGINAL", encoding="utf-8")

    def run_tool(self, data, *extra):
        source = self.dir / "ids.json"
        source.write_text(data if isinstance(data, str) else json.dumps(data), encoding="utf-8")
        return tool.main([str(source), "--target", str(self.target), *extra])

    def test_committed_file_is_all_zero_render(self):
        zero = tool.render(tool.load({}))
        self.assertEqual(tool.TARGET.read_text(encoding="utf-8"), zero)

    def test_good_input(self):
        code = self.run_tool({"passes": {"vip": 123, "double": "456"}, "products": {"cash_s": 789}})
        self.assertEqual(code, 0)
        text = self.target.read_text(encoding="utf-8")
        self.assertIn("vip = 123", text)
        self.assertIn("double = 456", text)
        self.assertIn("cash_s = 789", text)
        self.assertIn("skip_zone = 0", text)
        if COMPILER.exists():
            self.assertEqual(subprocess.run([str(COMPILER), "--null", str(self.target)]).returncode, 0)

    def test_dry_run_writes_nothing(self):
        self.assertEqual(self.run_tool({"passes": {"vip": 1}}, "--dry-run"), 0)
        self.assertEqual(self.target.read_text(encoding="utf-8"), "ORIGINAL")

    def test_refusals(self):
        for bad in [{"passes": {"luck": 5}}, {"passes": {"vip": -1}}, {"passes": {"vip": 1.5}},
                    {"passes": {"vip": True}}, {"passes": {"vip": "rbx"}}, {"extra": {}},
                    {"passes": {"vip": 7}, "products": {"cash_s": 7}}, "not json", [1, 2]]:
            self.assertEqual(self.run_tool(bad), 1, bad)
            self.assertEqual(self.target.read_text(encoding="utf-8"), "ORIGINAL", bad)

    def test_template(self):
        path = self.dir / "t.json"
        self.assertEqual(tool.main([str(path), "--template"]), 0)
        self.assertEqual(json.loads(path.read_text())["products"]["skip_zone"], 0)
        self.assertEqual(tool.main([str(path), "--template"]), 1)


if __name__ == "__main__":
    result = unittest.main(exit=False, verbosity=1).result
    sys.exit(0 if result.wasSuccessful() else 1)
