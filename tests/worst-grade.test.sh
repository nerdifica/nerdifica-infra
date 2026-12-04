#!/usr/bin/env bash
# Tests for scripts/worst-grade (grades on stdin, one per line).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
WG="$ROOT/scripts/worst-grade"

t() { # name expected_rc expected_out input
  local out rc
  out=$(printf '%s' "$4" | bash "$WG" 2> /dev/null); rc=$?
  assert_eq "$1: exit" "$2" "$rc"
  [ -z "$3" ] || assert_eq "$1: output" "$3" "$out"
}
echo "worst-grade"
t "single" 0 "A+" $'A+\n'
t "worst of two" 0 "A-" $'A+\nA-\n'
t "order does not matter" 0 "B" $'B\nA\nA+\n'
t "T anywhere fails" 1 "T" $'A+\nT\n'
t "T first fails" 1 "T" $'T\nA+\n'
t "M fails" 1 "M" $'A\nM\n'
t "off-scale fails" 1 "" $'A\nZ\n'
t "null grade fails" 1 "" $'A\nnull\n'
t "empty line fails" 1 "" $'A\n\nA\n'
t "no input fails" 1 "" ""
t "only blank fails" 1 "" $'\n'
finish
