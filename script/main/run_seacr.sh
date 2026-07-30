#!/usr/bin/env bash
set -euo pipefail

if (( $# < 3 )); then
    echo "Usage: run_seacr.sh SAMPLE_BEDGRAPH OUTPUT_PREFIX CONTROL_BEDGRAPH" >&2
    exit 2
fi

sample_bedgraph=$1
output_prefix=$2
control_bedgraph=$3
seacr=$(command -v SEACR_1.3.sh)

if [[ -n "${control_bedgraph}" && "${control_bedgraph}" != 'false' ]]; then
    bash "${seacr}" \
        "${sample_bedgraph}" \
        "${control_bedgraph}" \
        non \
        stringent \
        "${output_prefix}_seacr_ctrl.peak"
else
    bash "${seacr}" \
        "${sample_bedgraph}" \
        0.01 \
        non \
        stringent \
        "${output_prefix}_seacr_top0.01.peak"
fi
