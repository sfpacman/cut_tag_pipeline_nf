#!/usr/bin/env bash
set -euo pipefail

if (( $# < 4 )); then
    echo "Usage: run_idr.sh REP1_PEAK REP2_PEAK POOLED_PEAK OUTPUT_DIR" >&2
    exit 2
fi

replicate_1=$1
replicate_2=$2
pooled_peak=$3
output_dir=$4

for peak in "${replicate_1}" "${replicate_2}" "${pooled_peak}"; do
    [[ -s "${peak}" ]] || {
        echo "IDR fixture received an empty peak file: ${peak}" >&2
        exit 1
    }
done

grep -q '^#replicate_1=H3K27ac_rep1$' "${pooled_peak}"
grep -q '^#replicate_2=H3K27ac_rep2$' "${pooled_peak}"

mkdir -p "${output_dir}"
pooled_name=$(basename "${pooled_peak}" .narrowPeak)
output_peak="${output_dir}/${pooled_name}.idr.narrowPeak"
{
    printf '#idr=passed\n'
    printf '#replicate_1=%s\n' "$(basename "${replicate_1}")"
    printf '#replicate_2=%s\n' "$(basename "${replicate_2}")"
    printf 'chr1\t100\t200\tIDR_peak\t1000\t.\t10\t20\t30\t50\n'
} > "${output_peak}"
