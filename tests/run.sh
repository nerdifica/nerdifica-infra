#!/usr/bin/env bash
# Runs every tests/*.test.sh (no dependencies). Exit 1 if any file fails.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
failed=0
for t in tests/*.test.sh; do
  echo "== $t"
  if ! bash "$t"; then failed=$((failed + 1)); fi
done
if [ "$failed" -ne 0 ]; then echo "FAILED: $failed test file(s)"; exit 1; fi
echo "all test files passed"
