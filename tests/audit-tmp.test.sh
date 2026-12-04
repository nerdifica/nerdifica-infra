#!/usr/bin/env bash
# The audit tempfile must live in a global so the EXIT trap (which runs after
# run_audit returns, under set -u) can still see it and delete it.
set -euo pipefail
cd "$(dirname "$0")/.."
. tests/lib.sh
body=$(awk '/^run_audit\(\) \{/,/^}/' scripts/nerdifica-deploy)
if grep -Eq 'local[^#]*\btmp\b' <<< "$body"; then fail "audit tempfile is a local variable"; else pass "audit tempfile is not local"; fi
if grep -q "trap 'rm -f -- \"\${AUDIT_TMP:-}\"' EXIT" <<< "$body"; then pass "EXIT trap removes AUDIT_TMP safely under set -u"; else fail "EXIT trap missing or unsafe"; fi
# Simulate: a function sets the global and returns; the trap must not error.
out=$(bash -euc 'f(){ AUDIT_TMP=$(mktemp); trap '"'"'rm -f -- "${AUDIT_TMP:-}"'"'"' EXIT; }; f; echo "$AUDIT_TMP"' 2>&1)
if [ -n "$out" ] && [ ! -e "$out" ]; then pass "tempfile removed at exit without error"; else fail "tempfile left behind: $out"; fi
finish
