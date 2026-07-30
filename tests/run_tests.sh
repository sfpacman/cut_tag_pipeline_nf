#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "${repo_dir}"

command -v nf-test >/dev/null 2>&1 || {
    echo "nf-test is required: https://www.nf-test.com/installation/" >&2
    exit 127
}

nf-test test tests/run_stub.nf.test tests/run_actual.nf.test "$@"
