#!/usr/bin/env bash
# Tests for scripts/zap-rc <exit code of zap-baseline.py> <zap.json>.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
ZR="$ROOT/scripts/zap-rc"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo '{"site":[]}' > "$tmp/zap.json"
: > "$tmp/empty.json"

t() { # name expected_rc rc json
  bash "$ZR" "$3" "$4" > /dev/null 2>&1
  assert_eq "$1" "$2" "$?"
}
echo "zap-rc"
t "rc 0 with report passes" 0 0 "$tmp/zap.json"
for rc in 1 2 3 124 125 126 127 137 255; do t "rc $rc fails" 1 "$rc" "$tmp/zap.json"; done
t "rc 0 without report fails" 1 0 "$tmp/missing.json"
t "rc 0 with empty report fails" 1 0 "$tmp/empty.json"
t "non-numeric rc fails" 1 "abc" "$tmp/zap.json"
t "empty rc fails" 1 "" "$tmp/zap.json"
bash "$ZR" 0 > /dev/null 2>&1; assert_eq "missing args fail" 1 "$?"
finish
