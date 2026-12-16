"""Send build/install-spark.luau to Roblox Studio in pieces, then run it (Edit mode only).

execute_luau refuses very large code strings, so the installer's `entries` table is
staged into _G in chunks of about 150 KB, then the installer itself runs against the
staged table. The installer still preflights (including the place id), writes, reads
back every source by SHA256 and rolls back on any failure; this script only changes
how it is delivered.

Studio MCP sometimes loses a reply ("Target is not reachable") although the call ran
(seen 2026-12-15). So each chunk writes its entries by index, which makes sending it
twice harmless; after every chunk the staged count is read back, a chunk that did not
land is sent once more, and the installer runs only when all N slots are filled. If the
final reply is lost, read the installed sources back before assuming either outcome.

    python tools/studio_stage_install.py --studio-id ID [--work-dir DIR] [--dry-run]

--dry-run splits and checks the installer and prints the chunk plan without contacting
Studio. Never run this against a Studio in play mode, and never against a place other
than the owner's DEV place (see docs/GAME1_WORKFLOW_CORRECTION.md).
Self-test: tests/test_studio_stage_install.py (runs the generated Luau in the Luau VM).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INSTALLER = ROOT / "build" / "install-spark.luau"
CHUNK_BYTES = 150_000
HEAD_MARK = "local entries={\n"
TAIL_MARK = "\n}\nreturn installBuild("
# Each entry is {parts={...},class="X",source=[=[...]=],sha256="<hex>"}. Splitting only right
# after a sha256 field means text inside a source can never start a new entry, and a source
# ends at the first closing bracket of its level (as in Lua), so a check cannot run on into
# the next entry when a field is missing.
BOUNDARY = re.compile(r'(?<=sha256="[0-9a-f]{64}"\}),\n(?=\{parts=\{)')
ENTRY = re.compile(r'\{parts=\{[^{}]*\},class="\w+",source=\[(=*)\[(?:(?!\]\1\]).)*\]\1\],'
                   r'sha256="[0-9a-f]{64}"\}', re.S)
COUNT = "local n=0 for i=1,{total} do if t[i]~=nil then n+=1 end end return n"


def split_installer(text: str) -> tuple[str, list[str], str]:
    """Return (head, entries, tail): the code before the entries table, each entry, and the code after."""
    start = text.index(HEAD_MARK)
    end = text.rindex(TAIL_MARK)
    head, body, tail = text[:start], text[start + len(HEAD_MARK):end], text[end + 3:]
    entries = BOUNDARY.split(body)
    for i, e in enumerate(entries):
        if not ENTRY.fullmatch(e):
            raise ValueError(f"installer format changed: entry {i + 1} of {len(entries)} is not one whole "
                             "{parts=...,class=...,source=...,sha256=...} entry")
    return head, entries, tail


def group_entries(entries: list[str], limit: int = CHUNK_BYTES) -> list[list[int]]:
    """Group entry indices (0-based, in order) into chunks of at most `limit` bytes; an oversized entry goes alone."""
    groups: list[list[int]] = []
    cur: list[int] = []
    size = 0
    for i, e in enumerate(entries):
        if cur and size + len(e) > limit:
            groups.append(cur)
            cur, size = [], 0
        cur.append(i)
        size += len(e)
    if cur:
        groups.append(cur)
    return groups


def reset_script() -> str:
    return "_G.__sparkStage={} return 0"


def chunk_script(entries: list[str], indices: list[int], total: int) -> str:
    """Write entries into their 1-based slots and return how many of the `total` slots are filled."""
    lines = ["local t=_G.__sparkStage", "if type(t)~='table' then error('staging table missing: run the reset first') end"]
    lines += [f"t[{i + 1}]={entries[i]}" for i in indices]
    lines.append(COUNT.format(total=total))
    return "\n".join(lines)


def count_script(total: int) -> str:
    return "local t=_G.__sparkStage if type(t)~='table' then return -1 end\n" + COUNT.format(total=total)


def final_script(head: str, tail: str, total: int) -> str:
    """The installer itself, reading the staged table; it refuses to run unless exactly slots 1..total are filled."""
    return (head + "local entries=_G.__sparkStage\n_G.__sparkStage=nil\n"
            "assert(type(entries)=='table','staging missing')\n"
            f"for i=1,{total} do assert(entries[i]~=nil,'staging incomplete: entry '..i..' of {total} missing') end\n"
            f"do local k=0 for _ in pairs(entries) do k+=1 end assert(k=={total},'staging has extra entries') end\n"
            + tail)


def last_int(text: str) -> int | None:
    """The staged count a chunk or count call printed last, or None when the reply was lost or an error."""
    m = re.search(r"(-?\d+)\s*$", text.strip())
    return int(m.group(1)) if m else None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--studio-id")
    ap.add_argument("--work-dir", help="where the per-call JSON files go (default: a temp folder)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--timeout", type=float, default=240)
    args = ap.parse_args()

    text = INSTALLER.read_text(encoding="utf-8")
    head, entries, tail = split_installer(text)
    total = len(entries)
    groups = group_entries(entries)
    print(f"{INSTALLER.name}: {len(text) // 1024} KB, {total} entries, {len(groups)} chunks")
    if args.dry_run:
        for n, idx in enumerate(groups, 1):
            print(f"  chunk {n}: entries {idx[0] + 1}-{idx[-1] + 1}, {sum(len(entries[i]) for i in idx) // 1024} KB")
        return 0
    if not args.studio_id:
        ap.error("--studio-id is required unless --dry-run")

    work = Path(args.work_dir) if args.work_dir else Path(tempfile.mkdtemp(prefix="spark-stage-"))
    work.mkdir(parents=True, exist_ok=True)

    def run(code: str, label: str) -> str:
        path = work / f"stage_{label}.json"
        path.write_text(json.dumps({"studio_id": args.studio_id, "datamodel_type": "Edit", "code": code}), encoding="utf-8")
        # Game text holds "•", which broke a cp1252 pipe live: force UTF-8 and decode leniently.
        out = subprocess.run([sys.executable, str(ROOT / "tools" / "studio_mcp.py"), "execute_luau", "--args-file", str(path),
                              "--timeout", str(args.timeout)], capture_output=True, env=dict(os.environ, PYTHONIOENCODING="utf-8"))
        return ((out.stdout or b"") + (out.stderr or b"")).decode("utf-8", "replace").strip()

    reply = run(reset_script(), "reset")
    if last_int(reply) != 0 and last_int(run(count_script(total), "reset_check")) != 0:
        print(f"stopped: could not reset the staging table ({reply[-200:]}); nothing installed")
        return 1
    for n, idx in enumerate(groups, 1):
        want = idx[-1] + 1  # chunks go in order, so slots 1..want are filled after this one
        code = chunk_script(entries, idx, total)
        for attempt in (1, 2):
            reply = run(code, f"c{n}_{attempt}")
            got = last_int(reply)
            if got is None:  # reply lost or an error: ask again with a short call
                got = last_int(run(count_script(total), f"n{n}_{attempt}"))
            note = "" if last_int(reply) is not None else f" (reply: {reply[-160:]!r})"
            print(f"chunk {n}/{len(groups)} try {attempt}: {got}/{total} staged, want {want}{note}")
            if got == want:
                break
        else:
            run("_G.__sparkStage=nil return 0", "abort")
            print(f"stopped: chunk {n} could not be confirmed; nothing installed. Rerun to start over.")
            return 1
    print("install:", run(final_script(head, tail, total), "final")[-3000:])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
