#!/usr/bin/env bash
set -euo pipefail

replicate_peaks=(); pooled_peak=''; output_peak=''; output_summary=''; threshold=''
while (( $# > 0 )); do
    case "$1" in
        --replicate-peak) replicate_peaks+=("${2:-}"); shift 2 ;;
        --pooled-peak) pooled_peak=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --threshold) threshold=${2:-}; shift 2 ;;
        *) echo "Unknown IDR fixture argument: $1" >&2; exit 2 ;;
    esac
done
(( ${#replicate_peaks[@]} == 2 )) || exit 2
[[ -s "${replicate_peaks[0]}" && -s "${replicate_peaks[1]}" && -s "${pooled_peak}" ]] || exit 1
mkdir -p "$(dirname "${output_peak}")" "$(dirname "${output_summary}")"
cat "${pooled_peak}" > "${output_peak}"
printf '#idr=passed\n#threshold=%s\n' "${threshold}" >> "${output_peak}"
printf 'threshold=%s\n' "${threshold}" > "${output_summary}"
