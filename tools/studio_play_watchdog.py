"""Deadline watchdog for an owner-approved, attended Studio play test (docs/GAME1_WORKFLOW_CORRECTION.md).

Runs as its own process, started BEFORE play begins, so the stop does not depend on the
agent taking another turn. It binds to one exact Studio (MCP studio_id + expected place id
+ Studio process id) and, at the deadline or when the stop file appears:

  1. checks the bound Studio still has the expected place (fails closed otherwise),
  2. sends the normal MCP stop (start_stop_play) unless Studio is already in Edit,
  3. verifies Edit mode for that studio_id via list_roblox_studios, retrying a few times,
  4. logs every step as JSON lines to --log.

It never kills a process (no force-kill fallback; a hung Studio is reported, not killed)
and never touches any other Studio. This is NOT the certified unattended supervisor
(tools/studio_supervisor.py); it is the bounded stop for an attended session.

    python tools/studio_play_watchdog.py --studio-id ID --place 127090454461830 --pid 1234 \
        --minutes 25 --log build/watchdog.jsonl --stop-file build/watchdog.stop
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import studio_mcp  # noqa: E402


def log(path: Path, event: str, **data) -> None:
    rec = {"utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "event": event, **data}
    with path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(rec) + "\n")
    print(json.dumps(rec), flush=True)


def pid_alive(pid: int) -> bool:
    import subprocess
    out = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/FO", "CSV", "/NH"], capture_output=True, text=True)
    return "RobloxStudioBeta" in out.stdout


def studio_state(session, studio_id: str) -> tuple[str | None, int | None]:
    text, _ = session.call("list_roblox_studios", {})
    try:
        studios = json.loads(text).get("studios", [])
    except json.JSONDecodeError:
        return None, None
    for s in studios:
        if s.get("id") == studio_id:
            return s.get("mode"), s.get("placeId")
    return None, None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--studio-id", required=True)
    ap.add_argument("--place", type=int, required=True)
    ap.add_argument("--pid", type=int, required=True)
    ap.add_argument("--minutes", type=float, required=True)
    ap.add_argument("--log", type=Path, required=True)
    ap.add_argument("--stop-file", type=Path, required=True)
    a = ap.parse_args()
    a.log.parent.mkdir(parents=True, exist_ok=True)
    deadline = time.monotonic() + a.minutes * 60
    log(a.log, "armed", studio_id=a.studio_id, place=a.place, pid=a.pid, minutes=a.minutes)
    reason = "deadline"
    while time.monotonic() < deadline:
        if a.stop_file.exists():
            reason = "stop-file"
            break
        if not pid_alive(a.pid):
            log(a.log, "studio-exited", pid=a.pid)
            return 0
        time.sleep(5)
    log(a.log, "stopping", reason=reason)
    try:
        with studio_mcp.Session(timeout=60) as s:
            mode, place = studio_state(s, a.studio_id)
            if place != a.place:
                log(a.log, "identity-mismatch", mode=mode, place=place)
                return 2
            if mode != "Edit":
                text, err = s.call("start_stop_play", {"studio_id": a.studio_id, "is_start": False})
                log(a.log, "stop-sent", reply=text[:200], error=err)
            for attempt in range(6):
                mode, place = studio_state(s, a.studio_id)
                if mode == "Edit":
                    log(a.log, "stopped-verified", attempt=attempt)
                    return 0
                time.sleep(5)
            log(a.log, "stop-unverified", mode=mode)
            return 3
    except Exception as e:  # noqa: BLE001 - every failure is logged, nothing is killed
        log(a.log, "watchdog-error", error=repr(e)[:300])
        return 4


if __name__ == "__main__":
    sys.exit(main())
