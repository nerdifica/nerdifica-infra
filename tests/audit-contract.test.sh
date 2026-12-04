#!/usr/bin/env bash
# Contract between scripts/nerdifica-deploy (producer of `audit`) and
# scripts/audit-eval (consumer). Static checks: the audit verb must be
# read-only and sit before the deploy lock and any .env change.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
DEPLOY="$ROOT/scripts/nerdifica-deploy"
EVAL="$ROOT/scripts/audit-eval"
OK="$ROOT/tests/fixtures/audit/ok.txt"

echo "audit contract"
script=$(<"$DEPLOY")
keys=$(bash "$EVAL" --list-keys)

# 1. every key the evaluator requires is emitted by the deploy script
missing=""
while IFS= read -r k; do
  case "$k" in
    CONTAINER_*_STATE)  pat='emit "CONTAINER_${' ; sfx="_STATE" ;;
    CONTAINER_*_HEALTH) pat='emit "CONTAINER_${' ; sfx="_HEALTH" ;;
    CONTAINER_*_EXIT)   pat='emit "CONTAINER_${' ; sfx="_EXIT" ;;
    IMAGE_*)            pat='emit "IMAGE_${' ; sfx="" ;;
    SSHD_*)             pat='emit "SSHD_${' ; sfx="" ;;
    *)                  pat="emit $k " ; sfx="" ;;
  esac
  case "$script" in *"$pat"*) ;; *) missing+=" $k"; continue ;; esac
  [ -z "$sfx" ] || case "$script" in *"$sfx\""*) ;; *) missing+=" $k" ;; esac
  case "$k" in SSHD_*) case "$script" in *"$(echo "${k#SSHD_}" | tr 'A-Z' 'a-z')"*) ;; *) missing+=" $k" ;; esac ;; esac
done <<< "$keys"
assert_eq "all required keys are emitted" "" "$missing"

# 2. ok.txt holds exactly the required key set
assert_eq "ok.txt keys == required keys" \
  "$(sort <<< "$keys")" "$(grep -oE '^[A-Z0-9_]+' "$OK" | sort)"

# 3. the audit branch comes before the lock and the .env handling
line_of() { grep -n -m1 -F -- "$1" "$DEPLOY" | cut -d: -f1; }
dispatch=$(line_of 'run_audit; exit 0')
assert_eq "audit dispatch exists" 1 "$([ -n "$dispatch" ] && echo 1 || echo 0)"
for marker in 'exec 9>' 'flock -w 600' 'touch "$ENV_FILE"' 'chown root:root' 'chmod 0600'; do
  l=$(line_of "$marker")
  assert_eq "audit dispatch before: $marker" 1 "$([ -n "$dispatch" ] && [ -n "$l" ] && [ "$dispatch" -lt "$l" ] && echo 1 || echo 0)"
done

# 4. read-only: no writes inside the audit function
body=$(sed -n '/^# --- audit begin/,/^# --- audit end/p' "$DEPLOY")
assert_eq "audit body extracted" 1 "$([ -n "$body" ] && echo 1 || echo 0)"
for bad in 'set_env' 'touch ' 'chown' 'chmod' 'sed -i' 'install ' 'docker compose up' 'docker compose pull' 'git ' 'rm -r'; do
  assert_not_contains "audit body has no '$bad'" "$body" "$bad"
done
assert_not_contains "audit never cats the env file" "$body" 'cat "$ENV_FILE"'
envrefs=$(grep -c 'ENV_FILE' <<< "$body" || true)
assert_eq "audit touches .env in one place only" 1 "$envrefs"
assert_contains "audit reads only API_TAG/SITE_TAG" "$body" '(API|SITE)_TAG'
lynis_line=$(grep -F 'lynis audit system' <<< "$body")
assert_contains "lynis runs from /" "$lynis_line" "cd /"
assert_contains "lynis output goes to /dev/null" "$lynis_line" '> /dev/null 2>&1'
assert_contains "audit ends with AUDIT_END=1" "$body" 'emit AUDIT_END 1'

# 5. argument handling (rejected before anything else runs)
out=$(bash "$DEPLOY" "audit x" 2>&1); rc=$?
assert_eq "'audit x' rejected" 1 "$rc"
assert_contains "'audit x' message" "$out" "audit takes no argument"
out=$(bash "$DEPLOY" audit extra 2>&1); rc=$?
assert_eq "'audit extra' rejected" 1 "$rc"

finish
