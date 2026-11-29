#!/usr/bin/env bash
# Tests for gcd.bash: navigation from primary and linked worktrees.
# shellcheck source=./lib.bash
. "$(dirname "${BASH_SOURCE[0]}")/lib.bash"

use_temp_home

make_repo() {
	local path="$1"
	mkdir -p "${path}"
	git init -q "${path}"
	git -C "${path}" config user.name "gcd test"
	git -C "${path}" config user.email "gcd-test@example.invalid"
	printf 'test\n' > "${path}/file"
	git -C "${path}" add file
	git -C "${path}" -c commit.gpgsign=false commit -qm initial
}

run_gcd() {
	local start="$1"
	local target="$2"
	bash -c 'set -e; source "$1"; cd "$2"; gcd "$3"; pwd -P' _ \
		"${REPO_ROOT}/functions/gcd.bash" "${start}" "${target}"
}

work="$(new_temp_dir)"
work="$(cd "${work}" && pwd -P)"
main_repo="${work}/main checkout"
linked_worktree="${work}/linked checkout"
make_repo "${main_repo}"
git -C "${main_repo}" worktree add -q -b linked "${linked_worktree}"

actual=$(run_gcd "${linked_worktree}" ..)
check_equal "linked worktree returns to primary checkout" "${main_repo}" "${actual}"
actual=$(run_gcd "${linked_worktree}" .)
check_equal "other relative targets stay rooted at current worktree" "${linked_worktree}" "${actual}"
actual=$(run_gcd "${linked_worktree}" "${work}")
check_equal "absolute targets remain unchanged" "${work}" "${actual}"
actual=$(run_gcd "${main_repo}" ..)
check_equal "primary checkout keeps parent navigation" "${work}" "${actual}"

superproject="${work}/superproject"
module_source="${work}/module-source"
module_worktree="${work}/module linked worktree"
make_repo "${superproject}"
make_repo "${module_source}"
git -C "${superproject}" -c protocol.file.allow=always submodule add -q \
	"${module_source}" aws-infrastructure
git -C "${superproject}" -c commit.gpgsign=false commit -qam add-submodule
git -C "${superproject}/aws-infrastructure" worktree add -q -b linked \
	"${module_worktree}"

actual=$(run_gcd "${module_worktree}" ..)
check_equal "linked submodule worktree returns to superproject" "${superproject}" "${actual}"
actual=$(run_gcd "${superproject}/aws-infrastructure" ..)
check_equal "primary submodule returns to superproject" "${superproject}" "${actual}"

finish
