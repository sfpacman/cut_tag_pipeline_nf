#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: filter_bam.sh --input-bam FILE --filtered-bam FILE --filtered-bai FILE \
  --name-fixed-bam FILE --min-mapq N [--threads N]
USAGE
}

input_bam=''; filtered_bam=''; filtered_bai=''; name_fixed_bam=''
min_mapq=''; threads=1
while (( $# > 0 )); do
    case "$1" in
        --input-bam) input_bam=${2:-}; shift 2 ;;
        --filtered-bam) filtered_bam=${2:-}; shift 2 ;;
        --filtered-bai) filtered_bai=${2:-}; shift 2 ;;
        --name-fixed-bam) name_fixed_bam=${2:-}; shift 2 ;;
        --min-mapq) min_mapq=${2:-}; shift 2 ;;
        --threads) threads=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in input_bam filtered_bam filtered_bai name_fixed_bam min_mapq; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ "${min_mapq}" =~ ^[0-9]+$ ]] || { echo 'min-mapq must be a non-negative integer' >&2; exit 2; }
[[ "${threads}" =~ ^[1-9][0-9]*$ ]] || { echo 'threads must be a positive integer' >&2; exit 2; }
[[ -s "${input_bam}" ]] || { echo "Input BAM not found: ${input_bam}" >&2; exit 1; }

mkdir -p "$(dirname "${filtered_bam}")" "$(dirname "${filtered_bai}")" "$(dirname "${name_fixed_bam}")"
tmp_dir=$(mktemp -d "$(dirname "${filtered_bam}")/.filter-bam.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT

mapq_bam="${tmp_dir}/mapq.bam"
name_sorted_bam="${tmp_dir}/name-sorted.bam"
fixmate_bam="${tmp_dir}/fixmate.bam"
coordinate_bam="${tmp_dir}/coordinate.bam"
proper_pair_bam="${tmp_dir}/proper-pair.bam"

samtools view -@ "${threads}" -q "${min_mapq}" -b "${input_bam}" -o "${mapq_bam}"
samtools sort -@ "${threads}" -n -o "${name_sorted_bam}" "${mapq_bam}"
samtools fixmate -m "${name_sorted_bam}" "${fixmate_bam}"
cp "${fixmate_bam}" "${name_fixed_bam}"
samtools sort -@ "${threads}" -o "${coordinate_bam}" "${fixmate_bam}"
samtools view -@ "${threads}" -bf 0x2 -o "${proper_pair_bam}" "${coordinate_bam}"
mv "${proper_pair_bam}" "${filtered_bam}"

if ! samtools index -@ "${threads}" -o "${filtered_bai}" "${filtered_bam}"; then
    samtools index -@ "${threads}" "${filtered_bam}"
    generated_index="${filtered_bam}.bai"
    [[ -e "${generated_index}" ]] || {
        echo "samtools did not create an index for ${filtered_bam}" >&2
        exit 1
    }
    mv "${generated_index}" "${filtered_bai}"
fi
