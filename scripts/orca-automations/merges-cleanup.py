#!/usr/bin/env python3
"""Close terminal tabs left behind by finished runs of one Orca automation.

Default is a dry run. Pass --apply to close terminals.
Cleanup failures exit 0 so they never block an automation run.
Invalid command arguments exit nonzero.
"""
import argparse
import json
import subprocess
import sys

DONE_STATUSES = {"completed", "failed", "cancelled", "canceled", "error"}


def orca(*args):
    out = subprocess.run(["orca", *args, "--json"], capture_output=True, text=True, timeout=60)
    if out.returncode != 0:
        raise RuntimeError(f"orca {' '.join(args)} failed: {out.stderr.strip() or out.stdout.strip()}")
    data = json.loads(out.stdout)
    if not data.get("ok"):
        raise RuntimeError(f"orca {' '.join(args)} not ok: {out.stdout[:500]}")
    return data["result"]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--automation-id", required=True, help="Orca automation ID")
    parser.add_argument("--keep-run", type=int, action="append", default=[],
                        help="Run number whose pane must stay open. Repeat for multiple runs.")
    parser.add_argument("--apply", action="store_true", help="Close terminals instead of a dry run")
    args = parser.parse_args(argv)
    runs = orca("automations", "runs", "--id", args.automation_id)["runs"]

    # Only panes Orca recorded for this automation's finished runs.
    done_panes = {}
    for run in runs:
        pane = run.get("terminalPaneKey")
        if pane and run.get("status") in DONE_STATUSES:
            done_panes[pane] = run
    # Never touch panes tied to unfinished or explicitly protected runs.
    for run in runs:
        if run.get("status") not in DONE_STATUSES or run.get("runNumber") in args.keep_run:
            done_panes.pop(run.get("terminalPaneKey"), None)

    workspaces = {run["workspaceId"] for run in runs if run.get("workspaceId")}
    targets = []
    for workspace in workspaces:
        listing = orca("terminal", "list", "--worktree", f"id:{workspace}", "--include-visual-layouts")
        # The run title can appear only in the visual layout's tab metadata.
        tab_titles = {}

        def walk(node):
            if isinstance(node, dict):
                if "tabId" in node and "title" in node and "panes" in node:
                    tab_titles[node["tabId"]] = node["title"]
                for value in node.values():
                    walk(value)
            elif isinstance(node, list):
                for value in node:
                    walk(value)

        walk(listing.get("visualLayouts"))
        for terminal in listing["terminals"]:
            run = done_panes.get(f"{terminal['tabId']}:{terminal['leafId']}")
            # Reused panes lose the run title and must stay open.
            titles = (tab_titles.get(terminal["tabId"]), terminal.get("title"), terminal.get("paneTitle"))
            if run and run.get("title") and run["title"] in titles:
                targets.append((terminal, run))

    print(f"{'Closing' if args.apply else 'Would close'} {len(targets)} terminal(s):")
    failures = 0
    for terminal, run in sorted(targets, key=lambda item: item[1].get("runNumber", 0)):
        print(f"  run {run.get('runNumber')} [{run.get('status')}] {terminal['handle']}")
        if args.apply:
            try:
                orca("terminal", "close", "--terminal", terminal["handle"])
            except Exception as error:  # Keep going. Cleanup must not block the automation.
                failures += 1
                print(f"    FAILED: {error}")
    if failures:
        print(f"{failures} close(s) failed")


def run(argv=None):
    try:
        main(argv)
    except Exception as error:
        print(f"cleanup error (ignored): {error}")
    return 0


if __name__ == "__main__":
    sys.exit(run())
