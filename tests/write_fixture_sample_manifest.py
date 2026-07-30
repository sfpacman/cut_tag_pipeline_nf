#!/usr/bin/env python3
"""Write a sample run manifest for the executable Stage 3 fixtures."""

from __future__ import annotations

import argparse
from pathlib import Path

from generate_expected_output_manifests import (
    ALIGNER,
    GENOME_ID,
    MAPQ,
    OUTPUT_DIRECTORIES,
    sample_paths,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--sample", required=True)
    parser.add_argument("--role", required=True, choices=("control", "sample"))
    parser.add_argument("--replicate-group", required=True)
    parser.add_argument("--replicate-number", required=True, type=int)
    parser.add_argument("--peak-caller", default="macs2", choices=("macs2", "seacr"))
    parser.add_argument("--ref-dir", required=True, type=Path)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    paths = sample_paths(args.sample)
    ref = args.ref_dir.resolve()

    entries: list[tuple[str, str]] = [
        ("manifest.schema_version", "1"),
        ("sample.id", args.sample),
        ("sample.role", args.role),
        ("sample.replicate_group", args.replicate_group),
        ("sample.replicate_number", str(args.replicate_number)),
        ("sample.peak_caller", args.peak_caller),
        ("analysis.genome_id", GENOME_ID),
        ("software.aligner", ALIGNER),
        ("analysis.min_mapq", str(MAPQ)),
        ("execution.threads", "1"),
        ("analysis.effective_genome_size", "1000000"),
        ("analysis.macs2_genome_size", "1000000"),
        ("analysis.rose2_genome", "TESTREF"),
        ("reference_assets.adapter_fasta", str(ref / "adapters.fa")),
        ("reference_assets.bowtie2_index_prefix", str(ref / "bowtie2_idx" / "testref")),
        ("reference_assets.included_regions_bed", str(ref / "testref.chrom.bed")),
        ("reference_assets.chromosome_sizes", str(ref / "testref.chrom.sizes")),
        ("reference_assets.spike_in_index_prefix", str(ref / "spike_in" / "ecoli")),
    ]

    manifest_directory_keys = {
        "fastqc": "fastqc_dir",
        "trimmed_reads": "trimmed_reads_dir",
        "bam": "bam_dir",
        "bedgraph": "bedgraph_dir",
        "alignment_logs": "alignment_log_dir",
        "duplicate_metrics": "duplicate_metrics_dir",
        "macs2": "macs2_dir",
        "seacr": "seacr_dir",
        "rose2": "rose2_dir",
        "qc_summary": "qc_summary_dir",
    }
    for manifest_key, config_key in manifest_directory_keys.items():
        entries.append((f"dir.{manifest_key}", OUTPUT_DIRECTORIES[config_key]))

    for key, value in paths.items():
        if key != "sample_dir":
            entries.append((f"file.{key}", value))

    # Optional branch paths remain present to match the production manifest schema.
    alignment_stem = f"{args.sample}.{GENOME_ID}.{ALIGNER}"
    entries.extend(
        [
            (
                "file.seacr_control_peak",
                f"{OUTPUT_DIRECTORIES['seacr_dir']}/{args.sample}.{GENOME_ID}.control.stringent.bed",
            ),
            (
                "file.seacr_no_control_peak",
                f"{OUTPUT_DIRECTORIES['seacr_dir']}/{args.sample}.{GENOME_ID}.top001.stringent.bed",
            ),
            ("file.spike_bam", f"{OUTPUT_DIRECTORIES['bam_dir']}/{alignment_stem}.spike.bam"),
            (
                "file.spike_sequence_depth",
                f"{OUTPUT_DIRECTORIES['bam_dir']}/{alignment_stem}.spike.depth.txt",
            ),
            (
                "file.spike_aligner_log",
                f"{OUTPUT_DIRECTORIES['alignment_log_dir']}/{args.sample}.spike.log",
            ),
        ]
    )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        "".join(f"{key}\t{value}\n" for key, value in entries),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
