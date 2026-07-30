#!/usr/bin/env bash
set -euo pipefail

if (( $# < 12 )); then
    echo "Usage: run_cut_tag.sh FASTQ1 FASTQ2 OUT_DIR SAMPLE SCRIPT_DIR REF_DIR SKIP_TRIMMED NO_ROSE2 NO_SPIKEIN PEAK_CALLER CTRL_BEDGRAPH CTRL_BAM [IS_TF]" >&2
    exit 2
fi

raw_fastq1=$(realpath "$1")
raw_fastq2=$(realpath "$2")
out_dir=$(realpath -m "$3")
sample_name=$4
script_dir=$(realpath "$5")
ref_dir=$(realpath "$6")
skip_trimmed=$7
no_rose2=$8
no_spikein=$9
peak_caller=${10}
ctrl_bedgraph=${11}
ctrl_bam=${12}
is_tf=${13:-false}

if [[ -n "${ctrl_bedgraph}" && "${ctrl_bedgraph}" != 'false' ]]; then
    ctrl_bedgraph=$(realpath "${ctrl_bedgraph}")
fi
if [[ -n "${ctrl_bam}" && "${ctrl_bam}" != 'false' ]]; then
    ctrl_bam=$(realpath "${ctrl_bam}")
fi

is_true() {
    case "${1,,}" in
        true|yes|y|1) return 0 ;;
        false|no|n|0|'') return 1 ;;
        *) echo "Expected a boolean value, received '$1'" >&2; exit 2 ;;
    esac
}

mkdir -p \
    "${out_dir}/fastqc" \
    "${out_dir}/alignment/bam/bowtie2_summary" \
    "${out_dir}/peak_calling"

# FASTQ QC
bash "${script_dir}/run_fastqc.sh" "${out_dir}/fastqc" "${raw_fastq1}"
bash "${script_dir}/run_fastqc.sh" "${out_dir}/fastqc" "${raw_fastq2}"

# Adapter trimming
adapters="${ref_dir}/trimmomatic/adapters/NEBNext-PE.fa"
if is_true "${skip_trimmed}"; then
    fastq1=${raw_fastq1}
    fastq2=${raw_fastq2}
else
    [[ -s "${adapters}" ]] || {
        echo "Adapter FASTA not found: ${adapters}" >&2
        exit 1
    }
    (
        cd "${out_dir}"
        bash "${script_dir}/run_trimmomatic.sh" \
            "${raw_fastq1}" "${raw_fastq2}" "${sample_name}" "${adapters}"
    )
    fastq1="${out_dir}/trimmed_reads/${sample_name}_1P.fastq.gz"
    fastq2="${out_dir}/trimmed_reads/${sample_name}_2P.fastq.gz"
    [[ -s "${fastq1}" && -s "${fastq2}" ]] || {
        echo "Trimmomatic did not produce paired FASTQ files for ${sample_name}" >&2
        exit 1
    }
fi

# Human-genome alignment
alignment_folder="${out_dir}/alignment/bam"
ref_prefix="${ref_dir}/bowtie2_idx/GRCh38_no_alt_analysis_set_GCA_000001405.15.fasta"
target_ref_bed="${ref_dir}/bowtie2_idx/GRCh38_no_alt_chrom.bed"
[[ -s "${target_ref_bed}" ]] || {
    echo "Target chromosome BED not found: ${target_ref_bed}" >&2
    exit 1
}

bash "${script_dir}/align_genome.sh" \
    "${ref_prefix}" \
    "${target_ref_bed}" \
    "${fastq1}" \
    "${fastq2}" \
    "${alignment_folder}" \
    "${sample_name}" \
    "${alignment_folder}/bowtie2_summary/${sample_name}_bowtie2"

raw_bam="${alignment_folder}/${sample_name}_hg38_bowtie2.bam"
[[ -s "${raw_bam}" ]] || {
    echo "Genome alignment BAM not found: ${raw_bam}" >&2
    exit 1
}

# Coordinate sort, duplicate removal, CPM track, and MAPQ/proper-pair filtering
bash "${script_dir}/run_picard_duplicates.sh" \
    "${alignment_folder}" "${raw_bam}" "${sample_name}"

picard_sorted_bam="${alignment_folder}/${sample_name}_hg38_bowtie2_sorted.bam"
rmdup_bam="${alignment_folder}/${sample_name}_hg38_bowtie2_sorted_rmDup.bam"
[[ -s "${picard_sorted_bam}" && -s "${rmdup_bam}" ]] || {
    echo "Picard outputs are missing for ${sample_name}" >&2
    exit 1
}

bash "${script_dir}/get_CPM.sh" \
    "${picard_sorted_bam}" \
    "${alignment_folder}/${sample_name}_hg38_bowtie2_sorted_CPM.bw"

bash "${script_dir}/filter_bam.sh" "${rmdup_bam}" "${alignment_folder}"

filtered_bam="${alignment_folder}/${sample_name}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
name_fixed_bam="${alignment_folder}/${sample_name}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted_by_name_fixed.bam"
[[ -s "${filtered_bam}" && -s "${name_fixed_bam}" ]] || {
    echo "Filtered BAM outputs are missing for ${sample_name}" >&2
    exit 1
}

# Spike-in scaling factor
scale_factor="${alignment_folder}/${sample_name}.scaleFactor"
if is_true "${no_spikein}"; then
    printf '1\n' > "${scale_factor}"
else
    spike_ref="${ref_dir}/bowtie2_idx/ecoli"
    bash "${script_dir}/scaling_factor/align_spike-in_genome.sh" \
        "${spike_ref}" \
        "${fastq1}" \
        "${fastq2}" \
        "${alignment_folder}" \
        "${sample_name}" \
        "${alignment_folder}/bowtie2_summary/${sample_name}_spike-in_bowtie2"

    spike_depth="${alignment_folder}/${sample_name}_spike-in.seqDepth"
    sample_depth="${alignment_folder}/${sample_name}_hg38_bowtie2.seqDepth"
    [[ -s "${spike_depth}" && -s "${sample_depth}" ]] || {
        echo "Spike-in or sample sequencing-depth file is missing for ${sample_name}" >&2
        exit 1
    }

    Rscript "${script_dir}/scaling_factor/cal_scaling_factor_cutana.R" \
        --sample_path "${sample_depth}" \
        --spike_in_path "${spike_depth}" \
        --out_path "${scale_factor}"
fi

# BED and normalized bedGraph. BEDPE conversion expects name-grouped reads.
bed_folder="${out_dir}/alignment/bed"
mkdir -p "${bed_folder}"
chrom_sizes="${ref_dir}/hg38.chrom.sizes"
[[ -s "${chrom_sizes}" ]] || {
    echo "Chromosome sizes file not found: ${chrom_sizes}" >&2
    exit 1
}

bash "${script_dir}/convert_file.sh" \
    "${name_fixed_bam}" \
    "${bed_folder}" \
    "${sample_name}" \
    "${scale_factor}" \
    "${chrom_sizes}"

sample_bedgraph="${bed_folder}/${sample_name}_hg38_bowtie2_fragments_normalized.bedgraph"
[[ -e "${sample_bedgraph}" ]] || {
    echo "Normalized bedGraph not found: ${sample_bedgraph}" >&2
    exit 1
}

# Peak calling
case "${peak_caller,,}" in
    seacr)
        peak_folder="${out_dir}/peak_calling/SEACR"
        mkdir -p "${peak_folder}"
        bash "${script_dir}/run_seacr.sh" \
            "${sample_bedgraph}" \
            "${peak_folder}/${sample_name}_hg38" \
            "${ctrl_bedgraph}"
        ;;
    macs2)
        peak_folder="${out_dir}/peak_calling/macs2"
        mkdir -p "${peak_folder}"
        bash "${script_dir}/run_macs2.sh" \
            "${filtered_bam}" \
            "${peak_folder}/${sample_name}_hg38" \
            "${ctrl_bam}" \
            "${is_tf}"
        ;;
    *)
        echo "peak_caller must be 'macs2' or 'seacr'; received '${peak_caller}'" >&2
        exit 2
        ;;
esac

# ROSE2 is optional and only consumes SEACR peaks in the legacy implementation.
if ! is_true "${no_rose2}" && [[ "${peak_caller,,}" == 'seacr' ]]; then
    rose2_folder="${out_dir}/peak_calling/ROSE2"
    mkdir -p "${rose2_folder}"
    shopt -s nullglob
    seacr_peaks=("${out_dir}"/peak_calling/SEACR/*.stringent.bed)
    for peak in "${seacr_peaks[@]}"; do
        bash "${script_dir}/run_rose2.sh" \
            "${filtered_bam}" "${peak}" "${rose2_folder}"
    done
fi
