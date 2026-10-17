#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB_ROOT="${1:-${ROOT_DIR}/android/src/main/cpp/fluidsynth/lib}"

while IFS= read -r library; do
  relative_path="${library#${LIB_ROOT}/}"
  echo "== ${relative_path} =="
  sha256sum "${library}"
  file "${library}"
  readelf -d "${library}" \
    | sed -n 's/.*Shared library: \[\(.*\)\]/NEEDED \1/p'
  readelf -lW "${library}" \
    | awk '$1 == "LOAD" { align[$NF] = 1 } END { for (value in align) print "LOAD_ALIGN " value }' \
    | sort
done < <(find "${LIB_ROOT}" -type f -name '*.so' -print | sort)
