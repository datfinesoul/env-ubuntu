#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail
IFS=$'\n\t'

test_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 -B "${test_dir}/no-comments.test.py"
shellcheck "${BASH_SOURCE[0]}"
