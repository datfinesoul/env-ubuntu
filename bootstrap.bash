#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail
set -o errtrace
IFS=$'\n\t'

# shellcheck disable=SC1091
source "$(dirname "${0}")/_core.bash"
# shellcheck disable=SC1091
source "$(dirname "${0}")/machine.bash"

# this is supposed to confirm a version of readlink is in the path
type -t readlink

if [[ "${script_dir}" != "$(readlink -e -- "$(pwd)")" ]]; then
  fail "please execute this script from its own directory"
  exit 1
fi

if [[ "$(id -u)" -eq "0" ]]; then
  fail "please DO NOT run as root";
  exit 1
fi

echo "export ENV_UBUNTU_ROOT='$script_dir'" \
	> "$script_dir/homelander/.bashrc/0-env-ubuntu-root.bash"
if [[ "${kernel_name}" == 'Darwin' ]]; then
  "${script_dir}/homelander.bash" .bash_profile
fi
"${script_dir}/homelander.bash" .bashrc
"${script_dir}/homelander.bash" .bash_logout
# Ask for a profile when nothing is selected yet, then export the name so the
# render and the overlay use the same machine.
machine_name="$(require_machine)" || {
  fail "no machine profile selected"
  fail "set ENV_UBUNTU_MACHINE or add homelander/_machines/<name>"
  exit 1
}
export ENV_UBUNTU_MACHINE="${machine_name}"
# Render first so the machine record exists before the overlay is linked.
"${script_dir}/pi-settings.bash"
"${script_dir}/homelinker.bash"

# Kitty does not create the parent directory of its remote control socket. Pi
# Watch needs a private directory, so create it before Kitty starts.
mkdir -p -m 700 "${HOME}/.local/state/pi-watch/kitty"

function cleanup {
  ls /tmp/*.log
  :
}
trap cleanup EXIT

install_log="/tmp/bootstrap.bash.log"

# log stdout/stderr to a file and stdout
exec &> >(tee "${install_log}")

for install_script in installers/*.auto.bash; do
  "${install_script}"
done
