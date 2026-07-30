#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_spp.sh --script-dir DIR --sample-bam FILE --control-bam FILE \
  --output-peak FILE --output-plot FILE --output-summary FILE \
  [--threads N] [--fdr VALUE] [--max-peaks N]
USAGE
}

script_dir=''; sample_bam=''; control_bam=''; output_peak=''; output_plot=''
output_summary=''; threads=1; fdr='1e-2'; max_peaks=300000
while (( $# > 0 )); do
    case "$1" in
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --sample-bam) sample_bam=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-plot) output_plot=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --threads) threads=${2:-}; shift 2 ;;
        --fdr) fdr=${2:-}; shift 2 ;;
        --max-peaks) max_peaks=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in script_dir sample_bam control_bam output_peak output_plot output_summary; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ "${threads}" =~ ^[1-9][0-9]*$ ]] || { echo 'threads must be a positive integer' >&2; exit 2; }
[[ "${max_peaks}" =~ ^[1-9][0-9]*$ ]] || { echo 'max-peaks must be a positive integer' >&2; exit 2; }
[[ -s "${sample_bam}" && -s "${control_bam}" ]] || {
    echo 'SPP sample or control BAM is missing' >&2
    exit 1
}
[[ -f "${script_dir}/run_spp.R" ]] || { echo "run_spp.R not found in ${script_dir}" >&2; exit 1; }

mkdir -p \
    "$(dirname "${output_peak}")" \
    "$(dirname "${output_plot}")" \
    "$(dirname "${output_summary}")"

tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.spp.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
tmp_peak="${tmp_dir}/peaks.narrowPeak"

Rscript "${script_dir}/run_spp.R" \
    "-p=${threads}" \
    "-c=${sample_bam}" \
    "-i=${control_bam}" \
    "-npeak=${max_peaks}" \
    "-odir=${tmp_dir}" \
    "-savn=${tmp_peak}" \
    "-fdr=${fdr}" \
    "-savp=${output_plot}" \
    -rf \
    > "${output_summary}" 2>&1

[[ -s "${tmp_peak}.gz" ]] || {
    echo "SPP did not create its temporary narrowPeak output: ${tmp_peak}.gz" >&2
    exit 1
}

if [[ "${output_peak}" == *.gz ]]; then
    mv "${tmp_peak}.gz" "${output_peak}"
else
    gzip -dc "${tmp_peak}.gz" > "${output_peak}"
fi

[[ -s "${output_peak}" ]] || { echo "SPP peak output is missing: ${output_peak}" >&2; exit 1; }
[[ -s "${output_plot}" ]] || { echo "SPP plot output is missing: ${output_plot}" >&2; exit 1; }
