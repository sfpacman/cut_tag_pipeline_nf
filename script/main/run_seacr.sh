#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: run_seacr.sh --sample-bedgraph FILE --output-peak FILE --control-bedgraph FILE_OR_EMPTY' >&2
}

sample_bedgraph=''; output_peak=''; control_bedgraph=''
while (( $# > 0 )); do
    case "$1" in
        --sample-bedgraph) sample_bedgraph=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --control-bedgraph) control_bedgraph=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

[[ -n "${sample_bedgraph}" && -n "${output_peak}" ]] || { usage; exit 2; }
[[ -e "${sample_bedgraph}" ]] || { echo "bedGraph not found: ${sample_bedgraph}" >&2; exit 1; }
if [[ -n "${control_bedgraph}" ]]; then
    [[ -e "${control_bedgraph}" ]] || { echo "Control bedGraph not found: ${control_bedgraph}" >&2; exit 1; }
fi

seacr=$(command -v SEACR_1.3.sh) || {
    echo 'SEACR_1.3.sh was not found in PATH' >&2
    exit 1
}
mkdir -p "$(dirname "${output_peak}")"
tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.seacr.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
prefix="${tmp_dir}/seacr_result"

if [[ -n "${control_bedgraph}" ]]; then
    bash "${seacr}" "${sample_bedgraph}" "${control_bedgraph}" non stringent "${prefix}"
else
    bash "${seacr}" "${sample_bedgraph}" 0.01 non stringent "${prefix}"
fi

mapfile -t generated_peaks < <(find "${tmp_dir}" -maxdepth 1 -type f -name '*.stringent.bed' -print)
(( ${#generated_peaks[@]} == 1 )) || {
    echo "SEACR produced ${#generated_peaks[@]} stringent peak files; expected one" >&2
    exit 1
}
mv "${generated_peaks[0]}" "${output_peak}"
