#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail

usage() {
	printf 'Usage: %s [--branch BRANCH] NAME\n' "${0##*/}"
	printf 'Create ./NAME from datfinesoul/acp-template as a fresh local Git repository.\n'
}

branch=''
name=''
while [[ $# -gt 0 ]]; do
	case "$1" in
		--branch)
			if [[ $# -lt 2 || -z "$2" ]]; then
				printf 'Error: --branch requires a branch name.\n' >&2
				exit 1
			fi
			branch="$2"
			shift 2
			;;
		-h|--help) usage; exit 0 ;;
		-*) printf 'Error: unknown option: %s\n' "$1" >&2; exit 1 ;;
		*)
			if [[ -n "${name}" ]]; then
				usage >&2
				exit 1
			fi
			name="$1"
			shift
			;;
	esac
done

if [[ -z "${name}" || "${name}" == . || "${name}" == .. || "${name}" == */* ]]; then
	printf 'Error: provide one repository name, not a path.\n' >&2
	usage >&2
	exit 1
fi
command -v git >/dev/null
if [[ -n "${branch}" ]]; then
	git check-ref-format "refs/heads/${branch}" >/dev/null
fi

# Own the destination before installing a cleanup trap. Never remove an existing path.
destination="./${name}"
mkdir -- "${destination}"
complete=false
cleanup() {
	if [[ "${complete}" == false ]]; then
		rm -rf -- "${destination}"
	fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

clone_args=(--depth 1 --single-branch)
if [[ -n "${branch}" ]]; then
	clone_args+=(--branch "${branch}")
fi
git clone "${clone_args[@]}" -- https://github.com/datfinesoul/acp-template.git "${destination}"
rm -rf -- "${destination}/.git"
git -C "${destination}" init --initial-branch=main
complete=true
printf 'Created %s (branch main, no commits, no remote).\n' "${destination}"
