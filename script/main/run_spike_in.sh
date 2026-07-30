#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_spike_in.sh --fastq1 FILE --fastq2 FILE --output-root DIR \
  --script-dir DIR --common-dir DIR --contract FILE
USAGE
}

fastq1=''; fastq2=''; output_root=''; script_dir=''; common_dir=''; contract=''
while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-root) output_root=${2:-}; shift 2 ;;
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --contract) contract=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in fastq1 fastq2 output_root script_dir common_dir contract; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
# shellcheck source=../common/output_contract.sh
source "${common_dir}/output_contract.sh"
threads=$(contract_require "${contract}" 'runtime.threads')
spikein_index=$(contract_require "${contract}" 'reference.spikein_index')
sequence_depth=$(contract_output_path "${contract}" "${output_root}" 'file.sequence_depth')
spike_bam=$(contract_output_path "${contract}" "${output_root}" 'file.spike_bam')
spike_depth=$(contract_output_path "${contract}" "${output_root}" 'file.spike_sequence_depth')
spike_log=$(contract_output_path "${contract}" "${output_root}" 'file.spike_aligner_log')
scale_factor=$(contract_output_path "${contract}" "${output_root}" 'file.scale_factor')

bash "${script_dir}/scaling_factor/align_spike-in_genome.sh" \
    --index-prefix "${spikein_index}" --fastq1 "${fastq1}" --fastq2 "${fastq2}" \
    --output-bam "${spike_bam}" --sequence-depth "${spike_depth}" \
    --log "${spike_log}" --threads "${threads}"
Rscript "${script_dir}/scaling_factor/cal_scaling_factor_cutana.R" \
    --sample_path "${sequence_depth}" --spike_in_path "${spike_depth}" --out_path "${scale_factor}"
