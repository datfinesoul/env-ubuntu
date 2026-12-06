#!/usr/bin/env bash
# Run the Python cleanup tests without bytecode artifacts or live Orca calls.
set -o errexit
set -o nounset
set -o pipefail

test_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -B "${test_dir}/orca-automations.test.py"
shellcheck "${BASH_SOURCE[0]}"
