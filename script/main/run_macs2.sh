#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_macs2.sh --sample-bam FILE --output-peak FILE \
  --output-sorted-peak FILE --output-summary FILE \
  --control-bam FILE_OR_EMPTY --is-transcription-factor BOOL --genome-size VALUE
USAGE
}

sample_bam=''; output_peak=''; output_sorted_peak=''; output_summary=''
control_bam=''; is_transcription_factor='false'; genome_size=''
while (( $# > 0 )); do
    case "$1" in
        --sample-bam) sample_bam=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-sorted-peak) output_sorted_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --is-transcription-factor) is_transcription_factor=${2:-}; shift 2 ;;
        --genome-size) genome_size=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in sample_bam output_peak output_sorted_peak output_summary genome_size; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -s "${sample_bam}" ]] || { echo "Sample BAM not found: ${sample_bam}" >&2; exit 1; }
if [[ -n "${control_bam}" ]]; then
    [[ -s "${control_bam}" ]] || { echo "Control BAM not found: ${control_bam}" >&2; exit 1; }
fi

for output in "${output_peak}" "${output_sorted_peak}" "${output_summary}"; do
    mkdir -p "$(dirname "${output}")"
done

tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.macs2.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
run_name='cut_tag_peak'
cmd=(
    macs2 callpeak
    -t "${sample_bam}"
    -n "${run_name}"
    --outdir "${tmp_dir}"
    -g "${genome_size}"
    -f BAMPE
    --keep-dup all
    -B
    --SPMR
)
if [[ -n "${control_bam}" ]]; then
    cmd+=( -c "${control_bam}" )
fi
case "${is_transcription_factor,,}" in
    true|yes|y|1) cmd+=( -p 1e-3 --nomodel ) ;;
    false|no|n|0|'') cmd+=( -p 1e-10 ) ;;
    *) echo "is-transcription-factor must be true or false; received '${is_transcription_factor}'" >&2; exit 2 ;;
esac

"${cmd[@]}" 2> "${output_summary}"
generated_peak="${tmp_dir}/${run_name}_peaks.narrowPeak"
[[ -s "${generated_peak}" ]] || {
    echo "MACS2 peak file not found: ${generated_peak}" >&2
    exit 1
}
cp "${generated_peak}" "${output_peak}"
sort -k8,8nr "${generated_peak}" > "${output_sorted_peak}"

# Preserve auxiliary MACS2 products without coupling them to the configured
# primary output filename.
for auxiliary in "${tmp_dir}"/*; do
    [[ -f "${auxiliary}" && "${auxiliary}" != "${generated_peak}" ]] || continue
    cp "${auxiliary}" "$(dirname "${output_peak}")/$(basename "${auxiliary}")"
done
