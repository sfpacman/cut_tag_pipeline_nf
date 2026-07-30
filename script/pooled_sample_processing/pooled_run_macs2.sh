#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: pooled_run_macs2.sh --output-peak FILE --output-summary FILE \
  --control-bam FILE_OR_EMPTY --genome-size VALUE \
  --replicate-bam FILE [--replicate-bam FILE ...]
USAGE
}

output_peak=''; output_summary=''; control_bam=''; genome_size=''
replicate_bams=()
while (( $# > 0 )); do
    case "$1" in
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --genome-size) genome_size=${2:-}; shift 2 ;;
        --replicate-bam) replicate_bams+=("${2:-}"); shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

[[ -n "${output_peak}" && -n "${output_summary}" && -n "${genome_size}" ]] || {
    usage
    exit 2
}
(( ${#replicate_bams[@]} >= 2 )) || {
    echo 'Pooled MACS2 requires at least two replicate BAM files' >&2
    exit 2
}
for bam in "${replicate_bams[@]}"; do
    [[ -s "${bam}" ]] || { echo "Replicate BAM not found: ${bam}" >&2; exit 1; }
done
if [[ -n "${control_bam}" ]]; then
    [[ -s "${control_bam}" ]] || { echo "Control BAM not found: ${control_bam}" >&2; exit 1; }
fi

mkdir -p "$(dirname "${output_peak}")" "$(dirname "${output_summary}")"
tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.pooled-macs2.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
run_name='pooled_cut_tag_peak'
cmd=(
    macs2 callpeak
    -t "${replicate_bams[@]}"
    -n "${run_name}"
    --outdir "${tmp_dir}"
    -g "${genome_size}"
    -p 1e-3
    --nomodel
    -f BAMPE
    --keep-dup all
    -B
    --SPMR
)
if [[ -n "${control_bam}" ]]; then
    cmd+=( -c "${control_bam}" )
fi
"${cmd[@]}" 2> "${output_summary}"

generated_peak="${tmp_dir}/${run_name}_peaks.narrowPeak"
[[ -s "${generated_peak}" ]] || {
    echo "Pooled MACS2 peak file not found: ${generated_peak}" >&2
    exit 1
}
sort -k8,8nr "${generated_peak}" > "${output_peak}"
