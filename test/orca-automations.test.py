#!/usr/bin/env python3
"""Test cleanup with fake Orca responses. Never contact the real CLI."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/orca-automations/merges-cleanup.py"
spec = importlib.util.spec_from_file_location("orca_cleanup", SCRIPT)
cleanup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cleanup)


def fixture_run(number=1, status="completed", pane="tab:leaf", title="Merges run 1"):
    return {"runNumber": number, "status": status, "terminalPaneKey": pane,
            "title": title, "workspaceId": "workspace"}


def fixture_listing(title="Merges run 1"):
    return {"terminals": [{"tabId": "tab", "leafId": "leaf", "handle": "terminal"}],
            "visualLayouts": {"children": [{"tabId": "tab", "title": title, "panes": []}]}}


class CleanupTests(unittest.TestCase):
    def invoke(self, runs=None, listing=None, flags=(), close_error=False):
        calls = []

        def fake_orca(*args):
            calls.append(args)
            if args[:2] == ("automations", "runs"):
                return {"runs": runs if runs is not None else [fixture_run()]}
            if args[:2] == ("terminal", "list"):
                return listing if listing is not None else fixture_listing()
            if args[:2] == ("terminal", "close"):
                if close_error:
                    raise RuntimeError("close failed")
                return {}
            self.fail(f"Unexpected Orca call: {args}")

        output = io.StringIO()
        with patch.object(cleanup, "orca", side_effect=fake_orca), contextlib.redirect_stdout(output):
            status = cleanup.run(["--automation-id", "test-automation", *flags])
        self.assertEqual(status, 0)
        return calls, output.getvalue()

    def test_default_dry_run(self):
        calls, output = self.invoke()
        self.assertEqual(calls[0], ("automations", "runs", "--id", "test-automation"))
        self.assertIn("Would close 1 terminal(s)", output)
        self.assertFalse(any(call[:2] == ("terminal", "close") for call in calls))

    def test_apply(self):
        calls, output = self.invoke(flags=["--apply"])
        self.assertIn(("terminal", "close", "--terminal", "terminal"), calls)
        self.assertIn("Closing 1 terminal(s)", output)

    def test_all_finished_statuses(self):
        for status in cleanup.DONE_STATUSES:
            with self.subTest(status=status):
                _, output = self.invoke(runs=[fixture_run(status=status)])
                self.assertIn("Would close 1 terminal(s)", output)

    def test_unfinished_run_protects_shared_pane(self):
        _, output = self.invoke(runs=[fixture_run(), fixture_run(number=2, status="running")])
        self.assertIn("Would close 0 terminal(s)", output)

    def test_protected_run_protects_shared_pane(self):
        _, output = self.invoke(runs=[fixture_run(), fixture_run(number=2)],
                                flags=["--keep-run", "1", "--keep-run", "99"])
        self.assertIn("Would close 0 terminal(s)", output)

    def test_reused_title_is_not_closed(self):
        _, output = self.invoke(listing=fixture_listing(title="Manual work"))
        self.assertIn("Would close 0 terminal(s)", output)

    def test_missing_title_is_not_closed(self):
        _, output = self.invoke(runs=[fixture_run(title=None)], listing=fixture_listing(title=None))
        self.assertIn("Would close 0 terminal(s)", output)

    def test_pane_title_is_accepted(self):
        listing = fixture_listing(title="Other tab")
        listing["terminals"][0]["paneTitle"] = "Merges run 1"
        _, output = self.invoke(listing=listing)
        self.assertIn("Would close 1 terminal(s)", output)

    def test_unknown_pane_is_not_closed(self):
        _, output = self.invoke(runs=[fixture_run(pane="other:leaf")])
        self.assertIn("Would close 0 terminal(s)", output)

    def test_close_errors_do_not_block_cleanup(self):
        _, output = self.invoke(flags=["--apply"], close_error=True)
        self.assertIn("1 close(s) failed", output)

    def test_cli_failure_is_nonblocking(self):
        output = io.StringIO()
        with patch.object(cleanup, "orca", side_effect=RuntimeError("unavailable")):
            with contextlib.redirect_stdout(output):
                self.assertEqual(cleanup.run(["--automation-id", "test-automation"]), 0)
        self.assertIn("cleanup error (ignored): unavailable", output.getvalue())

    def test_invalid_arguments_fail_before_orca(self):
        for args in ([], ["--automation-id", "test", "--keep-run", "invalid"],
                     ["--automation-id", "test", "--unknown"]):
            with self.subTest(args=args), patch.object(cleanup, "orca") as mock_orca:
                with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as error:
                    cleanup.run(args)
                self.assertEqual(error.exception.code, 2)
                mock_orca.assert_not_called()

    def test_orca_command_and_json_response(self):
        response = subprocess.CompletedProcess([], 0, json.dumps({"ok": True, "result": {"runs": []}}), "")
        with patch.object(cleanup.subprocess, "run", return_value=response) as mock_run:
            self.assertEqual(cleanup.orca("automations", "runs"), {"runs": []})
        mock_run.assert_called_once_with(["orca", "automations", "runs", "--json"],
                                         capture_output=True, text=True, timeout=60)

    def test_orca_rejects_failed_responses(self):
        for response in (subprocess.CompletedProcess([], 1, "", "failed"),
                         subprocess.CompletedProcess([], 0, '{"ok": false}', "")):
            with patch.object(cleanup.subprocess, "run", return_value=response):
                with self.assertRaises(RuntimeError):
                    cleanup.orca("automations", "runs")


if __name__ == "__main__":
    unittest.main()
