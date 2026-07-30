#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "${repo_dir}"

python3 tests/generate_expected_output_manifests.py
python3 tests/validate_repository.py
./tests/smoke_actual_fixtures.sh

missing=()
command -v nextflow >/dev/null 2>&1 || missing+=(nextflow)
command -v nf-test >/dev/null 2>&1 || missing+=(nf-test)
if (( ${#missing[@]} > 0 )); then
    printf 'SKIP: formal workflow tests require: %s\n' "${missing[*]}" >&2
    if [[ "${REQUIRE_NF_TEST:-false}" == true ]]; then
        exit 127
    fi
    exit 0
fi

NXF_SYNTAX_PARSER=v2 nf-test test \
    tests/run_stub.nf.test \
    tests/run_actual.nf.test \
    "$@"
