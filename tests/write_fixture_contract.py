#!/usr/bin/env python3
"""Write a sample output-contract.tsv for the executable Stage 3 fixtures."""

from __future__ import annotations

import argparse
from pathlib import Path

from generate_expected_manifests import ALIGNER, GENOME, LAYOUT, MAPQ, sample_paths


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--sample", required=True)
    parser.add_argument("--role", required=True, choices=("control", "sample"))
    parser.add_argument("--group", required=True)
    parser.add_argument("--replicate", required=True, type=int)
    parser.add_argument("--peak-caller", default="macs2", choices=("macs2", "seacr"))
    parser.add_argument("--ref-dir", required=True, type=Path)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    paths = sample_paths(args.sample)
    ref = args.ref_dir.resolve()

    entries: list[tuple[str, str]] = [
        ("contract.schema", "1"),
        ("sample.id", args.sample),
        ("sample.role", args.role),
        ("sample.group", args.group),
        ("sample.replicate", str(args.replicate)),
        ("sample.peak_caller", args.peak_caller),
        ("runtime.genome", GENOME),
        ("runtime.aligner", ALIGNER),
        ("runtime.min_mapq", str(MAPQ)),
        ("runtime.effective_genome_size", "1000000"),
        ("runtime.macs2_genome_size", "1000000"),
        ("runtime.idr_threshold", "0.1"),
        ("runtime.rose2_genome", "TESTREF"),
        ("reference.fasta", str(ref / "genome.fa")),
        ("reference.bowtie2_index", str(ref / "bowtie2_idx" / "testref")),
        ("reference.chrom_sizes", str(ref / "testref.chrom.sizes")),
        ("reference.chrom_bed", str(ref / "testref.chrom.bed")),
        ("reference.adapters", str(ref / "adapters.fa")),
        ("reference.spikein_index", str(ref / "spikein" / "ecoli")),
    ]

    for key in (
        "fastqc",
        "trimmed",
        "bam",
        "bedgraph",
        "aligner_summary",
        "duplicate_summary",
        "macs2",
        "seacr",
        "rose2",
        "qc_summary",
    ):
        entries.append((f"dir.{key}", LAYOUT[key]))

    for key, value in paths.items():
        if key != "root":
            entries.append((f"file.{key}", value))

    # Keys used only by optional branches are still present so the contract
    # has the same explicit interface as a production contract.
    stem = f"{args.sample}.{GENOME}.{ALIGNER}"
    entries.extend(
        [
            ("file.seacr_control_peak", f"{LAYOUT['seacr']}/{args.sample}.{GENOME}.control.stringent.bed"),
            ("file.seacr_no_control_peak", f"{LAYOUT['seacr']}/{args.sample}.{GENOME}.top001.stringent.bed"),
            ("file.spike_bam", f"{LAYOUT['bam']}/{stem}.spike.bam"),
            ("file.spike_sequence_depth", f"{LAYOUT['bam']}/{stem}.spike.depth.txt"),
            ("file.spike_aligner_log", f"{LAYOUT['aligner_summary']}/{args.sample}.spike.log"),
        ]
    )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        "".join(f"{key}\t{value}\n" for key, value in entries),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
