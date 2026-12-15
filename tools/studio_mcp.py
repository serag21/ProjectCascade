"""Minimal stdio client for Roblox Studio's built-in MCP server (StudioMCP.exe).

Lets an agent session that does not have the Studio MCP registered still call its
tools, one call per process run. Read-only tools are safe; tools that change the
place (execute_luau, multi_edit, save_place, start_stop_play...) follow the rules in
AGENTS.md and docs/GAME1_WORKFLOW_CORRECTION.md (no play mode without the owner's
permission for that task).

    python tools/studio_mcp.py list_roblox_studios
    python tools/studio_mcp.py get_studio_state '{"studio_id": "..."}'
    python tools/studio_mcp.py execute_luau --args-file call.json
    python tools/studio_mcp.py --list-tools

Output: the tool result's text content (images are saved to --image-dir).
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import threading
import time
from pathlib import Path

LAUNCHER = Path(os.environ.get("LOCALAPPDATA", "")) / "Roblox" / "mcp.bat"


class Client:
    def __init__(self, timeout: float):
        self.timeout = timeout
        self.proc = subprocess.Popen(
            ["cmd.exe", "/c", str(LAUNCHER)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.PIPE, bufsize=0)
        self.next_id = 0
        self.lines: list[str] = []
        self.cv = threading.Condition()
        threading.Thread(target=self._reader, daemon=True).start()
        threading.Thread(target=self._drain_err, daemon=True).start()

    def _reader(self):
        for raw in self.proc.stdout:
            with self.cv:
                self.lines.append(raw.decode("utf-8", "replace"))
                self.cv.notify_all()

    def _drain_err(self):
        for _ in self.proc.stderr:
            pass

    def send(self, msg: dict):
        self.proc.stdin.write((json.dumps(msg) + "\n").encode("utf-8"))
        self.proc.stdin.flush()

    def request(self, method: str, params: dict | None = None) -> dict:
        self.next_id += 1
        rid = self.next_id
        self.send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}})
        deadline = time.monotonic() + self.timeout
        with self.cv:
            while True:
                for i, line in enumerate(self.lines):
                    try:
                        msg = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if msg.get("id") == rid:
                        del self.lines[i]
                        return msg
                left = deadline - time.monotonic()
                if left <= 0:
                    raise TimeoutError(f"{method}: no reply in {self.timeout:.0f} s")
                self.cv.wait(left)

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(5)
        except Exception:
            self.proc.kill()  # only the StudioMCP bridge this script started


class Session:
    """One initialized StudioMCP bridge for several tool calls (use as a context manager)."""

    def __init__(self, timeout: float = 120):
        self.client = Client(timeout)
        init = self.client.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                                  "clientInfo": {"name": "cascade-studio-cli", "version": "1"}})
        if "error" in init:
            self.client.close()
            raise RuntimeError(f"StudioMCP initialize failed: {init['error']}")
        self.client.send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def call(self, tool: str, arguments: dict) -> tuple[str, bool]:
        """Return (text content, is_error)."""
        res = self.client.request("tools/call", {"name": tool, "arguments": arguments})
        if "error" in res:
            return json.dumps(res["error"]), True
        result = res["result"]
        text = "\n".join(p["text"] for p in result.get("content", []) if p.get("type") == "text")
        return text, bool(result.get("isError"))

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.client.close()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("tool", nargs="?")
    ap.add_argument("args", nargs="?", default="{}")
    ap.add_argument("--args-file")
    ap.add_argument("--list-tools", action="store_true")
    ap.add_argument("--timeout", type=float, default=120)
    ap.add_argument("--image-dir", default=".")
    a = ap.parse_args()
    c = Client(a.timeout)
    try:
        init = c.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                        "clientInfo": {"name": "cascade-studio-cli", "version": "1"}})
        if "error" in init:
            print(json.dumps(init["error"]), file=sys.stderr)
            return 2
        c.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        if a.list_tools:
            for t in c.request("tools/list")["result"]["tools"]:
                print(t["name"])
            return 0
        args = json.loads(Path(a.args_file).read_text("utf-8") if a.args_file else a.args)
        res = c.request("tools/call", {"name": a.tool, "arguments": args})
        if "error" in res:
            print(json.dumps(res["error"], indent=1))
            return 1
        result = res["result"]
        n = 0
        for part in result.get("content", []):
            if part.get("type") == "text":
                print(part["text"])
            elif part.get("type") == "image":
                n += 1
                ext = part.get("mimeType", "image/png").split("/")[-1]
                Path(a.image_dir).mkdir(parents=True, exist_ok=True)
                out = Path(a.image_dir) / f"studio_{int(time.time())}_{n}.{ext}"
                out.write_bytes(base64.b64decode(part["data"]))
                print(f"[image saved: {out}]")
        return 1 if result.get("isError") else 0
    finally:
        c.close()


if __name__ == "__main__":
    sys.exit(main())
