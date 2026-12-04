#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib.bash"
use_temp_home
scratch="$(mktemp -d)"
cleanup_paths+=("${scratch}" "${HOME%/home}")
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="${HOME}/.gitconfig"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

git init --initial-branch=main "${scratch}/template" >/dev/null
printf 'main template\n' > "${scratch}/template/content"
printf 'hidden\n' > "${scratch}/template/.hidden"
git -C "${scratch}/template" add .
git -C "${scratch}/template" -c user.name=Test -c user.email=test@example.com commit -m template >/dev/null
git -C "${scratch}/template" checkout -b alternate >/dev/null 2>&1
printf 'alternate template\n' > "${scratch}/template/content"
git -C "${scratch}/template" -c user.name=Test -c user.email=test@example.com commit -am alternate >/dev/null
git -C "${scratch}/template" checkout main >/dev/null 2>&1
# Redirect only the fixed template URL to a local fixture. No network is needed.
git config --global url."file://${scratch}/template".insteadOf https://github.com/datfinesoul/acp-template.git
mkdir "${scratch}/caller"
cd "${scratch}/caller"
script="${REPO_ROOT}/scripts/acp-new.bash"
bash "${script}" first >/dev/null 2>&1
check_equal 'default branch contents' 'main template' "$(< first/content)"
check_file_exists 'hidden files copied' first/.hidden
check_equal 'fresh branch' main "$(git -C first symbolic-ref --short HEAD)"
check_equal 'no remote' '' "$(git -C first remote)"
if git -C first rev-parse --verify HEAD >/dev/null 2>&1; then
	check_equal 'no inherited commits' absent present
else
	check_equal 'no inherited commits' absent absent
fi
check_contains 'files ready for review' '?? content' "$(git -C first status --short)"
bash "${script}" --branch alternate 'second repo' >/dev/null 2>&1
check_equal 'selected branch contents' 'alternate template' "$(< 'second repo/content')"
if bash "${script}" first >/dev/null 2>&1; then exit 1; fi
check_equal 'existing destination preserved' 'main template' "$(< first/content)"
ln -s first linked
if bash "${script}" linked >/dev/null 2>&1; then exit 1; fi
check_equal 'existing symlink preserved' first "$(readlink linked)"
if bash "${script}" --branch missing failed >/dev/null 2>&1; then exit 1; fi
check_equal 'failed clone cleaned up' no "$(if [[ -e failed ]]; then printf yes; else printf no; fi)"
for invalid in '' . .. ../outside /absolute; do
	if bash "${script}" "${invalid}" >/dev/null 2>&1; then exit 1; fi
done
if bash "${script}" --branch >/dev/null 2>&1; then exit 1; fi
if bash "${script}" one two >/dev/null 2>&1; then exit 1; fi
shellcheck "${script}"
shellcheck -x -P "${REPO_ROOT}/test" -e SC2312 "${BASH_SOURCE[0]}"
exit "${test_failures}"
