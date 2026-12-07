#!/usr/bin/env bash
# Static checks on server/bootstrap.sh.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
boot=$(<"$ROOT/server/bootstrap.sh")
echo "bootstrap"
install_line=$(grep -F 'apt-get install' <<< "$boot")
step_line=$(grep -F 'step "packages' <<< "$boot")
assert_contains "apt-get installs lynis" "$install_line" " lynis"
assert_contains "step text mentions lynis" "$step_line" "lynis"
# deploy's authorized_keys: the deploy key (any verb) and the audit key (audit only)
assert_contains "audit key forced to audit" "$boot" 'command="sudo -n /usr/local/sbin/nerdifica-deploy audit",restrict %s'
assert_contains "audit key read from the repo" "$boot" '"$HERE/audit_ed25519.pub"'
assert_eq "audit public key is one ssh-ed25519 line" "1" "$(grep -cE '^ssh-ed25519 [A-Za-z0-9+/=]+ nerdifica-audit-ci$' "$ROOT/server/audit_ed25519.pub")"
assert_eq "no private key in server/" "" "$(grep -rl 'PRIVATE KEY' "$ROOT/server" || true)"
finish
