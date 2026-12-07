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
bad=$(awk '
  { match($0, /^ */); ind = RLENGTH }
  inrun && $0 !~ /^ *$/ && ind <= runind { inrun = 0 }
  inrun && /\$\{\{ *(inputs|github\.event|needs\.[a-z]+\.outputs)/ { print }
  /^ *(- )?run:/ { inrun = 1; runind = ind }
' "$SA")
assert_eq "no \${{ }} of external data inside run blocks" "" "$bad"
# docker images are pinned by digest
nodigest=$(grep -E 'docker run|ghcr.io/(zaproxy|testssl)|rhysd/actionlint' "$SA" | grep -E 'ghcr.io/(zaproxy|testssl)' | grep -v '@sha256:' || true)
assert_eq "third-party images pinned by digest" "" "$nodigest"
# the audit never sees the deploy key: own environment, own forced key
assert_contains "audit job uses the audit environment" "$yml" $'environment:
      name: audit
'
assert_contains "audit job reads the audit key" "$yml" 'secrets.AUDIT_SSH_KEY'
assert_not_contains "audit job never reads the deploy key" "$yml" 'DEPLOY_SSH_KEY'
assert_not_contains "audit job not in the production environment" "$yml" 'name: production'
assert_contains "server job only runs from master" "$yml" "if: \${{ github.ref == 'refs/heads/master' }}"
assert_contains "public summary table" "$yml" "scripts/audit-eval --public"
assert_not_contains "trivy output is not printed" "$yml" "cat trivy"
assert_contains "trivy writes json, not a table" "$yml" "--format json --output trivy.json"
assert_contains "zap exit code goes through zap-rc" "$yml" 'scripts/zap-rc "$rc"'
assert_contains "ssl labs worst grade goes through worst-grade" "$yml" "scripts/worst-grade"
finish
