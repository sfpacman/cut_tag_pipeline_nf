#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_cut_tag.sh \
  --fastq1 FILE --fastq2 FILE --output-root DIR --sample ID \
  --script-dir DIR --common-dir DIR --contract FILE \
  --skip-trimmed BOOL --run-rose2 BOOL --spikein BOOL \
  --peak-caller macs2|seacr --control-bedgraph FILE_OR_EMPTY \
  --control-bam FILE_OR_EMPTY --is-tf BOOL
USAGE
}

fastq1=''
fastq2=''
output_root=''
sample=''
script_dir=''
common_dir=''
contract=''
skip_trimmed='false'
run_rose2='false'
spikein='false'
peak_caller=''
control_bedgraph=''
control_bam=''
is_tf='false'

while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-root) output_root=${2:-}; shift 2 ;;
        --sample) sample=${2:-}; shift 2 ;;
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --contract) contract=${2:-}; shift 2 ;;
        --skip-trimmed) skip_trimmed=${2:-}; shift 2 ;;
        --run-rose2) run_rose2=${2:-}; shift 2 ;;
        --spikein) spikein=${2:-}; shift 2 ;;
        --peak-caller) peak_caller=${2:-}; shift 2 ;;
        --control-bedgraph) control_bedgraph=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --is-tf) is_tf=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf "Unknown argument: %s\n" "$1" >&2; usage; exit 2 ;;
    esac
done

for required in fastq1 fastq2 output_root sample script_dir common_dir contract peak_caller; do
    [[ -n "${!required}" ]] || {
        printf "Missing required option: %s\n" "${required}" >&2
        usage
        exit 2
    }
done

[[ -s "${fastq1}" && -s "${fastq2}" ]] || {
    printf 'FASTQ input is missing or empty for %s\n' "${sample}" >&2
    exit 1
}
[[ -d "${script_dir}" && -d "${common_dir}" ]] || {
    printf 'Script directory is missing\n' >&2
    exit 1
}

# shellcheck source=../common/output_contract.sh
source "${common_dir}/output_contract.sh"

mkdir -p "${output_root}"
contract_sample=$(contract_require "${contract}" 'sample.id')
[[ "${contract_sample}" == "${sample}" ]] || {
    printf "Contract sample '%s' does not match requested sample '%s'\n" \
        "${contract_sample}" "${sample}" >&2
    exit 1
}

threads=$(contract_require "${contract}" 'runtime.threads')
min_mapq=$(contract_require "${contract}" 'runtime.min_mapq')
effective_genome_size=$(contract_require "${contract}" 'runtime.effective_genome_size')
macs2_genome_size=$(contract_require "${contract}" 'runtime.macs2_genome_size')
rose2_genome=$(contract_require "${contract}" 'runtime.rose2_genome')

adapters=$(contract_require "${contract}" 'reference.adapters')
bowtie2_index=$(contract_require "${contract}" 'reference.bowtie2_index')
target_bed=$(contract_require "${contract}" 'reference.target_bed')
chrom_sizes=$(contract_require "${contract}" 'reference.chrom_sizes')
spikein_index=$(contract_require "${contract}" 'reference.spikein_index')

fastqc_r1=$(contract_output_path "${contract}" "${output_root}" 'file.fastqc_r1')
fastqc_r2=$(contract_output_path "${contract}" "${output_root}" 'file.fastqc_r2')
trimmed_r1_paired=$(contract_output_path "${contract}" "${output_root}" 'file.trimmed_r1_paired')
trimmed_r1_unpaired=$(contract_output_path "${contract}" "${output_root}" 'file.trimmed_r1_unpaired')
trimmed_r2_paired=$(contract_output_path "${contract}" "${output_root}" 'file.trimmed_r2_paired')
trimmed_r2_unpaired=$(contract_output_path "${contract}" "${output_root}" 'file.trimmed_r2_unpaired')
raw_bam=$(contract_output_path "${contract}" "${output_root}" 'file.raw_bam')
sequence_depth=$(contract_output_path "${contract}" "${output_root}" 'file.sequence_depth')
sorted_bam=$(contract_output_path "${contract}" "${output_root}" 'file.sorted_bam')
rmdup_bam=$(contract_output_path "${contract}" "${output_root}" 'file.rmdup_bam')
filtered_bam=$(contract_output_path "${contract}" "${output_root}" 'file.filtered_bam')
filtered_bai=$(contract_output_path "${contract}" "${output_root}" 'file.filtered_bai')
name_fixed_bam=$(contract_output_path "${contract}" "${output_root}" 'file.name_fixed_bam')
cpm_bigwig=$(contract_output_path "${contract}" "${output_root}" 'file.cpm_bigwig')
scale_factor=$(contract_output_path "${contract}" "${output_root}" 'file.scale_factor')
aligner_log=$(contract_output_path "${contract}" "${output_root}" 'file.aligner_log')
duplicate_metrics=$(contract_output_path "${contract}" "${output_root}" 'file.duplicate_metrics')
bedgraph=$(contract_output_path "${contract}" "${output_root}" 'file.bedgraph')
macs2_peak=$(contract_output_path "${contract}" "${output_root}" 'file.macs2_peak')
macs2_sorted_peak=$(contract_output_path "${contract}" "${output_root}" 'file.macs2_sorted_peak')
macs2_summary=$(contract_output_path "${contract}" "${output_root}" 'file.macs2_summary')
seacr_control_peak=$(contract_output_path "${contract}" "${output_root}" 'file.seacr_control_peak')
seacr_no_control_peak=$(contract_output_path "${contract}" "${output_root}" 'file.seacr_no_control_peak')
spike_bam=$(contract_output_path "${contract}" "${output_root}" 'file.spike_bam')
spike_sequence_depth=$(contract_output_path "${contract}" "${output_root}" 'file.spike_sequence_depth')
spike_aligner_log=$(contract_output_path "${contract}" "${output_root}" 'file.spike_aligner_log')
rose2_relative=$(contract_require "${contract}" 'dir.rose2')
rose2_dir=$(contract_relative_path "${output_root}" "${rose2_relative}")

for output_file in \
    "${fastqc_r1}" "${fastqc_r2}" "${raw_bam}" "${sequence_depth}" \
    "${sorted_bam}" "${rmdup_bam}" "${filtered_bam}" "${filtered_bai}" \
    "${name_fixed_bam}" "${cpm_bigwig}" "${scale_factor}" "${aligner_log}" \
    "${duplicate_metrics}" "${bedgraph}"; do
    contract_ensure_parent "${output_file}"
done

bash "${script_dir}/run_fastqc.sh" \
    --fastq "${fastq1}" \
    --output-html "${fastqc_r1}"
bash "${script_dir}/run_fastqc.sh" \
    --fastq "${fastq2}" \
    --output-html "${fastqc_r2}"

if contract_is_true "${skip_trimmed}"; then
    analysis_fastq1=${fastq1}
    analysis_fastq2=${fastq2}
else
    [[ -s "${adapters}" ]] || {
        printf 'Adapter FASTA not found: %s\n' "${adapters}" >&2
        exit 1
    }
    bash "${script_dir}/run_trimmomatic.sh" \
        --fastq1 "${fastq1}" \
        --fastq2 "${fastq2}" \
        --r1-paired "${trimmed_r1_paired}" \
        --r1-unpaired "${trimmed_r1_unpaired}" \
        --r2-paired "${trimmed_r2_paired}" \
        --r2-unpaired "${trimmed_r2_unpaired}" \
        --adapters "${adapters}" \
        --threads "${threads}"
    analysis_fastq1=${trimmed_r1_paired}
    analysis_fastq2=${trimmed_r2_paired}
fi

[[ -e "${target_bed}" ]] || {
    printf 'Target chromosome BED not found: %s\n' "${target_bed}" >&2
    exit 1
}
bash "${script_dir}/align_genome.sh" \
    --index-prefix "${bowtie2_index}" \
    --target-bed "${target_bed}" \
    --fastq1 "${analysis_fastq1}" \
    --fastq2 "${analysis_fastq2}" \
    --output-bam "${raw_bam}" \
    --sequence-depth "${sequence_depth}" \
    --log "${aligner_log}" \
    --threads "${threads}"

bash "${script_dir}/run_picard_duplicates.sh" \
    --input-bam "${raw_bam}" \
    --sorted-bam "${sorted_bam}" \
    --rmdup-bam "${rmdup_bam}" \
    --metrics "${duplicate_metrics}"

bash "${script_dir}/get_CPM.sh" \
    --bam "${sorted_bam}" \
    --output-bigwig "${cpm_bigwig}" \
    --effective-genome-size "${effective_genome_size}"

bash "${script_dir}/filter_bam.sh" \
    --input-bam "${rmdup_bam}" \
    --filtered-bam "${filtered_bam}" \
    --filtered-bai "${filtered_bai}" \
    --name-fixed-bam "${name_fixed_bam}" \
    --min-mapq "${min_mapq}" \
    --threads "${threads}"

if contract_is_true "${spikein}"; then
    bash "${script_dir}/scaling_factor/align_spike-in_genome.sh" \
        --index-prefix "${spikein_index}" \
        --fastq1 "${analysis_fastq1}" \
        --fastq2 "${analysis_fastq2}" \
        --output-bam "${spike_bam}" \
        --sequence-depth "${spike_sequence_depth}" \
        --log "${spike_aligner_log}" \
        --threads "${threads}"

    Rscript "${script_dir}/scaling_factor/cal_scaling_factor_cutana.R" \
        --sample_path "${sequence_depth}" \
        --spike_in_path "${spike_sequence_depth}" \
        --out_path "${scale_factor}"
else
    printf '1\n' > "${scale_factor}"
fi

[[ -e "${chrom_sizes}" ]] || {
    printf 'Chromosome sizes file not found: %s\n' "${chrom_sizes}" >&2
    exit 1
}
bash "${script_dir}/convert_file.sh" \
    --bam "${name_fixed_bam}" \
    --output-bedgraph "${bedgraph}" \
    --scale-factor-file "${scale_factor}" \
    --chrom-sizes "${chrom_sizes}"

case "${peak_caller,,}" in
    macs2)
        bash "${script_dir}/run_macs2.sh" \
            --sample-bam "${filtered_bam}" \
            --output-peak "${macs2_peak}" \
            --output-sorted-peak "${macs2_sorted_peak}" \
            --output-summary "${macs2_summary}" \
            --control-bam "${control_bam}" \
            --is-tf "${is_tf}" \
            --genome-size "${macs2_genome_size}"
        ;;
    seacr)
        if [[ -n "${control_bedgraph}" ]]; then
            seacr_output=${seacr_control_peak}
        else
            seacr_output=${seacr_no_control_peak}
        fi
        bash "${script_dir}/run_seacr.sh" \
            --sample-bedgraph "${bedgraph}" \
            --output-peak "${seacr_output}" \
            --control-bedgraph "${control_bedgraph}"
        ;;
    *)
        printf "peak-caller must be 'macs2' or 'seacr'; received '%s'\n" \
            "${peak_caller}" >&2
        exit 2
        ;;
esac

if contract_is_true "${run_rose2}" && [[ "${peak_caller,,}" == 'seacr' ]]; then
    mkdir -p "${rose2_dir}"
    bash "${script_dir}/run_rose2.sh" \
        --bam "${filtered_bam}" \
        --peak "${seacr_output}" \
        --output-dir "${rose2_dir}" \
        --genome "${rose2_genome}"
fi
