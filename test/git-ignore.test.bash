#!/usr/bin/env bash
# Tests for the shared Git ignore file and its home link.
# shellcheck source=./lib.bash
. "$(dirname "${0}")/lib.bash"

use_temp_home
cleanup_paths+=("${HOME%/home}")
work="$(mktemp -d)"
cleanup_paths+=("${work}")
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="${HOME}/.gitconfig"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE ENV_UBUNTU_MACHINE XDG_CONFIG_HOME
mkdir -p "${work}/base/.config/git" "${HOME}/.config/git" "${work}/repo"
cp "${REPO_ROOT}/homelander/_home/.config/git/ignore" "${work}/base/.config/git/ignore"
cp "${REPO_ROOT}/homelander/_home/.gitconfig" "${work}/base/.gitconfig"
printf 'local setting\n' > "${HOME}/.config/git/local-config"
"${REPO_ROOT}/homelinker.bash" --source "${work}/base" --target "${HOME}" > "${work}/link.log" 2>&1
check_plain_dir 'Git directory coexists with local files' "${HOME}/.config/git"
check_symlink 'Git ignore file linked' "${HOME}/.config/git/ignore"
check_equal 'local Git file preserved' 'local setting' "$(< "${HOME}/.config/git/local-config")"
check_equal 'Git uses the shared ignore path' "${HOME}/.config/git/ignore" "$(git config --path --get core.excludesfile)"
check_equal 'one Claude ignore rule' '1' "$(grep -Fc '**/.claude/settings.local.json' "${HOME}/.config/git/ignore")"
git init --quiet "${work}/repo"
check_equal 'root local Claude settings ignored' '.claude/settings.local.json' \
	"$(git -C "${work}/repo" check-ignore .claude/settings.local.json)"
check_equal 'nested local Claude settings ignored' 'nested/.claude/settings.local.json' \
	"$(git -C "${work}/repo" check-ignore nested/.claude/settings.local.json)"
if git -C "${work}/repo" check-ignore .claude/settings.json > /dev/null; then
	check_equal 'shared Claude settings remain trackable' 'trackable' 'ignored'
else
	check_equal 'shared Claude settings remain trackable' 'trackable' 'trackable'
fi
shellcheck --severity=warning -x -P "${REPO_ROOT}" "${REPO_ROOT}/homelinker.bash"
shellcheck -x -P "${REPO_ROOT}/test" -e SC2312 "${BASH_SOURCE[0]}"
finish
