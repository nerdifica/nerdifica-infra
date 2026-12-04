#!/usr/bin/env bash
# Tests for scripts/grade-check <obtained> <minimum>.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
GC="$ROOT/scripts/grade-check"

t() { # name expected_rc obtained minimum
  bash "$GC" "$3" "$4" > /dev/null 2>&1
  assert_eq "$1" "$2" "$?"
}
echo "grade-check"
t "A+ >= A" 0 "A+" "A"
t "A >= A" 0 "A" "A"
t "A- < A" 1 "A-" "A"
t "B+ >= B+" 0 "B+" "B+"
t "B < B+" 1 "B" "B+"
t "A >= B+" 0 "A" "B+"
t "A+ >= B+" 0 "A+" "B+"
t "C < B-" 1 "C" "B-"
t "F < A" 1 "F" "A"
t "T fails" 1 "T" "B+"
t "M fails" 1 "M" "B+"
t "empty fails" 1 "" "B+"
t "unknown fails" 1 "Z" "B+"
t "unknown minimum fails" 1 "A" "Z"
t "missing args fail" 1 "" ""
bash "$GC" "A" > /dev/null 2>&1; assert_eq "one arg fails" 1 "$?"
finish
