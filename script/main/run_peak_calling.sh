#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_peak_calling.sh --script-dir DIR --peak-caller macs2|seacr \
  --sample-bam FILE --sample-bedgraph FILE --output-peak FILE \
  [--output-sorted-peak FILE --output-summary FILE --control-bam FILE \
   --control-bedgraph FILE --is-transcription-factor BOOL --genome-size VALUE]
USAGE
}

script_dir=''; peak_caller=''; sample_bam=''; sample_bedgraph=''; output_peak=''
output_sorted_peak=''; output_summary=''; control_bam=''; control_bedgraph=''
is_transcription_factor='false'; genome_size='hs'
while (( $# > 0 )); do
    case "$1" in
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --peak-caller) peak_caller=${2:-}; shift 2 ;;
        --sample-bam) sample_bam=${2:-}; shift 2 ;;
        --sample-bedgraph) sample_bedgraph=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-sorted-peak) output_sorted_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --control-bedgraph) control_bedgraph=${2:-}; shift 2 ;;
        --is-transcription-factor) is_transcription_factor=${2:-}; shift 2 ;;
        --genome-size) genome_size=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

[[ -n "${script_dir}" && -n "${peak_caller}" && -n "${output_peak}" ]] || { usage; exit 2; }
case "${peak_caller,,}" in
    macs2)
        [[ -n "${sample_bam}" && -n "${output_sorted_peak}" && -n "${output_summary}" ]] || {
            echo 'MACS2 requires sample BAM, sorted peak, and summary outputs' >&2
            exit 2
        }
        bash "${script_dir}/run_macs2.sh" \
            --sample-bam "${sample_bam}" \
            --output-peak "${output_peak}" \
            --output-sorted-peak "${output_sorted_peak}" \
            --output-summary "${output_summary}" \
            --control-bam "${control_bam}" \
            --is-transcription-factor "${is_transcription_factor}" \
            --genome-size "${genome_size}"
        ;;
    seacr)
        [[ -n "${sample_bedgraph}" ]] || { echo 'SEACR requires sample bedGraph' >&2; exit 2; }
        bash "${script_dir}/run_seacr.sh" \
            --sample-bedgraph "${sample_bedgraph}" \
            --output-peak "${output_peak}" \
            --control-bedgraph "${control_bedgraph}"
        ;;
    *) echo "Unsupported peak caller: ${peak_caller}" >&2; exit 2 ;;
esac
