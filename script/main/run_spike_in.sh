#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_spike_in.sh --fastq1 FILE --fastq2 FILE --output-root DIR \
  --script-dir DIR --common-dir DIR --sample-manifest FILE
USAGE
}

fastq1=''; fastq2=''; output_root=''; script_dir=''; common_dir=''; sample_manifest=''
while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-root) output_root=${2:-}; shift 2 ;;
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-manifest) sample_manifest=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in fastq1 fastq2 output_root script_dir common_dir sample_manifest; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
# shellcheck source=../common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"
threads=$(manifest_require "${sample_manifest}" 'execution.threads')
spike_in_index_prefix=$(manifest_require "${sample_manifest}" 'reference_assets.spike_in_index_prefix')
sequence_depth=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.sequence_depth')
spike_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_bam')
spike_depth=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_sequence_depth')
spike_log=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_aligner_log')
scale_factor=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.scale_factor')

bash "${script_dir}/scaling_factor/align_spike-in_genome.sh" \
    --index-prefix "${spike_in_index_prefix}" --fastq1 "${fastq1}" --fastq2 "${fastq2}" \
    --output-bam "${spike_bam}" --sequence-depth "${spike_depth}" \
    --log "${spike_log}" --threads "${threads}"
Rscript "${script_dir}/scaling_factor/cal_scaling_factor_cutana.R" \
    --sample_path "${sequence_depth}" --spike_in_path "${spike_depth}" --out_path "${scale_factor}"
