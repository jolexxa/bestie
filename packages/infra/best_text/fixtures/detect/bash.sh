#!/usr/bin/env bash
set -euo pipefail

for file in "$@"; do
  if [[ -f "$file" ]]; then
    echo "processing $file"
    gzip -k "$file"
  fi
done
