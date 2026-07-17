#!/usr/bin/env bash
set -euo pipefail

solc_bin="${SOLC:-solc}"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="${repo_root}/build"

mkdir -p "${build_dir}"

for source in "${repo_root}"/contracts/*.sol; do
  printf 'compiling %s\n' "${source##*/}"
  "${solc_bin}" --bin --abi --overwrite -o "${build_dir}" "${source}"
done
