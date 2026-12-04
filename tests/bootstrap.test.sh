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
finish
