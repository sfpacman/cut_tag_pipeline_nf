#!/usr/bin/env python3
"""Validate files listed in a repository-relative expected-output manifest."""

from __future__ import annotations

import argparse
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path, help="Output directory used as the expected-output root")
    parser.add_argument("manifest", type=Path, help="Expected-output manifest containing relative paths")
    parser.add_argument(
        "mode",
        choices=("empty", "nonempty"),
        help="Require zero-byte files or files containing at least one byte",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    paths = [
        line.strip()
        for line in args.manifest.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    if not paths:
        raise SystemExit(f"Expected-output manifest contains no paths: {args.manifest}")
    if len(paths) != len(set(paths)):
        raise SystemExit(f"Expected-output manifest contains duplicate paths: {args.manifest}")

    problems: list[str] = []
    for relative_path in paths:
        output_path = args.root / relative_path
        if not output_path.is_file():
            problems.append(f"missing: {relative_path}")
            continue
        size = output_path.stat().st_size
        if args.mode == "empty" and size != 0:
            problems.append(f"expected zero bytes, found {size}: {relative_path}")
        elif args.mode == "nonempty" and size == 0:
            problems.append(f"expected non-empty file: {relative_path}")

    if problems:
        raise SystemExit("Expected-output manifest validation failed:\n" + "\n".join(f"  - {p}" for p in problems))

    print(f"PASS: {len(paths)} {args.mode} outputs match {args.manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
