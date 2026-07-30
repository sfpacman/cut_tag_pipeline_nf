#!/usr/bin/env bash

# Shared parser for the two-column TSV contracts emitted by run.nf.
# Source this file; do not execute it directly.

contract_error() {
    printf 'output contract error: %s\n' "$*" >&2
    return 1
}

contract_get() {
    local contract_file=$1
    local key=$2

    [[ -f "${contract_file}" ]] || {
        contract_error "file not found: ${contract_file}"
        return 1
    }

    awk -F '\t' -v wanted="${key}" '
        $1 == wanted {
            sub(/^[^\t]*\t/, "")
            print
            found = 1
            exit
        }
        END {
            if (!found) {
                exit 1
            }
        }
    ' "${contract_file}"
}

contract_require() {
    local contract_file=$1
    local key=$2
    local value

    value=$(contract_get "${contract_file}" "${key}") || {
        contract_error "missing key '${key}' in ${contract_file}"
        return 1
    }
    [[ -n "${value}" ]] || {
        contract_error "key '${key}' is empty in ${contract_file}"
        return 1
    }
    printf '%s\n' "${value}"
}

contract_relative_path() {
    local output_root=$1
    local relative_path=$2

    [[ -n "${relative_path}" ]] || {
        contract_error 'relative path is empty'
        return 1
    }
    [[ "${relative_path}" != /* ]] || {
        contract_error "path must be relative: ${relative_path}"
        return 1
    }
    case "/${relative_path}/" in
        */../*|*/./*)
            contract_error "path contains a traversal segment: ${relative_path}"
            return 1
            ;;
    esac
    [[ "${relative_path}" != *$'\t'* && "${relative_path}" != *$'\n'* ]] || {
        contract_error "path contains a tab or newline: ${relative_path}"
        return 1
    }

    printf '%s/%s\n' "${output_root%/}" "${relative_path}"
}

contract_output_path() {
    local contract_file=$1
    local output_root=$2
    local key=$3
    local relative_path

    relative_path=$(contract_require "${contract_file}" "${key}") || return 1
    contract_relative_path "${output_root}" "${relative_path}"
}

contract_ensure_parent() {
    local output_file=$1
    mkdir -p "$(dirname "${output_file}")"
}

contract_is_true() {
    case "${1,,}" in
        true|yes|y|1) return 0 ;;
        false|no|n|0|'') return 1 ;;
        *)
            printf "Expected a boolean value, received '%s'\n" "$1" >&2
            return 2
            ;;
    esac
}
