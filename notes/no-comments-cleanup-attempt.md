# No-comments cleanup attempt (shelved)

Status: shelved attempt for future reference.
Date of this note: 2026-12-29.
The owner is not satisfied with the outcome so far.
Do not treat this note as an instruction to resume the work.

## Goal

Delete comments from owned Bash and Python code in this repository.
Use only the installed `ast-grep` command to find comments.
Do not write a custom comment parser or scanner.
Classify each comment as kill, keep, encode, or hold.
Kill narration, banners, commented-out code, and workaround text.
Keep license headers, public API documentation, docstrings, generated-file notices, and machine-read directives.
Treat linter directives as code.
Encode a constraint in code before you delete the comment that states the constraint.
Delete the comment after the encoding exists, or after the owner approves the loss.

## Repository facts at the start

- `ast-grep` version: 0.51.4.
- Test command: `./test/run.bash`.
- Test needs: `jq` and `shellcheck`.
- No formatter exists in the repo.
- `.editorconfig` sets tab indent for `*.bash` files.
- `.shellcheckrc` enables extra ShellCheck checks.
- The repo has no root submodules and no `.gitmodules` file.
- Vendored content sits under `homelander/_home/.vim/pack/` (2,383 tracked files).
- Generated content sits under `homelander/_home/.config/base16-shell/` (72 `.sh` files).
- Exclude both vendored and generated trees from every scan.
- Owned code size by line count: `sh` 9,233, `bash` 6,524, `py` 1,971.
- Owned scope for Bash scans:

```text
bootstrap.bash homelander.bash render.bash pi-settings.bash homelinker.bash machine.bash _core.bash mac-bootstrap.bash functions scripts test installers dev homelander/.bashrc homelander/.bash_profile homelander/.bash_logout
```

- Owned scope for Python scans: `dev scripts test .pi/skills`.
- Extensionless files return no ast-grep matches.
- Exclude extensionless files from the scope.

## ast-grep proof

The agent tested ast-grep on sample Bash and Python files before the proposal.
The samples held a string with a `#` character and a docstring.
Results:

- Bash scan matched real comments only.
- Python scan matched real comments only.
- Strings with `#` or `"""` did not match.
- Python docstrings did not match because Python parses a docstring as a string expression.
- The Bash shebang does match `kind: comment`.
- A ShellCheck directive does match `kind: comment`.
- A `fix: ''` rewrite leaves an empty line for each deleted full-line comment.
- `.sh` files detect as Bash.
- Extensionless files return an empty result.

Basic scan rule for Bash:

```yaml
id: find-comments-bash
language: Bash
rule:
  kind: comment
```

Use the same shape with `language: Python` for Python files.
Use JSON output for scans:

```bash
ast-grep scan -r <rule-file> --json=compact <owned-paths>
```

## Attempt 1: per-line exact-text rules (failed)

The agent classified comments one line at a time.
The agent built one temp rule per verdict group.
Each rule used `kind: comment`, an anchored exact-text `regex`, and `fix: ''`.
The owner ran the commented-code group in interactive mode.
The diff in `installers/vim.manual.bash` showed the failure.
The pass deleted the first two lines of a commented-out `apt-get` command.
The pass left the continuation lines (`# libncurses5-dev \`, and more) in place.
Cause: the head lines matched commented-code, and the continuation lines fell into narration.
The narration group had not run yet.
The pass also left blank lines from `fix: ''`.
Lesson: classify by contiguous comment block, not by single line.
Lesson: exact-text rules are context-free, so one text can leak across groups.

## Attempt 2: block-consistent rules, applied with `-U`

The agent rebuilt the rules by contiguous comment block.
A block with one commented-code line went wholly to commented-code.
A block with one constraint line went wholly to hold.
The owner applied all groups at once with `-U` (no input) for later review.

```bash
ast-grep scan -r /tmp/no-comments/rules/bash-banner.yml -U $B
ast-grep scan -r /tmp/no-comments/rules/bash-todo.yml -U $B
ast-grep scan -r /tmp/no-comments/rules/bash-commented-code.yml -U $B
ast-grep scan -r /tmp/no-comments/rules/bash-narration.yml -U $B
ast-grep scan -r /tmp/no-comments/rules/python-banner.yml -U $P
ast-grep scan -r /tmp/no-comments/rules/python-narration.yml -U $P
```

`$B` and `$P` held the owned Bash and Python path lists from the scan scope above.
Result of that pass: 91 files changed, 564 deletions, 39 additions.
The agent then inspected the diff and found real problems (see Problems found).

## Problems found in Attempt 2

1. `scripts/markdown-table.bash` broke.
   The `print_help()` function reads leading `#` lines from `$0` with `sed`.
   The pass deleted the help text, so `--help` printed nothing.
2. `scripts/history-compression.bash` broke the same way.
   Its `--help` path runs `sed -n '2,/^$/p' "$0"`.
   After the pass, `--help` printed `set -euo pipefail`.
   Note: this help output was already broken before the pass, because line 2 is `set -euo pipefail` and line 3 is blank.
3. `scripts/usb-backup/01-setup-disk.sh` lost its safety header.
   The deleted text said the script is one-time and destructive, and that undo is impossible.
   The word list for constraints did not include destructive or irreversible.
4. `functions/gs.bash` lost a useful specification block.
   The traversal comment lists the `_gs` directories in order, with one concrete example path per level.
   A numbered list plus a concrete example marks a specification, not narration.
5. The pass deleted URL rationale comments. The reason for several workarounds is now missing.
   Example: a StackOverflow link that explains a Bash 3.2 `source` limitation.
6. Inline comment deletion left trailing whitespace on 26 code lines.
7. Bare `#` separator lines stayed behind as stray lines (11 cases).
   Cause: bare `#` texts were excluded from exact-text rules to avoid leaks from test files.
8. `fix: ''` left one empty line per deleted full-line comment.
   A cleanup script deleted exactly the blank lines that git diff showed as added.
   That script parsed `git diff -U0`, collected added empty lines by new-file line number, and deleted those lines from the working tree.
   The script lived in `/tmp/no-comments/cleanup_blank.py` and was not committed.

Good results in Attempt 2:

- No deleted line contained must, never, do not, required, always, or otherwise.
- Shebangs, ShellCheck directives, and the USB serial constraint block stayed intact.
- `installers/vim.manual.bash` deleted cleanly as one block.

## Attempt 3: revised classification and range application

The agent changed the method in four ways.

First, classify by contiguous block.
A block is a run of comment lines on adjacent lines in one file.
Keep-category lines (shebang, ShellCheck directive, modeline) split blocks and never enter a block.

Second, hold a whole block if any line in the block holds.
Block priority: hold, then todo, then banner, then commented-code, then narration.
File-level holds override the block rules:

- Hold every comment in test files (`*.test.bash`, `*.test.py`) as test-spec.
- Hold every comment in `scripts/markdown-table.bash` and `scripts/history-compression.bash` as self-read help.
- Hold every comment in `scripts/orca-automations/merges-cleanup.py` as constraint.
- Hold every comment in `.pi/skills/ste100/scripts/ste-lint.py` as constraint/design.

Third, expand the hold signals.
Hold a block if any line matches one signal:

- Constraint words: never, must, do not, don't, required, otherwise, always, only, avoid
- Warning words: warning, destructive, irreversible, danger, caution
- A URL (`http://` or `https://`)
- Example markers: example, e.g., for example
- An ordered list item at the start of the comment text (`1.`, `2.`, and so on)
- Rationale words: because, since, so that, in order to
- Contract markers: `$@`, `$1`, returns, an argument phrase
- The word NOTE
- The word order

Fourth, apply deletions by ast-grep byte ranges, per occurrence, not per text.
For each killed comment node, read the JSON `byteOffset` range and check the bytes match the node text.
If only whitespace precedes the comment on its line, delete the full line including the newline.
If code precedes the comment on its line, delete the comment and the spaces or tabs before it, up to the end of the line.
Apply edits in descending offset order per file.
This method deletes blank-line leftovers, trailing whitespace, and stray bare `#` lines inside killed blocks.
It also deletes text-collision leaks between files.

## Two tracks decided after Attempt 2

Track 1 is the one-time bulk cleanup described in Attempt 3.
Track 2 is the going-forward process for new comments.
Track 2 has two parts:

- A gate test in the repo test suite (committed, see below).
- Manual interactive ast-grep review on single changed files, in a real terminal, never through a pipe.

Interactive command for one file (Track 2 manual review):

```bash
ast-grep scan -r <temp-rule> -i <one-owned-file>
```

## Track 2 artifacts (committed)

Commit `ba37c900` (“save tracks”) holds exactly three new files:

- `test/no-comments.test.bash` — wrapper, runs the Python checker and ShellCheck on itself.
- `test/no-comments.test.py` — the gate checker.
- `test/no-comments-allowlist` — held comments with reasons.

Gate logic in `test/no-comments.test.py`:

1. Fail if `ast-grep` is not on `PATH`.
2. Write a temp `kind: comment` rule for Bash and for Python.
3. Scan the owned path lists from the scope section above.
4. Skip keep-category comments: shebang, any text with `shellcheck`, `vim:` or `-*-` modeline.
5. Match each other comment by (path, exact stripped text) against the allowlist.
6. Fail and name file and line for each unmatched comment.
7. Fail and list each allowlist entry that matches no comment (stale entries).

Allowlist line format (`path<TAB>reason<TAB>exact comment text`):

```text
scripts/usb-backup/01-setup-disk.sh	constraint	# never match EXPECT_SERIAL. ...
```

Reasons in use: constraint, constraint/design, url-reference, example/spec, ordered-list, rationale, contract, note, order/spec, test-spec, self-read-help.

The gate was probe-tested both ways.
A probe file with one new narration comment failed the gate and named the line.
Deleting the probe made the gate pass again.

## Bulk pass run 1, then reset

Run 1 applied the Attempt 3 classification and range application.
Result: 420 deletions in 83 files. Bash counts: narration 270, commented-code 96, banner 32, todo 6. Python counts: narration 8, banner 8.
The agent pruned the allowlist to the 485 hold entries.
`./test/run.bash` passed with exit 0.
The owner then reset all comment-changed files.
The agent extended the allowlist with the 409 bulk-kill texts at reason `bulk-pending` (894 entries total).
Purpose: the gate passes on the pristine tree and fails only on new comments.
After a future bulk pass, the `bulk-pending` entries go stale and the gate fails until someone prunes them.

## Bulk pass run 2 (current working tree, not committed)

The owner committed Track 2, then approved a fresh bulk pass.
The agent rebuilt the scans and classification (same counts, plus 1 keep node per new test file).
The agent applied the same 420 deletions in 83 files.
The agent pruned `test/no-comments-allowlist` from 894 to 485 entries.
Final diff at that point: 84 files changed, 829 deletions, 26 insertions.
The 26 insertions are code lines that lost a trailing comment.
No line gained new content or trailing whitespace.
Verification results: `./test/run.bash` passed (exit 0).
The gate passed with no stale entries.
`bash scripts/markdown-table.bash -h` printed its Usage lines.
The `gs.bash` traversal block stayed present.
The USB destructive header stayed present.
At the time of this note, those 84 modified files are uncommitted in the working tree.
Run `git status` before you reuse this attempt.
Commit the changes only after your own diff review, or reset them with `git restore .`.

## Counts that matter

- Comment nodes in owned scope: 1,142 (1,063 Bash, 79 Python, after Track 2 files were added).
- Bulk deletions applied: 420 nodes in 83 files.
- Held comments: 536 nodes, 485 unique allowlist entries (path plus text).
- Keep-category comments: 186 nodes (shebangs, ShellCheck directives, modelines).
- Constraint-reason hold nodes: 216. These still need encoding into tests or a manual decision.
- Python docstrings: never matched, so never at risk.

## What is reusable now

1. Run the gate: `bash test/no-comments.test.bash` (also runs inside `./test/run.bash`).
2. Handle a new comment: delete it, turn it into a test, or allowlist it with a reason.
3. Keep list passes free: shebangs, ShellCheck directives, modelines.
4. Held comments and reasons live in `test/no-comments-allowlist`.
5. Manual single-file review: interactive ast-grep on one file in a real terminal.

## What is missing (gaps at shelving time)

1. The bulk classification and range-apply scripts are not in the repo.
   They lived in `/tmp/no-comments/` during the session (`build.py` for classification, an inline script for range application, `cleanup_blank.py` for the older method).
   A future attempt must rebuild them from the method description in this note, or rewrite them fresh.
2. No agent-facing incremental rule exists in `AGENTS.md`.
   Agents get no instruction to run the gate after edits, or to avoid new narration comments.
3. No changed-files-only check command exists.
   The gate scans the full owned scope each time.
4. Held constraints are not encoded yet.
   First candidates: the Orca pane rules in `scripts/orca-automations/merges-cleanup.py`, and the `gs` traversal order in `functions/gs.bash`.
5. The allowlist is large (485 entries).
   Most entries are whole held blocks, test-file comments, and the two self-reading files.
6. `scripts/history-compression.bash --help` was already broken before the attempt.
   It prints `set -euo pipefail`. The attempt held its comments and did not fix it.

## Why the attempt was shelved

The owner is not satisfied with the outcome so far.
Concrete costs that agree with that judgment:

- The conservative hold rules keep 536 of 1,142 comments, so the bulk pass deletes less than half.
- The held set mixes true constraints with test specs, help text, and design notes.
- The bulk tooling is not committed, so the pass is not repeatable as-is.
- The going-forward step for agents was designed but not built (gaps 2 and 3 above).
- Each application method needed a follow-up fix (blank lines, trailing whitespace, stray `#` lines, text collisions).

## If you resume this work

1. Run `git status` and settle the uncommitted bulk pass first (review and commit, or reset).
2. Audit self-reading scripts before any deletion: search owned files for `"$0"` reads with `sed`, `awk`, or `cat`.
3. Commit a bulk tool before you run a bulk pass.
   Default to report-only (counts and hold list per file).
   Apply deletions only on an explicit flag.
4. Add this rule to `AGENTS.md`: add no new narration comments, turn constraints into tests, and run `bash test/no-comments.test.bash` after edits to shell or Python files.
5. Add a changed-files-only mode to the gate checker (for example, accept file arguments, or read `git diff --name-only`).
6. Encode held constraints file by file, starting with `merges-cleanup.py` and `gs.bash`.
   Delete a held comment only after its test exists, or after the owner approves the loss.
7. Keep the acceptance checks. Require pure deletions in `git diff` (except lines that lost a trailing comment). Require the gate to pass with no stale entries. Require `./test/run.bash` to pass. Run `--help` smoke checks on self-reading scripts.
8. Never commit or push on behalf of the owner.
