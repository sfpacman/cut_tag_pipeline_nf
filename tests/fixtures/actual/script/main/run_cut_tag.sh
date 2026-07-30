#!/usr/bin/env bash
set -euo pipefail

if (( $# < 12 )); then
    echo "Usage: run_cut_tag.sh FASTQ1 FASTQ2 OUT_DIR SAMPLE SCRIPT_DIR REF_DIR SKIP_TRIMMED NO_ROSE2 NO_SPIKEIN PEAK_CALLER CTRL_BEDGRAPH CTRL_BAM [IS_TF]" >&2
    exit 2
fi

fastq_1=$1
fastq_2=$2
out_dir=$3
sample=$4
peak_caller=${10,,}
control_bedgraph=${11}
control_bam=${12}

[[ -s "${fastq_1}" && -s "${fastq_2}" ]] || {
    echo "Fixture FASTQ inputs are missing for ${sample}" >&2
    exit 1
}
gzip -t "${fastq_1}" "${fastq_2}"

control_id=NONE
if [[ -n "${control_bam}" || -n "${control_bedgraph}" ]]; then
    [[ -n "${control_bam}" && -n "${control_bedgraph}" ]] || {
        echo "Treatment ${sample} received an incomplete control pair" >&2
        exit 1
    }
    [[ -s "${control_bam}" && -s "${control_bedgraph}" ]] || {
        echo "Treatment ${sample} received empty control files" >&2
        exit 1
    }

    control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bam}")
    bedgraph_control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bedgraph}")
    [[ -n "${control_id}" && "${control_id}" == "${bedgraph_control_id}" ]] || {
        echo "Treatment ${sample} received mismatched control BAM and bedGraph files" >&2
        exit 1
    }
fi

mkdir -p \
    "${out_dir}/alignment/bam/bowtie2_summary" \
    "${out_dir}/alignment/bam/picard_summary" \
    "${out_dir}/alignment/bed" \
    "${out_dir}/fastqc" \
    "${out_dir}/peak_calling/macs2" \
    "${out_dir}/peak_calling/SEACR" \
    "${out_dir}/QC_summary"

write_marker() {
    local output_file=$1
    local artifact=$2
    printf 'sample=%s\nartifact=%s\ncontrol=%s\n' \
        "${sample}" "${artifact}" "${control_id}" > "${output_file}"
}

raw_bam="${out_dir}/alignment/bam/${sample}_hg38_bowtie2.bam"
filtered_bam="${out_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
name_fixed_bam="${out_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted_by_name_fixed.bam"
bedgraph="${out_dir}/alignment/bed/${sample}_hg38_bowtie2_fragments_normalized.bedgraph"

write_marker "${raw_bam}" raw_bam
write_marker "${filtered_bam}" filtered_bam
write_marker "${filtered_bam}.bai" bam_index
write_marker "${name_fixed_bam}" name_fixed_bam
write_marker "${out_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_CPM.bw" cpm_bigwig
write_marker "${out_dir}/alignment/bam/${sample}_fragmentLen.txt" fragment_length
printf '1\n' > "${out_dir}/alignment/bam/${sample}.scaleFactor"
write_marker "${out_dir}/alignment/bam/bowtie2_summary/${sample}_bowtie2.log" bowtie2_log
write_marker "${out_dir}/alignment/bam/picard_summary/${sample}_hg38_bowtie2_picard_rmDup.txt" picard_log
write_marker "${bedgraph}" normalized_bedgraph
write_marker "${out_dir}/fastqc/${sample}_R1_fastqc.html" fastqc_r1
write_marker "${out_dir}/fastqc/${sample}_R2_fastqc.html" fastqc_r2
printf 'sample,control,status\n%s,%s,ok\n' "${sample}" "${control_id}" \
    > "${out_dir}/QC_summary/${sample}_qc_summary.csv"
printf 'sample\tcontrol\n%s\t%s\n' "${sample}" "${control_id}" \
    > "${out_dir}/dependency_check.tsv"

case "${peak_caller}" in
    macs2)
        peak_prefix="${out_dir}/peak_calling/macs2/${sample}_hg38"
        printf 'chr1\t100\t200\t%s_peak\t1000\t.\t10\t20\t30\t50\n' "${sample}" \
            > "${peak_prefix}_peaks.narrowPeak"
        cp "${peak_prefix}_peaks.narrowPeak" "${peak_prefix}_sorted_peaks.narrowPeak"
        write_marker "${peak_prefix}_macs2_summary.txt" macs2_summary
        ;;
    seacr)
        if [[ "${control_id}" == NONE ]]; then
            peak_file="${out_dir}/peak_calling/SEACR/${sample}_hg38_seacr_top0.01.peak.stringent.bed"
        else
            peak_file="${out_dir}/peak_calling/SEACR/${sample}_hg38_seacr_ctrl.peak.stringent.bed"
        fi
        printf 'chr1\t100\t200\t1\n' > "${peak_file}"
        ;;
    *)
        echo "Unsupported peak caller in test fixture: ${peak_caller}" >&2
        exit 2
        ;;
esac
