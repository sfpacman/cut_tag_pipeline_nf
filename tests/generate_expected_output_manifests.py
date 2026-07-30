#!/usr/bin/env python3
"""Generate expected-output manifests for the Stage 3 custom-path tests."""

from pathlib import Path

SAMPLES = ["IgG_rep1", "H3K27ac_rep1", "H3K27ac_rep2"]
REPLICATE_GROUP = "H3K27ac"
GENOME_ID = "testref"
ALIGNER = "bowtie2"
MAPQ = 7

OUTPUT_DIRECTORIES = {
    "sample_results_dir": "artifacts/sample_runs",
    "pooled_results_dir": "artifacts/pooled_runs",
    "idr_results_dir": "artifacts/idr_runs",
    "post_processing_dir": "reports/postprocess",
    "post_processing_samples_dir": "staged_samples",
    "final_results_dir": "deliverables",
    "sample_dir_template": "sample-{sample}",
    "replicate_group_dir_template": "group-{replicate_group}",
    "fastqc_dir": "quality/fastqc",
    "trimmed_reads_dir": "reads/trimmed",
    "bam_dir": "mapping/bam",
    "bedgraph_dir": "tracks/bedgraph",
    "alignment_log_dir": "quality/alignment",
    "duplicate_metrics_dir": "quality/duplicates",
    "macs2_dir": "peaks/macs2",
    "seacr_dir": "peaks/seacr",
    "rose2_dir": "peaks/rose2",
    "qc_summary_dir": "quality/summary",
    "final_bam_dir": "files/bam",
    "final_cpm_dir": "files/cpm",
    "final_macs2_peak_dir": "files/peaks/macs2",
    "final_seacr_peak_dir": "files/peaks/seacr",
    "final_alignment_log_dir": "quality/alignment",
    "final_duplicate_metrics_dir": "quality/duplicates",
    "final_fastqc_dir": "quality/fastqc",
    "final_fragment_length_dir": "quality/fragments",
}

OUTPUT_FILENAME_TEMPLATES = {
    "sample_manifest": "sample-run-manifest.tsv",
    "alignment_stem": "{sample}.{genome_id}.{aligner}",
    "trimmed_r1_paired": "{sample}.R1.paired.fastq.gz",
    "trimmed_r1_unpaired": "{sample}.R1.unpaired.fastq.gz",
    "trimmed_r2_paired": "{sample}.R2.paired.fastq.gz",
    "trimmed_r2_unpaired": "{sample}.R2.unpaired.fastq.gz",
    "raw_bam": "{alignment_stem}.raw.bam",
    "sequence_depth": "{alignment_stem}.depth.txt",
    "sorted_bam": "{alignment_stem}.sorted.bam",
    "rmdup_bam": "{alignment_stem}.rmdup.bam",
    "filtered_bam": "{alignment_stem}.q{mapq}.proper.bam",
    "filtered_bai": "{alignment_stem}.q{mapq}.proper.bam.bai",
    "name_fixed_bam": "{alignment_stem}.q{mapq}.namefix.bam",
    "cpm_bigwig": "{alignment_stem}.cpm.bw",
    "scale_factor": "{sample}.scale.txt",
    "fragment_length": "{sample}.fragment.txt",
    "aligner_log": "{sample}.{aligner}.log",
    "duplicate_metrics": "{alignment_stem}.duplicates.txt",
    "bedgraph": "{alignment_stem}.normalized.bedgraph",
    "fastqc_r1": "{sample}.R1.fastqc.html",
    "fastqc_r2": "{sample}.R2.fastqc.html",
    "qc_summary": "{sample}.qc.csv",
    "no_peak_frip": "{sample}.no_peak.frip",
    "macs2_peak": "{sample}.{genome_id}.peaks.narrowPeak",
    "macs2_sorted_peak": "{sample}.{genome_id}.peaks.sorted.narrowPeak",
    "macs2_summary": "{sample}.{genome_id}.macs2.log",
    "pooled_peak": "{replicate_group}.pooled.narrowPeak",
    "pooled_summary": "{replicate_group}.pooled.macs2.log",
    "idr_peak": "{replicate_group}.idr.narrowPeak",
    "idr_summary": "{replicate_group}.idr.log",
    "final_qc_summary": "combined_qc.csv",
    "final_frip_summary": "combined_frip.txt",
    "run_summary": "run_samples.tsv",
}


def render(template: str, *, sample: str = "", alignment_stem: str = "", replicate_group: str = "") -> str:
    return template.format(
        sample=sample,
        alignment_stem=alignment_stem,
        replicate_group=replicate_group,
        genome_id=GENOME_ID,
        aligner=ALIGNER,
        mapq=MAPQ,
    )


def sample_paths(sample: str) -> dict[str, str]:
    sample_dir = render(OUTPUT_DIRECTORIES["sample_dir_template"], sample=sample)
    alignment_stem = render(OUTPUT_FILENAME_TEMPLATES["alignment_stem"], sample=sample)
    excluded = {
        "alignment_stem",
        "pooled_peak",
        "pooled_summary",
        "idr_peak",
        "idr_summary",
        "final_qc_summary",
        "final_frip_summary",
        "run_summary",
    }
    names = {
        key: render(value, sample=sample, alignment_stem=alignment_stem)
        for key, value in OUTPUT_FILENAME_TEMPLATES.items()
        if key not in excluded
    }
    files = {
        "sample_manifest": names["sample_manifest"],
        "trimmed_r1_paired": f"{OUTPUT_DIRECTORIES['trimmed_reads_dir']}/{names['trimmed_r1_paired']}",
        "trimmed_r1_unpaired": f"{OUTPUT_DIRECTORIES['trimmed_reads_dir']}/{names['trimmed_r1_unpaired']}",
        "trimmed_r2_paired": f"{OUTPUT_DIRECTORIES['trimmed_reads_dir']}/{names['trimmed_r2_paired']}",
        "trimmed_r2_unpaired": f"{OUTPUT_DIRECTORIES['trimmed_reads_dir']}/{names['trimmed_r2_unpaired']}",
        "raw_bam": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['raw_bam']}",
        "sequence_depth": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['sequence_depth']}",
        "sorted_bam": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['sorted_bam']}",
        "rmdup_bam": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['rmdup_bam']}",
        "filtered_bam": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['filtered_bam']}",
        "filtered_bai": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['filtered_bai']}",
        "name_fixed_bam": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['name_fixed_bam']}",
        "cpm_bigwig": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['cpm_bigwig']}",
        "scale_factor": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['scale_factor']}",
        "fragment_length": f"{OUTPUT_DIRECTORIES['bam_dir']}/{names['fragment_length']}",
        "aligner_log": f"{OUTPUT_DIRECTORIES['alignment_log_dir']}/{names['aligner_log']}",
        "duplicate_metrics": f"{OUTPUT_DIRECTORIES['duplicate_metrics_dir']}/{names['duplicate_metrics']}",
        "bedgraph": f"{OUTPUT_DIRECTORIES['bedgraph_dir']}/{names['bedgraph']}",
        "fastqc_r1": f"{OUTPUT_DIRECTORIES['fastqc_dir']}/{names['fastqc_r1']}",
        "fastqc_r2": f"{OUTPUT_DIRECTORIES['fastqc_dir']}/{names['fastqc_r2']}",
        "qc_summary": f"{OUTPUT_DIRECTORIES['qc_summary_dir']}/{names['qc_summary']}",
        "no_peak_frip": f"{OUTPUT_DIRECTORIES['qc_summary_dir']}/{names['no_peak_frip']}",
        "macs2_peak": f"{OUTPUT_DIRECTORIES['macs2_dir']}/{names['macs2_peak']}",
        "macs2_sorted_peak": f"{OUTPUT_DIRECTORIES['macs2_dir']}/{names['macs2_sorted_peak']}",
        "macs2_summary": f"{OUTPUT_DIRECTORIES['macs2_dir']}/{names['macs2_summary']}",
    }
    return {"sample_dir": sample_dir, **files}


def process_outputs(sample: str) -> list[str]:
    paths = sample_paths(sample)
    keys = [
        "raw_bam", "sequence_depth", "sorted_bam", "rmdup_bam", "filtered_bam",
        "filtered_bai", "name_fixed_bam", "cpm_bigwig", "scale_factor", "aligner_log",
        "duplicate_metrics", "bedgraph", "fastqc_r1", "fastqc_r2",
        "trimmed_r1_paired", "trimmed_r1_unpaired", "trimmed_r2_paired", "trimmed_r2_unpaired",
        "macs2_peak", "macs2_sorted_peak", "macs2_summary",
    ]
    prefix = f"{OUTPUT_DIRECTORIES['sample_results_dir']}/{paths['sample_dir']}"
    return [f"{prefix}/{paths[key]}" for key in keys]


def final_outputs(sample: str) -> list[str]:
    paths = sample_paths(sample)
    final_root = (
        f"{OUTPUT_DIRECTORIES['post_processing_dir']}/"
        f"{OUTPUT_DIRECTORIES['final_results_dir']}"
    )
    return [
        f"{final_root}/{OUTPUT_DIRECTORIES['final_bam_dir']}/{Path(paths['filtered_bam']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_bam_dir']}/{Path(paths['filtered_bai']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_cpm_dir']}/{Path(paths['cpm_bigwig']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_fragment_length_dir']}/{Path(paths['fragment_length']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_fastqc_dir']}/{Path(paths['fastqc_r1']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_fastqc_dir']}/{Path(paths['fastqc_r2']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_alignment_log_dir']}/{Path(paths['aligner_log']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_duplicate_metrics_dir']}/{Path(paths['duplicate_metrics']).name}",
        f"{final_root}/{OUTPUT_DIRECTORIES['final_macs2_peak_dir']}/{Path(paths['macs2_peak']).name}",
    ]


def write_expected_output_manifest(path: Path, header: str, entries: list[str]) -> None:
    unique = list(dict.fromkeys(entries))
    path.write_text(header + "\n" + "\n".join(unique) + "\n", encoding="utf-8")
    print(f"{path}: {len(unique)} paths")


def main() -> None:
    group_dir = render(
        OUTPUT_DIRECTORIES["replicate_group_dir_template"],
        replicate_group=REPLICATE_GROUP,
    )
    pooled = (
        f"{OUTPUT_DIRECTORIES['pooled_results_dir']}/{group_dir}/"
        f"{render(OUTPUT_FILENAME_TEMPLATES['pooled_peak'], replicate_group=REPLICATE_GROUP)}"
    )
    pooled_summary = (
        f"{OUTPUT_DIRECTORIES['pooled_results_dir']}/{group_dir}/"
        f"{render(OUTPUT_FILENAME_TEMPLATES['pooled_summary'], replicate_group=REPLICATE_GROUP)}"
    )
    idr = (
        f"{OUTPUT_DIRECTORIES['idr_results_dir']}/{group_dir}/"
        f"{render(OUTPUT_FILENAME_TEMPLATES['idr_peak'], replicate_group=REPLICATE_GROUP)}"
    )
    idr_summary = (
        f"{OUTPUT_DIRECTORIES['idr_results_dir']}/{group_dir}/"
        f"{render(OUTPUT_FILENAME_TEMPLATES['idr_summary'], replicate_group=REPLICATE_GROUP)}"
    )
    final_root = (
        f"{OUTPUT_DIRECTORIES['post_processing_dir']}/"
        f"{OUTPUT_DIRECTORIES['final_results_dir']}"
    )
    run_summary = (
        f"{OUTPUT_DIRECTORIES['post_processing_dir']}/"
        f"{OUTPUT_FILENAME_TEMPLATES['run_summary']}"
    )

    stub_entries: list[str] = []
    for sample in SAMPLES:
        stub_entries.extend(process_outputs(sample))
    stub_entries.extend([pooled, pooled_summary, idr, idr_summary])
    for sample in SAMPLES:
        stub_entries.extend(final_outputs(sample))
    stub_entries.extend([
        f"{final_root}/{OUTPUT_FILENAME_TEMPLATES['final_qc_summary']}",
        f"{final_root}/{OUTPUT_FILENAME_TEMPLATES['final_frip_summary']}",
        run_summary,
    ])

    actual_entries = list(stub_entries)
    for sample in SAMPLES:
        paths = sample_paths(sample)
        sample_root = f"{OUTPUT_DIRECTORIES['sample_results_dir']}/{paths['sample_dir']}"
        actual_entries.extend([
            f"{sample_root}/{paths['sample_manifest']}",
            f"{sample_root}/dependency_check.tsv",
        ])
    actual_entries.extend([
        f"{final_root}/integration_summary.tsv",
        f"{final_root}/postprocess_qc.tsv",
    ])

    expected = Path(__file__).resolve().parent / "expected"
    expected.mkdir(parents=True, exist_ok=True)
    write_expected_output_manifest(
        expected / "stub_outputs.txt",
        "# Stage 3 custom output configuration; listed stub outputs must exist and be zero bytes.",
        stub_entries,
    )
    write_expected_output_manifest(
        expected / "actual_outputs.txt",
        "# Stage 3 custom output configuration; listed integration outputs must exist and be non-empty.",
        actual_entries,
    )


if __name__ == "__main__":
    main()
