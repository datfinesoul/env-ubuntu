gs() {
	# Exit if git isn't available
	if ! type git &> /dev/null; then return 1; fi

	# Get the top level git directory absolute path or exit if not a git repo
	local tld
	tld="$(git rev-parse --show-toplevel 2> /dev/null)" || return 1
	[[ -z "${tld}" ]] && return 1

	# Parse current repo-relative path into array
	# Example: if current path is project/src/utils, then dirs=["project","src","utils"]
	local -a dirs

	# OSX BSD fix
	local prefix
	prefix="$(git rev-parse --show-prefix)"
	prefix=${prefix%/}
	IFS='/'
	dirs=($prefix)
	unset IFS
	#IFS=/ read -r -a dirs <<< "$(git rev-parse --show-prefix)"

	local gs_path index
	local command="${1:-}"
	local length="${#dirs[@]}"
	local found_dirs=0
	declare -A gs_dir_commands
	declare -A cmd_descriptions
	declare -A seen_commands
	local -a dir_order

	# Check OS type for find command compatibility
	local is_mac=0
	if [[ "$(uname)" == "Darwin" ]]; then
		is_mac=1
	fi


	# Traversal proceeds from current directory up to repo root
	# For project/src/utils, checks _gs dirs in this order:
	#  1. project/src/utils/_gs
	#  2. project/src/_gs
	#  3. project/_gs
	#  4. _gs (repo root)
	for (( index="${length}"; index>=0; index-- )); do
		if [[ ${index} -eq 0 ]]; then
			gs_path="${tld}/_gs"
		else
			gs_path="${tld}$(printf "/%s" "${dirs[@]:0:$index}")/_gs"
		fi
		gs_path="${gs_path//\/\//\/}"  # Normalize path

		if [[ -e "${gs_path}" ]]; then
			if [[ -n "${command}" && -e "${gs_path}/${command}" ]]; then
				shift
				if [[ "${command}" =~ \.mod$ ]]; then
					source "${gs_path}/${command}" "$@"
				else
					"${gs_path}/${command}" "$@"
				fi
				return
			fi

			# Convert absolute paths to repo-relative for display
			local display_path
			if [[ "${gs_path}" == "${tld}/_gs" ]]; then
				display_path="_gs/"
			else
				display_path="${gs_path#"${tld}/"}"
			fi

			# Store path for ordering
			dir_order+=("${display_path}")

			# Find executable symlinks and .mod files (perm syntax: BSD +111=any exec bit, GNU -111=all exec bits)
			local find_cmd
			if [[ ${is_mac} -eq 1 ]]; then
				find_cmd="find \"${gs_path}/\" -type l \( -perm +111 -o -name '*.mod' \) -exec basename {} \;"
			else
				find_cmd="find \"${gs_path}/\" -type l \( ! -xtype l -perm -111 -o -name '*.mod' \) -exec basename {} \;"
			fi

			# Load descriptions from descriptions.toml if present
			declare -A dir_descriptions
			local toml_file="${gs_path}/descriptions.toml"
			if [[ -f "${toml_file}" ]]; then
				while IFS= read -r line; do
					[[ "${line}" =~ ^[[:space:]]*# ]] && continue
					[[ "${line}" =~ ^[[:space:]]*$ ]] && continue
					if [[ "${line}" =~ ^[[:space:]]*([^[:space:]]+)[[:space:]]*=[[:space:]]*\"(.*)\"[[:space:]]*$ ]]; then
						dir_descriptions["${BASH_REMATCH[1]}"]="${BASH_REMATCH[2]}"
					fi
				done < "${toml_file}"
			fi

			# Filter out already-seen commands (mimics PATH resolution where first match wins)
			local cmd_list=""
			while IFS= read -r cmd; do
				[[ -z "${cmd}" ]] && continue
				if [[ -z "${seen_commands["${cmd}"]:-}" ]]; then
					seen_commands["${cmd}"]=1
					cmd_descriptions["${cmd}"]="${dir_descriptions["${cmd}"]:-}"
					cmd_list+="${cmd}"$'\n'
				fi
			done < <(eval "${find_cmd}" | sort -f)

			# Backfill missing descriptions from parent directories
			for key in "${!dir_descriptions[@]}"; do
				if [[ -n "${seen_commands["${key}"]:-}" && -z "${cmd_descriptions["${key}"]:-}" ]]; then
					cmd_descriptions["${key}"]="${dir_descriptions["${key}"]:-}"
				fi
			done

			# Remove trailing newline
			cmd_list="${cmd_list%$'\n'}"

			if [[ -n "${cmd_list}" ]]; then
				gs_dir_commands["${display_path}"]="${cmd_list}"
				found_dirs=1
			fi
		fi
	done

	# Display results or error
	if [[ ${found_dirs} -eq 0 ]]; then
		>&2 echo "[x] no _gs commands found"
	else
		# Determine padding length for aligned output
		local max_len=0
		for cmd in "${!cmd_descriptions[@]}"; do
			if [[ ${#cmd} -gt ${max_len} ]]; then
				max_len=${#cmd}
			fi
		done

		# Output: directories are shown closest-first with their unique commands
		# When a command appears in multiple _gs dirs, only the closest occurrence is shown
		for dir in "${dir_order[@]}"; do
			# Skip directories with no commands to display
			[[ -z "${gs_dir_commands["${dir}"]:-}" ]] && continue

			echo "${dir}"
			while IFS= read -r cmd; do
				[[ -z "${cmd}" ]] && continue

				local desc="${cmd_descriptions["${cmd}"]:-}"
				if [[ -n "${desc}" ]]; then
					printf "→ %-${max_len}s : %s\n" "${cmd}" "${desc}"
				else
					printf "→ %s\n" "${cmd}"
				fi
			done <<< "${gs_dir_commands["${dir}"]:-}"
		done
	fi
}
