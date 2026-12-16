"""Self-test for tools/studio_stage_install.py (chunked delivery of the Studio installer).

Runs the generated reset, chunk and final scripts in the real Luau VM (.tools/luau),
one pcall per simulated execute_luau call sharing _G, against a synthetic installer:
- the staged table rebuilds every entry, in order, byte for byte;
- a chunk sent twice (a lost reply, then the retry) changes nothing;
- a missing chunk stops the install before installBuild runs;
- a changed installer format is refused before anything is sent.
When build/install-spark.luau exists it is split too, and must match its manifest.
Never contacts Studio.

Usage: python tests/test_studio_stage_install.py
"""
from pathlib import Path
import importlib.util
import json
import platform
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LUAU = ROOT / ".tools" / "luau" / ("luau.exe" if platform.system() == "Windows" else "luau")
_spec = importlib.util.spec_from_file_location("studio_stage_install", ROOT / "tools" / "studio_stage_install.py")
stage = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(stage)

HEX = "0123456789abcdef" * 4
SOURCES = [
    "return 1",
    'local s = "sha256 text"\n-- looks like a boundary: ,\n{parts={"X"}}\nreturn s',
    "local t = {[1]=2}\nreturn t[1] -- ]] and ]=] inside a level-2 string",
    "x" * 900,
    "return 'last'",
]


def entry(i: int, source: str) -> str:
    eq = "==" if "]=]" in source else "="
    return (f'{{parts={{"ReplicatedStorage","Spark","M{i}"}},class="ModuleScript",'
            f'source=[{eq}[\n{source}\n]{eq}],sha256="{HEX}"}}')


def installer(entries: list[str]) -> str:
    head = ("local function installBuild(env,entries,placeId)\n"
            "\tlocal out={} for i,e in ipairs(entries) do out[i]=e.parts[3]..':'..#e.source end\n"
            "\treturn 'installed '..#entries..' '..table.concat(out,',')..' place '..placeId\n"
            "end\n")
    return head + "local entries={\n" + ",\n".join(entries) + "\n}\nreturn installBuild({game=nil},entries,4242)\n"


# A long string drops the newline right after its opening bracket: each source gains one trailing "\n".
EXPECTED = "installed 5 " + ",".join(f"M{i}:{len(s) + 1}" for i, s in enumerate(SOURCES)) + " place 4242"


def run_calls(codes: list[str]) -> list[tuple[bool, str]]:
    """Run each code string as one execute_luau call (shared _G) and return (ok, result) per call."""
    # The Luau CLI's _G is read-only; Studio's is one writable table shared by every call.
    parts = ["local _G = {}"]
    for i, code in enumerate(codes):
        parts.append(f"do local ok,res=pcall(function()\n{code}\nend) print('@@{i}', ok, tostring(res)) end")
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "calls.luau"
        path.write_text("\n".join(parts) + "\n", encoding="utf-8")
        out = subprocess.run([str(LUAU), str(path)], capture_output=True, text=True, encoding="utf-8", timeout=60)
    if out.returncode != 0:
        raise AssertionError(f"luau failed: {out.stdout}{out.stderr}")
    results = []
    for line in out.stdout.splitlines():
        if line.startswith("@@"):
            _, ok, res = line.split("\t", 2)
            results.append((ok == "true", res))
    if len(results) != len(codes):
        raise AssertionError(f"expected {len(codes)} results, got {out.stdout!r}")
    return results


@unittest.skipUnless(LUAU.exists(), "Luau VM not installed in .tools/luau")
class Tests(unittest.TestCase):
    def setUp(self):
        self.entries = [entry(i, s) for i, s in enumerate(SOURCES)]
        self.text = installer(self.entries)
        self.head, self.split, self.tail = stage.split_installer(self.text)
        self.groups = stage.group_entries(self.split, limit=300)

    def scripts(self, order):
        total = len(self.split)
        return ([stage.reset_script()] + [stage.chunk_script(self.split, self.groups[g], total) for g in order]
                + [stage.final_script(self.head, self.tail, total)])

    def test_split_round_trip(self):
        self.assertEqual(self.split, self.entries)
        self.assertEqual(self.head + stage.HEAD_MARK + ",\n".join(self.split) + "\n}\n" + self.tail, self.text)

    def test_groups_keep_order_and_limit(self):
        self.assertGreater(len(self.groups), 2)
        self.assertEqual([i for g in self.groups for i in g], list(range(len(self.split))))
        for g in self.groups:
            self.assertTrue(len(g) == 1 or sum(len(self.split[i]) for i in g) <= 300)

    def test_format_change_is_refused(self):
        broken = self.text.replace(f',sha256="{HEX}"}}', "}", 1)
        with self.assertRaises(ValueError):
            stage.split_installer(broken)
        with self.assertRaises(ValueError):
            stage.split_installer(self.text.replace('class="ModuleScript",', "", 1))

    def test_staged_install_matches_original(self):
        results = run_calls(self.scripts(range(len(self.groups))))
        self.assertEqual(results[0], (True, "0"))
        counts = [int(r[1]) for r in results[1:-1]]
        self.assertEqual(counts, [g[-1] + 1 for g in self.groups])
        self.assertEqual(results[-1], (True, EXPECTED))
        # The original, unchunked installer gives the same answer.
        self.assertEqual(run_calls([self.text])[0], (True, EXPECTED))

    def test_resent_chunk_is_harmless(self):
        order = [0, 1, 1, *range(2, len(self.groups))]
        results = run_calls(self.scripts(order))
        self.assertEqual(results[2][1], results[3][1], "re-sending a chunk leaves the count unchanged")
        self.assertEqual(results[-1], (True, EXPECTED))

    def test_missing_chunk_stops_before_install(self):
        results = run_calls(self.scripts([0, *range(2, len(self.groups))]))
        ok, res = results[-1]
        self.assertFalse(ok)
        self.assertIn("staging incomplete", res)
        self.assertNotIn("installed", res)

    def test_count_and_reply_parsing(self):
        results = run_calls([stage.count_script(5), stage.reset_script(), stage.count_script(5)])
        self.assertEqual([r[1] for r in results], ["-1", "0", "0"])
        self.assertEqual(stage.last_int("12\n"), 12)
        self.assertIsNone(stage.last_int("Target is not reachable"))

    @unittest.skipUnless(stage.INSTALLER.exists(), "build/install-spark.luau not built")
    def test_real_installer_splits_like_its_manifest(self):
        text = stage.INSTALLER.read_text(encoding="utf-8")
        head, entries, tail = stage.split_installer(text)
        manifest = json.loads((stage.INSTALLER.parent / "spark-manifest.json").read_text(encoding="utf-8"))
        files = manifest if isinstance(manifest, list) else manifest.get("entries")
        self.assertEqual(len(entries), len(files))
        self.assertTrue(tail.startswith("return installBuild("))
        for e in entries:
            self.assertLessEqual(len(e), stage.CHUNK_BYTES * 2, "one entry far larger than a chunk")


if __name__ == "__main__":
    unittest.main()
