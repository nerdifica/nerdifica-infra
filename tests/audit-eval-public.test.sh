#!/usr/bin/env bash
# `audit-eval --public`: the table that goes to the public job summary has no
# values and no informational rows.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
EVAL="$ROOT/scripts/audit-eval"
FX="$ROOT/tests/fixtures/audit"

echo "audit-eval --public"
OUT=$(bash "$EVAL" --public < "$FX/ok.txt"); RC=$?
assert_eq "ok.txt exits 0" 0 "$RC"
assert_contains "header without values" "$OUT" "| verificação | resultado |"
assert_contains "check rows stay" "$OUT" "| UFW_ACTIVE | OK |"
assert_contains "ends with FAILED=0" "$(tail -n1 <<< "$OUT")" "FAILED=0"
for hidden in KERNEL UPTIME_DAYS UPDATES_PENDING UPDATES_SECURITY_PENDING IMAGE_ API_TAG SITE_TAG LYNIS_VERSION DEPLOY_LOCK_BUSY; do
  assert_not_contains "no $hidden row" "$OUT" "$hidden"
done
for leak in sha256 6.8.0 ghcr.io 0123456789abcdef 22/tcp ubuntu; do
  assert_not_contains "no value '$leak'" "$OUT" "$leak"
done

OUT=$(bash "$EVAL" --public < "$FX/bad-ufw.txt"); RC=$?
assert_eq "bad-ufw exits 1" 1 "$RC"
assert_contains "failing check shows FAIL" "$OUT" "| UFW_ACTIVE | FAIL |"
assert_not_contains "failing row has no value" "$OUT" "| UFW_ACTIVE | 0 |"
assert_contains "FAILED=1" "$(tail -n1 <<< "$OUT")" "FAILED=1"

# an unusable image digest is a FAIL and must not be hidden with the info rows
sed 's/^IMAGE_SITE=.*/IMAGE_SITE=unknown/' "$FX/ok.txt" > "$FX/../.pub.txt"
OUT=$(bash "$EVAL" --public < "$FX/../.pub.txt"); RC=$?
rm -f "$FX/../.pub.txt"
assert_eq "bad image digest exits 1" 1 "$RC"
assert_contains "bad image digest row shown" "$OUT" "| IMAGE_SITE | FAIL |"

# the full mode keeps values
OUT=$(bash "$EVAL" < "$FX/ok.txt")
assert_contains "full mode keeps values" "$OUT" "| KERNEL | 6.8.0-1030-aws | OK |"
finish
