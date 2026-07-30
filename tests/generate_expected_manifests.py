#!/usr/bin/env python3
"""Generate Stage 3 expected-output manifests for the non-default test contract."""

from pathlib import Path

SAMPLES = ["IgG_rep1", "H3K27ac_rep1", "H3K27ac_rep2"]
GROUP = "H3K27ac"
GENOME = "testref"
ALIGNER = "bt2"
MAPQ = 7

LAYOUT = {
    "samples_publish": "artifacts/sample_runs",
    "pooled_publish": "artifacts/pooled_runs",
    "idr_publish": "artifacts/idr_runs",
    "postprocess_root": "reports/postprocess",
    "postprocess_samples": "staged_samples",
    "final_results": "deliverables",
    "sample_dir": "sample-{sample}",
    "group_dir": "group-{group}",
    "fastqc": "quality/fastqc",
    "trimmed": "reads/trimmed",
    "bam": "mapping/bam",
    "bedgraph": "tracks/bedgraph",
    "aligner_summary": "quality/alignment",
    "duplicate_summary": "quality/duplicates",
    "macs2": "peaks/macs2",
    "seacr": "peaks/seacr",
    "rose2": "peaks/rose2",
    "qc_summary": "quality/summary",
    "final_bam": "files/bam",
    "final_cpm": "files/cpm",
    "final_peak": "files/peaks",
    "final_macs2_peak": "files/peaks/macs2",
    "final_seacr_peak": "files/peaks/seacr",
    "final_aligner_qc": "quality/alignment",
    "final_duplicate_qc": "quality/duplicates",
    "final_fastqc": "quality/fastqc",
    "final_fragment_length": "quality/fragments",
}

NAMING = {
    "contract": "contract.tsv",
    "trimmed_r1_paired": "{sample}.R1.paired.fastq.gz",
    "trimmed_r1_unpaired": "{sample}.R1.unpaired.fastq.gz",
    "trimmed_r2_paired": "{sample}.R2.paired.fastq.gz",
    "trimmed_r2_unpaired": "{sample}.R2.unpaired.fastq.gz",
    "raw_bam": "{stem}.raw.bam",
    "sequence_depth": "{stem}.depth.txt",
    "sorted_bam": "{stem}.sorted.bam",
    "rmdup_bam": "{stem}.rmdup.bam",
    "filtered_bam": "{stem}.q{mapq}.proper.bam",
    "filtered_bai": "{stem}.q{mapq}.proper.bam.bai",
    "name_fixed_bam": "{stem}.q{mapq}.namefix.bam",
    "cpm_bigwig": "{stem}.cpm.bw",
    "scale_factor": "{sample}.scale.txt",
    "fragment_length": "{sample}.fragment.txt",
    "aligner_log": "{sample}.{aligner}.log",
    "duplicate_metrics": "{stem}.duplicates.txt",
    "bedgraph": "{stem}.normalized.bedgraph",
    "fastqc_r1": "{sample}.R1.fastqc.html",
    "fastqc_r2": "{sample}.R2.fastqc.html",
    "qc_summary": "{sample}.qc.csv",
    "no_peak_frip": "{sample}.no_peak.frip",
    "macs2_peak": "{sample}.{genome}.peaks.narrowPeak",
    "macs2_sorted_peak": "{sample}.{genome}.peaks.sorted.narrowPeak",
    "macs2_summary": "{sample}.{genome}.macs2.log",
    "pooled_peak": "{group}.pooled.narrowPeak",
    "pooled_summary": "{group}.pooled.macs2.log",
    "idr_peak": "{group}.idr.narrowPeak",
    "idr_summary": "{group}.idr.log",
    "final_qc_summary": "combined_qc.csv",
    "final_frip_summary": "combined_frip.txt",
    "run_summary": "run_samples.tsv",
}


def sample_paths(sample: str) -> dict[str, str]:
    root = LAYOUT["sample_dir"].format(sample=sample)
    stem = f"{sample}.{GENOME}.{ALIGNER}"
    values = {
        key: value.format(sample=sample, stem=stem, genome=GENOME, aligner=ALIGNER, mapq=MAPQ)
        for key, value in NAMING.items()
        if key not in {"pooled_peak", "pooled_summary", "idr_peak", "idr_summary",
                       "final_qc_summary", "final_frip_summary", "run_summary"}
    }
    files = {
        "contract": values["contract"],
        "trimmed_r1_paired": f"{LAYOUT['trimmed']}/{values['trimmed_r1_paired']}",
        "trimmed_r1_unpaired": f"{LAYOUT['trimmed']}/{values['trimmed_r1_unpaired']}",
        "trimmed_r2_paired": f"{LAYOUT['trimmed']}/{values['trimmed_r2_paired']}",
        "trimmed_r2_unpaired": f"{LAYOUT['trimmed']}/{values['trimmed_r2_unpaired']}",
        "raw_bam": f"{LAYOUT['bam']}/{values['raw_bam']}",
        "sequence_depth": f"{LAYOUT['bam']}/{values['sequence_depth']}",
        "sorted_bam": f"{LAYOUT['bam']}/{values['sorted_bam']}",
        "rmdup_bam": f"{LAYOUT['bam']}/{values['rmdup_bam']}",
        "filtered_bam": f"{LAYOUT['bam']}/{values['filtered_bam']}",
        "filtered_bai": f"{LAYOUT['bam']}/{values['filtered_bai']}",
        "name_fixed_bam": f"{LAYOUT['bam']}/{values['name_fixed_bam']}",
        "cpm_bigwig": f"{LAYOUT['bam']}/{values['cpm_bigwig']}",
        "scale_factor": f"{LAYOUT['bam']}/{values['scale_factor']}",
        "fragment_length": f"{LAYOUT['bam']}/{values['fragment_length']}",
        "aligner_log": f"{LAYOUT['aligner_summary']}/{values['aligner_log']}",
        "duplicate_metrics": f"{LAYOUT['duplicate_summary']}/{values['duplicate_metrics']}",
        "bedgraph": f"{LAYOUT['bedgraph']}/{values['bedgraph']}",
        "fastqc_r1": f"{LAYOUT['fastqc']}/{values['fastqc_r1']}",
        "fastqc_r2": f"{LAYOUT['fastqc']}/{values['fastqc_r2']}",
        "qc_summary": f"{LAYOUT['qc_summary']}/{values['qc_summary']}",
        "no_peak_frip": f"{LAYOUT['qc_summary']}/{values['no_peak_frip']}",
        "macs2_peak": f"{LAYOUT['macs2']}/{values['macs2_peak']}",
        "macs2_sorted_peak": f"{LAYOUT['macs2']}/{values['macs2_sorted_peak']}",
        "macs2_summary": f"{LAYOUT['macs2']}/{values['macs2_summary']}",
    }
    return {"root": root, **files}


def process_outputs(sample: str) -> list[str]:
    p = sample_paths(sample)
    keys = [
        "raw_bam", "sequence_depth", "sorted_bam", "rmdup_bam", "filtered_bam",
        "filtered_bai", "name_fixed_bam", "cpm_bigwig", "scale_factor", "aligner_log",
        "duplicate_metrics", "bedgraph", "fastqc_r1", "fastqc_r2",
        "trimmed_r1_paired", "trimmed_r1_unpaired", "trimmed_r2_paired", "trimmed_r2_unpaired",
        "macs2_peak", "macs2_sorted_peak", "macs2_summary",
    ]
    prefix = f"{LAYOUT['samples_publish']}/{p['root']}"
    return [f"{prefix}/{p[key]}" for key in keys]


def final_outputs(sample: str) -> list[str]:
    p = sample_paths(sample)
    final_root = f"{LAYOUT['postprocess_root']}/{LAYOUT['final_results']}"
    return [
        f"{final_root}/{LAYOUT['final_bam']}/{Path(p['filtered_bam']).name}",
        f"{final_root}/{LAYOUT['final_bam']}/{Path(p['filtered_bai']).name}",
        f"{final_root}/{LAYOUT['final_cpm']}/{Path(p['cpm_bigwig']).name}",
        f"{final_root}/{LAYOUT['final_fragment_length']}/{Path(p['fragment_length']).name}",
        f"{final_root}/{LAYOUT['final_fastqc']}/{Path(p['fastqc_r1']).name}",
        f"{final_root}/{LAYOUT['final_fastqc']}/{Path(p['fastqc_r2']).name}",
        f"{final_root}/{LAYOUT['final_aligner_qc']}/{Path(p['aligner_log']).name}",
        f"{final_root}/{LAYOUT['final_duplicate_qc']}/{Path(p['duplicate_metrics']).name}",
        f"{final_root}/{LAYOUT['final_macs2_peak']}/{Path(p['macs2_peak']).name}",
    ]


def write_manifest(path: Path, header: str, entries: list[str]) -> None:
    unique = list(dict.fromkeys(entries))
    path.write_text(header + "\n" + "\n".join(unique) + "\n")
    print(f"{path}: {len(unique)} paths")


def main() -> None:
    group_root = LAYOUT["group_dir"].format(group=GROUP)
    pooled = f"{LAYOUT['pooled_publish']}/{group_root}/{NAMING['pooled_peak'].format(group=GROUP)}"
    pooled_summary = f"{LAYOUT['pooled_publish']}/{group_root}/{NAMING['pooled_summary'].format(group=GROUP)}"
    idr = f"{LAYOUT['idr_publish']}/{group_root}/{NAMING['idr_peak'].format(group=GROUP)}"
    idr_summary = f"{LAYOUT['idr_publish']}/{group_root}/{NAMING['idr_summary'].format(group=GROUP)}"
    final_root = f"{LAYOUT['postprocess_root']}/{LAYOUT['final_results']}"
    run_summary = f"{LAYOUT['postprocess_root']}/{NAMING['run_summary']}"

    stub_entries: list[str] = []
    for sample in SAMPLES:
        stub_entries.extend(process_outputs(sample))
    stub_entries.extend([pooled, pooled_summary, idr, idr_summary])
    for sample in SAMPLES:
        stub_entries.extend(final_outputs(sample))
    stub_entries.extend([
        f"{final_root}/{NAMING['final_qc_summary']}",
        f"{final_root}/{NAMING['final_frip_summary']}",
        run_summary,
    ])

    actual_entries = list(stub_entries)
    for sample in SAMPLES:
        p = sample_paths(sample)
        sample_root = f"{LAYOUT['samples_publish']}/{p['root']}"
        actual_entries.extend([
            f"{sample_root}/{p['contract']}",
            f"{sample_root}/dependency_check.tsv",
        ])
    actual_entries.extend([
        f"{final_root}/integration_summary.tsv",
        f"{final_root}/postprocess_qc.tsv",
    ])

    expected = Path(__file__).resolve().parent / "expected"
    expected.mkdir(parents=True, exist_ok=True)
    write_manifest(
        expected / "stub_outputs.txt",
        "# Stage 3 non-default contract; listed stub outputs must exist and be zero bytes.",
        stub_entries,
    )
    write_manifest(
        expected / "actual_outputs.txt",
        "# Stage 3 non-default contract; listed integration outputs must exist and be non-empty.",
        actual_entries,
    )


if __name__ == "__main__":
    main()
