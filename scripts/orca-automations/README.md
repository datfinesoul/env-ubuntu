# Orca automation cleanup

`merges-cleanup.py` closes terminals from finished runs of one Orca automation. It requires Python 3 and the `orca` CLI.

The default is a dry run. Supply the automation ID in the local automation command. Use `--keep-run` for runs whose terminals contain manual work. Repeat this option to protect multiple runs.

```bash
python3 scripts/orca-automations/merges-cleanup.py --automation-id <automation-id> --keep-run <run-number>
```

Review the dry-run output before you add `--apply`. The script closes a terminal only when its pane belongs to a finished run and its tab or pane title matches the run title. Panes from unfinished or protected runs remain open.

Cleanup errors print a message and return exit code 0. Invalid command arguments return a nonzero exit code. Keep automation IDs and protected run numbers in local commands, not in the shared script.

If your automation calls a script under `~/.config/orca-automations/`, update its local command to use this version. Supply its automation ID and protected run numbers.
