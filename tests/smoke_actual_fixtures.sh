#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture_dir="${repo_dir}/tests/fixtures/actual/script"
data_dir="${repo_dir}/tests/data/fastq"
ref_dir="${repo_dir}/debug/stub/ref"
manifest="${repo_dir}/tests/expected/actual_outputs.txt"

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/cut-tag-fixture-smoke.XXXXXX")
cleanup() {
    if [[ "${KEEP_TEST_OUTPUTS:-false}" == true ]]; then
        printf 'Retained fixture smoke-test directory: %s\n' "${tmp_dir}" >&2
    else
        rm -rf "${tmp_dir}"
    fi
}
trap cleanup EXIT

run_sample() {
    local task_dir=$1
    local sample=$2
    local fastq_1=$3
    local fastq_2=$4
    local control_bedgraph=${5:-}
    local control_bam=${6:-}

    mkdir -p "${task_dir}"
    (
        cd "${task_dir}"
        bash "${fixture_dir}/main/run_cut_tag.sh" \
            "${fastq_1}" \
            "${fastq_2}" \
            "${sample}" \
            "${sample}" \
            "${fixture_dir}/main" \
            "${ref_dir}" \
            false \
            true \
            true \
            macs2 \
            "${control_bedgraph}" \
            "${control_bam}" \
            false
    )
}

control_task="${tmp_dir}/work/control"
rep1_task="${tmp_dir}/work/rep1"
rep2_task="${tmp_dir}/work/rep2"
pooled_task="${tmp_dir}/work/pooled"
idr_task="${tmp_dir}/work/idr"
post_task="${tmp_dir}/work/post"
results_dir="${tmp_dir}/results"

run_sample \
    "${control_task}" \
    IgG_rep1 \
    "${data_dir}/IgG_rep1_R1.fastq.gz" \
    "${data_dir}/IgG_rep1_R2.fastq.gz"

control_bam="${control_task}/IgG_rep1/alignment/bam/IgG_rep1_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
control_bedgraph="${control_task}/IgG_rep1/alignment/bed/IgG_rep1_hg38_bowtie2_fragments_normalized.bedgraph"

run_sample \
    "${rep1_task}" \
    H3K27ac_rep1 \
    "${data_dir}/H3K27ac_rep1_R1.fastq.gz" \
    "${data_dir}/H3K27ac_rep1_R2.fastq.gz" \
    "${control_bedgraph}" \
    "${control_bam}"

run_sample \
    "${rep2_task}" \
    H3K27ac_rep2 \
    "${data_dir}/H3K27ac_rep2_R1.fastq.gz" \
    "${data_dir}/H3K27ac_rep2_R2.fastq.gz" \
    "${control_bedgraph}" \
    "${control_bam}"

rep1_bam="${rep1_task}/H3K27ac_rep1/alignment/bam/H3K27ac_rep1_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
rep2_bam="${rep2_task}/H3K27ac_rep2/alignment/bam/H3K27ac_rep2_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
rep1_peak="${rep1_task}/H3K27ac_rep1/peak_calling/macs2/H3K27ac_rep1_hg38_peaks.narrowPeak"
rep2_peak="${rep2_task}/H3K27ac_rep2/peak_calling/macs2/H3K27ac_rep2_hg38_peaks.narrowPeak"

mkdir -p "${pooled_task}"
(
    cd "${pooled_task}"
    bash "${fixture_dir}/pooled_sample_processing/pooled_run_macs2.sh" \
        H3K27ac/H3K27ac \
        "${control_bam}" \
        "${rep1_bam}" \
        "${rep2_bam}"
)
pooled_peak="${pooled_task}/H3K27ac/H3K27ac_pooled_sorted_peaks.narrowPeak"

mkdir -p "${idr_task}"
(
    cd "${idr_task}"
    bash "${fixture_dir}/pooled_sample_processing/run_idr.sh" \
        "${rep1_peak}" \
        "${rep2_peak}" \
        "${pooled_peak}" \
        H3K27ac
)

mkdir -p "${post_task}/post_processing/sample_results"
cp -a "${control_task}/IgG_rep1" "${post_task}/post_processing/sample_results/"
cp -a "${rep1_task}/H3K27ac_rep1" "${post_task}/post_processing/sample_results/"
cp -a "${rep2_task}/H3K27ac_rep2" "${post_task}/post_processing/sample_results/"
(
    cd "${post_task}"
    bash "${fixture_dir}/post_processing/run_QC.sh" \
        "${fixture_dir}/post_processing/QC" \
        post_processing/sample_results
    bash "${fixture_dir}/post_processing/symlink_final_result.sh" \
        "${post_task}/post_processing/sample_results" \
        "${post_task}/post_processing/final_results"
)

mkdir -p "${results_dir}/samples" "${results_dir}/pooled_peaks" "${results_dir}/idr"
cp -a "${control_task}/IgG_rep1" "${results_dir}/samples/"
cp -a "${rep1_task}/H3K27ac_rep1" "${results_dir}/samples/"
cp -a "${rep2_task}/H3K27ac_rep2" "${results_dir}/samples/"
cp -a "${pooled_task}/H3K27ac" "${results_dir}/pooled_peaks/"
cp -a "${idr_task}/H3K27ac" "${results_dir}/idr/"
cp -a "${post_task}/post_processing" "${results_dir}/"

python3 "${repo_dir}/tests/assert_manifest.py" "${results_dir}" "${manifest}" nonempty

grep -Fq $'IgG_rep1\tNONE' "${results_dir}/samples/IgG_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep1\tIgG_rep1' "${results_dir}/samples/H3K27ac_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep2\tIgG_rep1' "${results_dir}/samples/H3K27ac_rep2/dependency_check.tsv"
grep -Fq '#control=IgG_rep1' "${results_dir}/pooled_peaks/H3K27ac/H3K27ac_pooled_sorted_peaks.narrowPeak"
grep -Fq '#replicate_1=H3K27ac_rep1' "${results_dir}/pooled_peaks/H3K27ac/H3K27ac_pooled_sorted_peaks.narrowPeak"
grep -Fq '#replicate_2=H3K27ac_rep2' "${results_dir}/pooled_peaks/H3K27ac/H3K27ac_pooled_sorted_peaks.narrowPeak"
grep -Fq '#idr=passed' "${results_dir}/idr/H3K27ac/H3K27ac_pooled_sorted_peaks.idr.narrowPeak"

printf 'PASS: executable fixture scripts preserve control dependencies and replicate ordering\n'
