"""Offline tests for tools/studio_play_watchdog.py with a fake MCP session; never starts Studio.

The watchdog's live stop path was verified once in Studio on 2026-12-14
(docs/qa/studio-20261214/watchdog.jsonl); these tests pin its decisions.
"""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
spec = importlib.util.spec_from_file_location("studio_play_watchdog", ROOT / "tools/studio_play_watchdog.py")
watchdog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watchdog)

STUDIO, PLACE = "studio-under-test", 127090454461830


class FakeSession:
    """Answers list_roblox_studios from a script of (mode, place) states; records every call."""

    def __init__(self, states, fail=False):
        self.states, self.fail, self.calls = list(states), fail, []

    def __enter__(self):
        if self.fail:
            raise OSError("MCP unreachable")
        return self

    def __exit__(self, *exc):
        return False

    def call(self, tool, args):
        self.calls.append((tool, args))
        if tool == "list_roblox_studios":
            mode, place = self.states.pop(0) if len(self.states) > 1 else self.states[0]
            return json.dumps({"studios": [{"id": "other-studio", "mode": "Play", "placeId": PLACE},
                                           {"id": STUDIO, "mode": mode, "placeId": place}]}), False
        if tool == "start_stop_play":
            return "Game Stopped", False
        raise AssertionError("unexpected tool " + tool)


class Tests(unittest.TestCase):
    def run_watchdog(self, session, pid_alive=True):
        tmp = Path(tempfile.mkdtemp())
        stop = tmp / "watchdog.stop"
        stop.touch()  # stop immediately instead of waiting for the deadline
        logfile = tmp / "watchdog.jsonl"
        argv = ["watchdog", "--studio-id", STUDIO, "--place", str(PLACE), "--pid", "4242",
                "--minutes", "1", "--log", str(logfile), "--stop-file", str(stop)]
        with mock.patch.object(sys, "argv", argv), \
                mock.patch.object(watchdog.studio_mcp, "Session", lambda timeout=60: session), \
                mock.patch.object(watchdog, "pid_alive", lambda pid: pid_alive), \
                mock.patch.object(watchdog.time, "sleep", lambda s: None), \
                mock.patch("subprocess.run", side_effect=AssertionError("watchdog must not run processes")), \
                contextlib.redirect_stdout(io.StringIO()):
            code = watchdog.main()
        events = [json.loads(line)["event"] for line in logfile.read_text(encoding="utf-8").splitlines()]
        return code, events

    def stops_sent(self, session):
        return [args for tool, args in session.calls if tool == "start_stop_play"]

    def test_play_is_stopped_and_verified(self):
        session = FakeSession([("Play", PLACE), ("Play", PLACE), ("Edit", PLACE)])
        code, events = self.run_watchdog(session)
        self.assertEqual(code, 0)
        self.assertEqual(events, ["armed", "stopping", "stop-sent", "stopped-verified"])
        self.assertEqual(self.stops_sent(session), [{"studio_id": STUDIO, "is_start": False}])

    def test_wrong_place_fails_closed_without_stopping(self):
        session = FakeSession([("Play", 999)])
        code, events = self.run_watchdog(session)
        self.assertEqual(code, 2)
        self.assertEqual(events[-1], "identity-mismatch")
        self.assertEqual(self.stops_sent(session), [])

    def test_missing_studio_fails_closed(self):
        session = FakeSession([(None, None)])
        code, events = self.run_watchdog(session)
        self.assertEqual(code, 2)
        self.assertEqual(self.stops_sent(session), [])

    def test_already_in_edit_sends_no_stop(self):
        session = FakeSession([("Edit", PLACE)])
        code, events = self.run_watchdog(session)
        self.assertEqual(code, 0)
        self.assertEqual(events, ["armed", "stopping", "stopped-verified"])
        self.assertEqual(self.stops_sent(session), [])

    def test_unverified_stop_is_reported_not_killed(self):
        session = FakeSession([("Play", PLACE)])
        code, events = self.run_watchdog(session)
        self.assertEqual(code, 3)
        self.assertEqual(events[-1], "stop-unverified")
        self.assertEqual(len(self.stops_sent(session)), 1)

    def test_mcp_error_is_logged(self):
        code, events = self.run_watchdog(FakeSession([("Play", PLACE)], fail=True))
        self.assertEqual(code, 4)
        self.assertEqual(events[-1], "watchdog-error")

    def test_studio_exit_ends_watch_without_mcp(self):
        session = FakeSession([("Play", PLACE)])
        tmp = Path(tempfile.mkdtemp())
        argv = ["watchdog", "--studio-id", STUDIO, "--place", str(PLACE), "--pid", "4242",
                "--minutes", "1", "--log", str(tmp / "w.jsonl"), "--stop-file", str(tmp / "never.stop")]
        with mock.patch.object(sys, "argv", argv), \
                mock.patch.object(watchdog.studio_mcp, "Session", lambda timeout=60: session), \
                mock.patch.object(watchdog, "pid_alive", lambda pid: False), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(watchdog.main(), 0)
        self.assertEqual(session.calls, [])


if __name__ == "__main__":
    unittest.main()
