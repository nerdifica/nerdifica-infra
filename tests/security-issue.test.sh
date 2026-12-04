#!/usr/bin/env bash
# Tests for scripts/security-issue with a fake `gh` on PATH.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
SI="$ROOT/scripts/security-issue"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
# Fake gh: logs every call; `issue list` answers with $FAKE_GH_ISSUE (the real
# gh would apply the --jq expression itself).
printf '%s\n' "$*" >> "$FAKE_GH_LOG"
if [ "$1 $2" = "issue list" ]; then printf '%s' "${FAKE_GH_ISSUE:-}"; fi
exit 0
FAKE
chmod +x "$tmp/bin/gh"
printf 'corpo do relatorio\n' > "$tmp/body.md"

run() { # mode [issue-number]; sets LOG and RC
  : > "$tmp/gh.log"
  PATH="$tmp/bin:$PATH" GH_REPO=nerdifica/nerdifica-infra RUN_URL=https://example.test/run/1 \
    FAKE_GH_LOG="$tmp/gh.log" FAKE_GH_ISSUE="${2:-}" bash "$SI" "$1" "$tmp/body.md" > /dev/null 2>&1
  RC=$?
  LOG=$(<"$tmp/gh.log")
}

echo "security-issue"
run fail
assert_eq "fail without issue: exit 0" 0 "$RC"
assert_contains "fail without issue: creates label" "$LOG" "label create security-audit"
assert_contains "fail without issue: creates issue" "$LOG" "issue create"
assert_contains "fail without issue: title" "$LOG" "Auditoria semanal de segurança falhando"
assert_contains "fail without issue: label" "$LOG" "--label security-audit"
assert_contains "fail without issue: body" "$LOG" "--body-file $tmp/body.md"
assert_not_contains "fail without issue: no comment" "$LOG" "issue comment"

run fail 42
assert_eq "fail with issue: exit 0" 0 "$RC"
assert_contains "fail with issue: comments on it" "$LOG" "issue comment 42"
assert_not_contains "fail with issue: does not create" "$LOG" "issue create"
assert_not_contains "fail with issue: does not close" "$LOG" "issue close"

run pass 42
assert_eq "pass with issue: exit 0" 0 "$RC"
assert_contains "pass with issue: comment text" "$LOG" "voltou ao verde em https://example.test/run/1"
assert_contains "pass with issue: closes" "$LOG" "issue close 42"

run pass
assert_eq "pass without issue: exit 0" 0 "$RC"
assert_not_contains "pass without issue: no create" "$LOG" "create"
assert_not_contains "pass without issue: no comment" "$LOG" "comment"
assert_not_contains "pass without issue: no close" "$LOG" "close"

run bogus
assert_eq "invalid mode rejected" 1 "$RC"
PATH="$tmp/bin:$PATH" GH_REPO="" RUN_URL="" FAKE_GH_LOG="$tmp/gh.log" bash "$SI" fail "$tmp/body.md" > /dev/null 2>&1
assert_eq "missing GH_REPO/RUN_URL rejected" 1 "$?"
finish
