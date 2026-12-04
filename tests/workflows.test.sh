#!/usr/bin/env bash
# Static checks on .github/workflows: pinned actions, minimal permissions.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
SA="$ROOT/.github/workflows/security-audit.yml"

echo "workflows"
unpinned=""
for f in "$ROOT"/.github/workflows/*.yml; do
  while IFS= read -r line; do
    case "$line" in *uses:*@[0-9a-f]*) ;; *) unpinned+=" [$(basename "$f")] $line" ;; esac
    [[ $line =~ @[0-9a-f]{40}([[:space:]]|$) ]] || unpinned+=" [$(basename "$f")] $line"
  done < <(grep -E '^\s*-?\s*uses:' "$f")
done
assert_eq "every action is pinned by commit SHA" "" "$unpinned"

[ -f "$SA" ] || { fail "security-audit.yml exists"; finish; }
yml=$(<"$SA")
assert_contains "top-level permissions are empty" "$yml" $'\npermissions: {}\n'
assert_contains "weekly schedule" "$yml" 'cron: "0 7 * * 1"'
assert_contains "manual run with simulate_failure" "$yml" "simulate_failure:"
assert_contains "single concurrency group" "$yml" "group: security-audit"
assert_not_contains "audit.txt is never uploaded" "$yml" "path: audit.txt"
# external data must reach run: through env, never interpolated
bad=$(awk '/^ *run: /{r=1} /^ *run: *\|/{r=1; next} r && /\$\{\{ *(inputs|github\.event|needs\.[a-z]+\.outputs)/{print} /^ *- (name|uses|id):|^ {6}[a-z-]+:/{r=0}' "$SA")
assert_eq "no \${{ }} of external data inside run blocks" "" "$bad"
# docker images are pinned by digest
nodigest=$(grep -E 'docker run|ghcr.io/(zaproxy|testssl)|rhysd/actionlint' "$SA" | grep -E 'ghcr.io/(zaproxy|testssl)' | grep -v '@sha256:' || true)
assert_eq "third-party images pinned by digest" "" "$nodigest"
finish
