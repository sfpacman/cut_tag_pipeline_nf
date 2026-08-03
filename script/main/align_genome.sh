#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: align_genome.sh --index-prefix PREFIX --included-regions-bed FILE \
  --fastq1 FILE --fastq2 FILE --output-bam FILE \
  --sequence-depth FILE --log FILE [--threads N]
USAGE
}

index_prefix=''; included_regions_bed=''; fastq1=''; fastq2=''; output_bam=''
sequence_depth=''; log_file=''; threads=1
while (( $# > 0 )); do
    case "$1" in
        --index-prefix) index_prefix=${2:-}; shift 2 ;;
        --included-regions-bed) included_regions_bed=${2:-}; shift 2 ;;
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-bam) output_bam=${2:-}; shift 2 ;;
        --sequence-depth) sequence_depth=${2:-}; shift 2 ;;
        --log) log_file=${2:-}; shift 2 ;;
        --threads) threads=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in index_prefix included_regions_bed fastq1 fastq2 output_bam sequence_depth log_file; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ "${threads}" =~ ^[1-9][0-9]*$ ]] || { echo 'threads must be a positive integer' >&2; exit 2; }
[[ -s "${fastq1}" && -s "${fastq2}" && -e "${included_regions_bed}" ]] || {
    echo 'Alignment FASTQ or included-regions BED input is missing' >&2
    exit 1
}

mkdir -p "$(dirname "${output_bam}")" "$(dirname "${sequence_depth}")" "$(dirname "${log_file}")"
tmp_bam=$(mktemp "$(dirname "${output_bam}")/.target-filter.XXXXXX.bam")
trap 'rm -f "${tmp_bam}"' EXIT

bowtie2 --mm -p "${threads}" --end-to-end --very-sensitive \
    --no-mixed --no-discordant --phred33 -I 10 -X 700 \
    -x "${index_prefix}" -1 "${fastq1}" -2 "${fastq2}" 2> "${log_file}" \
    | samtools view -1 -F 0x04 -b -S /dev/stdin > "${output_bam}"

samtools view -b -L "${included_regions_bed}" -o "${tmp_bam}" "${output_bam}"
mv "${tmp_bam}" "${output_bam}"

samtools view -F 0x04 "${output_bam}" \
    | cut -f 1 \
    | sort -u \
    | wc -l \
    | awk '{print $1}' > "${sequence_depth}"
