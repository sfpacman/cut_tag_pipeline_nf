#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_idr.sh --replicate-peak FILE --replicate-peak FILE \
  --pooled-peak FILE --output-peak FILE --output-summary FILE --threshold VALUE
USAGE
}

replicate_peaks=(); pooled_peak=''; output_peak=''; output_summary=''; threshold=''
while (( $# > 0 )); do
    case "$1" in
        --replicate-peak) replicate_peaks+=("${2:-}"); shift 2 ;;
        --pooled-peak) pooled_peak=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --threshold) threshold=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

(( ${#replicate_peaks[@]} == 2 )) || { echo 'IDR requires exactly two replicate peaks' >&2; exit 2; }
for required in pooled_peak output_peak output_summary threshold; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
for peak in "${replicate_peaks[@]}" "${pooled_peak}"; do
    [[ -s "${peak}" ]] || { echo "Peak file not found: ${peak}" >&2; exit 1; }
done

mkdir -p "$(dirname "${output_peak}")" "$(dirname "${output_summary}")"
tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.idr.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
peak1_tmp="${tmp_dir}/replicate1.narrowPeak"
peak2_tmp="${tmp_dir}/replicate2.narrowPeak"
sort -k8,8nr "${replicate_peaks[0]}" > "${peak1_tmp}"
sort -k8,8nr "${replicate_peaks[1]}" > "${peak2_tmp}"

idr \
    --samples "${peak1_tmp}" "${peak2_tmp}" \
    --peak-list "${pooled_peak}" \
    --input-file-type narrowPeak \
    --output-file "${output_peak}" \
    --rank signal.value \
    --soft-idr-threshold "${threshold}" \
    --plot \
    --use-best-multisummit-IDR \
    --use-nonoverlapping-peaks \
    2> "${output_summary}"
