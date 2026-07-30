#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_cut_tag.sh \
  --fastq1 FILE --fastq2 FILE --output-root DIR --sample ID \
  --script-dir DIR --common-dir DIR --sample-manifest FILE \
  --skip-trimming BOOL --run-rose2 BOOL --use-spike-in BOOL \
  --peak-caller macs2|seacr --control-bedgraph FILE_OR_EMPTY \
  --control-bam FILE_OR_EMPTY --is-transcription-factor BOOL
USAGE
}

fastq1=''
fastq2=''
output_root=''
sample=''
script_dir=''
common_dir=''
sample_manifest=''
skip_trimming='false'
run_rose2='false'
use_spike_in='false'
peak_caller=''
control_bedgraph=''
control_bam=''
is_transcription_factor='false'

while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-root) output_root=${2:-}; shift 2 ;;
        --sample) sample=${2:-}; shift 2 ;;
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-manifest) sample_manifest=${2:-}; shift 2 ;;
        --skip-trimming) skip_trimming=${2:-}; shift 2 ;;
        --run-rose2) run_rose2=${2:-}; shift 2 ;;
        --use-spike-in) use_spike_in=${2:-}; shift 2 ;;
        --peak-caller) peak_caller=${2:-}; shift 2 ;;
        --control-bedgraph) control_bedgraph=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --is-transcription-factor) is_transcription_factor=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf "Unknown argument: %s\n" "$1" >&2; usage; exit 2 ;;
    esac
done

for required in fastq1 fastq2 output_root sample script_dir common_dir sample_manifest peak_caller; do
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

# shellcheck source=../common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"

mkdir -p "${output_root}"
manifest_sample_id=$(manifest_require "${sample_manifest}" 'sample.id')
[[ "${manifest_sample_id}" == "${sample}" ]] || {
    printf "Manifest sample '%s' does not match requested sample '%s'\n" \
        "${manifest_sample_id}" "${sample}" >&2
    exit 1
}

threads=$(manifest_require "${sample_manifest}" 'execution.threads')
min_mapq=$(manifest_require "${sample_manifest}" 'analysis.min_mapq')
effective_genome_size=$(manifest_require "${sample_manifest}" 'analysis.effective_genome_size')
macs2_genome_size=$(manifest_require "${sample_manifest}" 'analysis.macs2_genome_size')
rose2_genome=$(manifest_require "${sample_manifest}" 'analysis.rose2_genome')

adapter_fasta=$(manifest_require "${sample_manifest}" 'reference_assets.adapter_fasta')
bowtie2_index_prefix=$(manifest_require "${sample_manifest}" 'reference_assets.bowtie2_index_prefix')
included_regions_bed=$(manifest_require "${sample_manifest}" 'reference_assets.included_regions_bed')
chromosome_sizes=$(manifest_require "${sample_manifest}" 'reference_assets.chromosome_sizes')
spike_in_index_prefix=$(manifest_require "${sample_manifest}" 'reference_assets.spike_in_index_prefix')

fastqc_r1=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.fastqc_r1')
fastqc_r2=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.fastqc_r2')
trimmed_r1_paired=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.trimmed_r1_paired')
trimmed_r1_unpaired=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.trimmed_r1_unpaired')
trimmed_r2_paired=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.trimmed_r2_paired')
trimmed_r2_unpaired=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.trimmed_r2_unpaired')
raw_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.raw_bam')
sequence_depth=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.sequence_depth')
sorted_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.sorted_bam')
rmdup_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.rmdup_bam')
filtered_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.filtered_bam')
filtered_bai=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.filtered_bai')
name_fixed_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.name_fixed_bam')
cpm_bigwig=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.cpm_bigwig')
scale_factor=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.scale_factor')
aligner_log=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.aligner_log')
duplicate_metrics=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.duplicate_metrics')
bedgraph=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.bedgraph')
macs2_peak=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.macs2_peak')
macs2_sorted_peak=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.macs2_sorted_peak')
macs2_summary=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.macs2_summary')
seacr_control_peak=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.seacr_control_peak')
seacr_no_control_peak=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.seacr_no_control_peak')
spike_bam=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_bam')
spike_sequence_depth=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_sequence_depth')
spike_aligner_log=$(manifest_output_path "${sample_manifest}" "${output_root}" 'file.spike_aligner_log')
rose2_relative=$(manifest_require "${sample_manifest}" 'dir.rose2')
rose2_dir=$(safe_relative_path "${output_root}" "${rose2_relative}")

for output_file in \
    "${fastqc_r1}" "${fastqc_r2}" "${raw_bam}" "${sequence_depth}" \
    "${sorted_bam}" "${rmdup_bam}" "${filtered_bam}" "${filtered_bai}" \
    "${name_fixed_bam}" "${cpm_bigwig}" "${scale_factor}" "${aligner_log}" \
    "${duplicate_metrics}" "${bedgraph}"; do
    ensure_parent_dir "${output_file}"
done

bash "${script_dir}/run_fastqc.sh" \
    --fastq "${fastq1}" \
    --output-html "${fastqc_r1}"
bash "${script_dir}/run_fastqc.sh" \
    --fastq "${fastq2}" \
    --output-html "${fastqc_r2}"

if is_true "${skip_trimming}"; then
    analysis_fastq1=${fastq1}
    analysis_fastq2=${fastq2}
else
    [[ -s "${adapter_fasta}" ]] || {
        printf 'Adapter FASTA not found: %s\n' "${adapter_fasta}" >&2
        exit 1
    }
    bash "${script_dir}/run_trimmomatic.sh" \
        --fastq1 "${fastq1}" \
        --fastq2 "${fastq2}" \
        --r1-paired "${trimmed_r1_paired}" \
        --r1-unpaired "${trimmed_r1_unpaired}" \
        --r2-paired "${trimmed_r2_paired}" \
        --r2-unpaired "${trimmed_r2_unpaired}" \
        --adapter-fasta "${adapter_fasta}" \
        --threads "${threads}"
    analysis_fastq1=${trimmed_r1_paired}
    analysis_fastq2=${trimmed_r2_paired}
fi

[[ -e "${included_regions_bed}" ]] || {
    printf 'Included-regions BED not found: %s\n' "${included_regions_bed}" >&2
    exit 1
}
bash "${script_dir}/align_genome.sh" \
    --index-prefix "${bowtie2_index_prefix}" \
    --included-regions-bed "${included_regions_bed}" \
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

if is_true "${use_spike_in}"; then
    bash "${script_dir}/scaling_factor/align_spike-in_genome.sh" \
        --index-prefix "${spike_in_index_prefix}" \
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

[[ -e "${chromosome_sizes}" ]] || {
    printf 'Chromosome sizes file not found: %s\n' "${chromosome_sizes}" >&2
    exit 1
}
bash "${script_dir}/convert_file.sh" \
    --bam "${name_fixed_bam}" \
    --output-bedgraph "${bedgraph}" \
    --scale-factor-file "${scale_factor}" \
    --chromosome-sizes "${chromosome_sizes}"

case "${peak_caller,,}" in
    macs2)
        bash "${script_dir}/run_macs2.sh" \
            --sample-bam "${filtered_bam}" \
            --output-peak "${macs2_peak}" \
            --output-sorted-peak "${macs2_sorted_peak}" \
            --output-summary "${macs2_summary}" \
            --control-bam "${control_bam}" \
            --is-transcription-factor "${is_transcription_factor}" \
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

if is_true "${run_rose2}" && [[ "${peak_caller,,}" == 'seacr' ]]; then
    mkdir -p "${rose2_dir}"
    bash "${script_dir}/run_rose2.sh" \
        --bam "${filtered_bam}" \
        --peak "${seacr_output}" \
        --output-dir "${rose2_dir}" \
        --genome "${rose2_genome}"
fi
