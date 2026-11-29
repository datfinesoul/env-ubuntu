_gcd_primary_worktree() {
  local common_dir configured_worktree field primary_worktree=''

  common_dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  configured_worktree=$(git --git-dir="$common_dir" config --path --get core.worktree 2>/dev/null) || configured_worktree=

  if [[ -n "$configured_worktree" ]]; then
    case "$configured_worktree" in
      /*) primary_worktree=$configured_worktree ;;
      *) primary_worktree="$common_dir/$configured_worktree" ;;
    esac
  else
    while IFS= read -r -d '' field; do
      case "$field" in
        "worktree "*) primary_worktree=${field#worktree }; break ;;
      esac
    done < <(git worktree list --porcelain -z 2>/dev/null || true)
  fi

  [[ -n "$primary_worktree" ]] || return 1
  primary_worktree=$(git -C "$primary_worktree" rev-parse --show-toplevel 2>/dev/null) || return 1
  (cd -- "$primary_worktree" 2>/dev/null && pwd -P)
}

gcd() {
  local TARGET
  TARGET="${1}"

  # if not in a git repo, print an error and exit
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "Not in a Git repository."; return 1; }

  # Handle absolute and relative paths
  if [[ "${TARGET}" == /* ]]; then
    cd "${TARGET}" || { echo "Failed to change directory to '${TARGET}'"; return 1; }
  else
    if [[ "${TARGET}" == ".." ]]; then
      local superproject='' git_dir='' common_dir='' primary_worktree='' destination=''
      superproject=$(git rev-parse --show-superproject-working-tree 2>/dev/null) || superproject=

      if [[ -n "$superproject" ]]; then
        destination=$superproject
      else
        git_dir=$(git rev-parse --path-format=absolute --git-dir 2>/dev/null) || git_dir=
        common_dir=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || common_dir=

        if [[ -n "$git_dir" && "$git_dir" != "$common_dir" ]]; then
          primary_worktree=$(_gcd_primary_worktree) || {
            echo "Failed to find the primary Git worktree."
            return 1
          }
          superproject=$(git -C "$primary_worktree" rev-parse --show-superproject-working-tree 2>/dev/null) || superproject=
          destination=${superproject:-$primary_worktree}
        fi
      fi

      if [[ -n "$destination" ]]; then
        cd -- "$destination" || { echo "Failed to change directory to '$destination'"; return 1; }
        return 0
      fi
    fi
    cd "${repo_root}/${TARGET}" || { echo "Failed to change directory to '${repo_root}/${TARGET}'"; return 1; }
  fi
}

_gcd_completions() {
	log_debug "-------"
  # if not in a git repo, exit
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || return

  compopt -o filenames

  local suggestions search relative_path current_input depth find_root difference final
  current_input="${repo_root}/${COMP_WORDS[1]}"
	log_debug "ci:$current_input"
	find_root="${current_input%/*}"
	log_debug "fr:$find_root"
	current_input="${current_input/${find_root}/}"
	current_input="${current_input#/}"
	#if [[ -z "$current_input" ]]; then
	#  log_debug "ciz"
	#  current_input="${find_root/${repo_root}}"
	#  current_input="${current_input#/}/"
	#fi
	log_debug "ci2:$current_input"

	difference="${find_root/${repo_root}}"
	difference="${difference#/}/"
	log_debug "dif:$difference"
	depth=$(echo "${difference}" | tr -cd '/' | wc -c)
	if [[ "$difference" == "/" ]]; then
		depth=1
		difference=""
	else
		depth=$(( depth + 1))
	fi
	log_debug "d:$depth"
	search=$(find "${repo_root}" -maxdepth $depth -mindepth 1 -type d \
		-not -name "." -not -name ".." -not -name ".git" \
		-path "${find_root}/${current_input}*" \
		2>/dev/null)
	log_debug "s:\n$search"
  suggestions=()
  for path in $search; do
    relative_path="${path#$repo_root/}"
    suggestions+=("$relative_path")
  done

	log_debug "#:${#suggestions[@]}"
	if [[ "${#suggestions[@]}" -eq 0 ]]; then
		true
	else
		log_debug "using compgen with current word: '${COMP_WORDS[1]}'"
		COMPREPLY=($(compgen -W "${suggestions[*]}" -- "${COMP_WORDS[1]}"))
		log_debug "cr:'${COMPREPLY[*]}'"
	fi
}

complete -F _gcd_completions -o nospace gcd
