#!/usr/bin/env bash
# Tests for scripts/audit-eval against the fixtures in tests/fixtures/audit.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
EVAL="$ROOT/scripts/audit-eval"
FX="$ROOT/tests/fixtures/audit"

run() { # stdin file [env assignments...]; sets OUT and RC
  local f=$1; shift
  OUT=$(env "$@" bash "$EVAL" < "$f" 2>&1); RC=$?
}
row_status() { # key -> status column of that row
  local line
  while IFS= read -r line; do
    case "$line" in "| $1 | "*) line=${line% |}; echo "${line##* | }"; return ;; esac
  done <<< "$OUT"
}

echo "audit-eval"
run "$FX/ok.txt"
assert_eq "ok.txt exits 0" 0 "$RC"
assert_not_contains "ok.txt has no FAIL" "$OUT" "| FAIL |"
assert_contains "ok.txt ends with FAILED=0" "$(printf '%s\n' "$OUT" | tail -n1)" "FAILED=0"
assert_contains "table header" "$OUT" "| verificação | valor |"

check_bad() { # file key
  run "$FX/$1"
  assert_eq "$1 exits 1" 1 "$RC"
  assert_eq "$1 marks $2 FAIL" FAIL "$(row_status "$2")"
}
check_bad bad-ufw.txt UFW_ACTIVE
check_bad bad-imds.txt IMDS_BLOCKED
check_bad bad-sshd.txt SSHD_PASSWORDAUTHENTICATION
check_bad bad-health.txt CONTAINER_SITE_HEALTH
check_bad bad-lynis.txt LYNIS_HARDENING_INDEX
check_bad reboot-old.txt REBOOT_REQUIRED

run "$FX/truncated.txt"
assert_eq "truncated exits 1" 1 "$RC"
assert_eq "truncated: AUDIT_END FAIL" FAIL "$(row_status AUDIT_END)"

miss=$(mktemp)
grep -v '^SSHD_X11FORWARDING=' "$FX/ok.txt" > "$miss"
run "$miss"
rm -f "$miss"
assert_eq "missing key exits 1" 1 "$RC"
assert_contains "missing key row says missing" "$OUT" "| SSHD_X11FORWARDING | missing | FAIL |"

sec=$(mktemp)
sed 's/^UPDATES_SECURITY_PENDING=0/UPDATES_SECURITY_PENDING=3/' "$FX/ok.txt" > "$sec"
run "$sec"
assert_eq "security updates pending: exit 0" 0 "$RC"
assert_eq "security updates pending: WARN" WARN "$(row_status UPDATES_SECURITY_PENDING)"

sed 's/^REBOOT_REQUIRED=0/REBOOT_REQUIRED=1/; s/^REBOOT_REQUIRED_AGE_H=0/REBOOT_REQUIRED_AGE_H=5/' "$FX/ok.txt" > "$sec"
run "$sec"
assert_eq "recent reboot pending: exit 0" 0 "$RC"
assert_eq "recent reboot pending: WARN" WARN "$(row_status REBOOT_REQUIRED)"
run "$FX/reboot-old.txt" REBOOT_MAX_AGE_H=100
assert_eq "reboot limit from env" 0 "$RC"

run "$FX/noise.txt"
assert_eq "noise ignored: exit 0" 0 "$RC"
assert_not_contains "noise not echoed" "$OUT" "Welcome to Ubuntu"

sed 's/^SSHD_ALLOWUSERS=.*/SSHD_ALLOWUSERS=ubuntu,deploy,root/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "allowusers must be exact" FAIL "$(row_status SSHD_ALLOWUSERS)"
sed 's/^SSHD_MAXAUTHTRIES=.*/SSHD_MAXAUTHTRIES=6/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "maxauthtries <= 3" FAIL "$(row_status SSHD_MAXAUTHTRIES)"
sed 's/^CONTAINER_CERT_INIT_EXIT=0/CONTAINER_CERT_INIT_EXIT=1/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "cert-init exit code 0" FAIL "$(row_status CONTAINER_CERT_INIT_EXIT)"
sed 's/^DEPLOY_KEY_FORCED=1/DEPLOY_KEY_FORCED=0/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "deploy key must be forced" FAIL "$(row_status DEPLOY_KEY_FORCED)"
sed 's/^AUDIT_KEY_FORCED=1/AUDIT_KEY_FORCED=0/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "audit key must be forced to audit" FAIL "$(row_status AUDIT_KEY_FORCED)"
sed 's/^AUTHORIZED_KEYS_DEPLOY=2/AUTHORIZED_KEYS_DEPLOY=3/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "deploy holds exactly the deploy and audit keys" FAIL "$(row_status AUTHORIZED_KEYS_DEPLOY)"
sed 's/^UFW_ALLOW_IN=.*/UFW_ALLOW_IN=22\/tcp,443\/tcp,80\/tcp/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "ufw ports compared as a set (any order)" 0 "$RC"
sed 's/^UFW_ALLOW_IN=.*/UFW_ALLOW_IN=22\/tcp,80\/tcp,443\/tcp,3306\/tcp/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "ufw ports exact" FAIL "$(row_status UFW_ALLOW_IN)"
sed 's/^AUTHORIZED_KEYS_UBUNTU=1/AUTHORIZED_KEYS_UBUNTU=2/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "ubuntu keys over limit" FAIL "$(row_status AUTHORIZED_KEYS_UBUNTU)"
run "$sec" UBUNTU_KEYS_MAX=2; assert_eq "ubuntu keys limit from env" 0 "$RC"
sed 's/^DISK_ROOT_USED_PCT=41/DISK_ROOT_USED_PCT=90/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "disk over limit" FAIL "$(row_status DISK_ROOT_USED_PCT)"
sed 's/^MEM_AVAILABLE_MB=120/MEM_AVAILABLE_MB=10/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "memory under limit" FAIL "$(row_status MEM_AVAILABLE_MB)"
sed 's/^LYNIS_STATUS=ok/LYNIS_STATUS=timeout/' "$FX/ok.txt" > "$sec"
run "$sec"; assert_eq "lynis timeout" FAIL "$(row_status LYNIS_STATUS)"
rm -f "$sec"

finish
