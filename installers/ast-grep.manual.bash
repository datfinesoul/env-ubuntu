#!/usr/bin/env bash
# shellcheck disable=SC1091
source "$(dirname "${0}")/_core.bash"

### MODIFY: START
repo='ast-grep/ast-grep'
if [[ "${architecture}" == "arm64" ]]; then
	asset_arch='aarch64'
else
	asset_arch='x86_64'
fi
if [[ "${kernel_name}" == "Darwin" ]]; then
	pattern="app-${asset_arch}-apple-darwin[.]zip$"
else
	pattern="app-${asset_arch}-unknown-linux-gnu[.]zip$"
fi
### MODIFY: END

releases="$( \
	curl -s "https://api.github.com/repos/${repo}/releases/latest" \
	)"

read -r version url <<< "$(
	printf "%s\n" "${releases}" \
	| jq \
	--arg pattern "$pattern" \
	-r '[.tag_name, (.assets[].browser_download_url | select(test($pattern)))] | @tsv'
)"

debug "version:${version}"
debug "url:${url}"

if [[ -z "${url}" ]]; then
	fail "unable to find match, displaying all files for debugging"
	printf "%s\n" "${releases}" \
		| jq -r '[.tag_name, (.assets[].browser_download_url)]'
	exit 1
fi

downloaded_file="${url##*/}"
executable="${repo##*/}"
versioned_exe="${executable}_${version}"

debug "downloaded_file:${downloaded_file}"
debug "executable:${executable}"
debug "versioned_exe:${versioned_exe}"

curl -L -o "${downloaded_file}" "${url}"

target_dir="${HOME}/.local/${executable}"
bin_dir="${HOME}/.local/bin"

mkdir -p "${target_dir}"
mkdir -p "${bin_dir}"

unzip -o -q "${downloaded_file}"

# The zip also contains a deprecated `sg` shim. Do not install it: it would shadow /usr/bin/sg.
mv "${executable}" "${target_dir}/${versioned_exe}"
chmod 755 "${target_dir}/${versioned_exe}"

if [[ "${kernel_name}" == "Darwin" ]]; then
	ln -sf "${target_dir}/${versioned_exe}" "${bin_dir}/${executable}"
else
	ln --symbolic --force "${target_dir}/${versioned_exe}" "${bin_dir}/${executable}"
fi

info "${executable} ${version} installed"

# vim: set ft=bash :
