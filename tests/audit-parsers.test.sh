#!/usr/bin/env bash
# Parsers used by the `audit` collectors, fed with real command output and
# with fake binaries on PATH. The audit block of scripts/nerdifica-deploy is
# sourced (only function definitions live there).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
# shellcheck disable=SC1090
source <(sed -n '/^# --- audit begin/,/^# --- audit end/p' "$ROOT/scripts/nerdifica-deploy")

echo "audit parsers"

# ufw status (non-verbose and verbose formats, IPv4 and IPv6 rules)
UFW_PLAIN='Status: active

To                         Action      From
--                         ------      ----
22/tcp                     ALLOW       Anywhere
443/tcp                    ALLOW       Anywhere
80/tcp                     ALLOW       Anywhere
22/tcp (v6)                ALLOW       Anywhere (v6)
443/tcp (v6)               ALLOW       Anywhere (v6)
80/tcp (v6)                ALLOW       Anywhere (v6)
'
UFW_VERBOSE='Status: active
Logging: on (low)
Default: deny (incoming), allow (outgoing), disabled (routed)
New profiles: skip

To                         Action      From
--                         ------      ----
22/tcp                     ALLOW IN    Anywhere
80/tcp                     ALLOW IN    Anywhere
443/tcp                    ALLOW IN    Anywhere
22/tcp (v6)                ALLOW IN    Anywhere (v6)
'
assert_eq "ufw plain: numeric order, v6 dropped" "22/tcp,80/tcp,443/tcp" "$(parse_ufw_allow_in <<< "$UFW_PLAIN")"
assert_eq "ufw verbose (ALLOW IN)" "22/tcp,80/tcp,443/tcp" "$(parse_ufw_allow_in <<< "$UFW_VERBOSE")"
assert_eq "ufw inactive: nothing" "" "$(parse_ufw_allow_in <<< "Status: inactive")"
assert_eq "ufw deny rules ignored" "22/tcp" "$(parse_ufw_allow_in <<< $'22/tcp ALLOW Anywhere\n3306/tcp DENY Anywhere')"

# sshd -T: list options come one value per line
SSHD='port 22
permitrootlogin no
passwordauthentication no
allowusers ubuntu
allowusers deploy
maxauthtries 3
x11forwarding no
'
assert_eq "sshd multi-line allowusers" "ubuntu,deploy" "$(parse_sshd_value allowusers <<< "$SSHD")"
assert_eq "sshd single value" "3" "$(parse_sshd_value maxauthtries <<< "$SSHD")"
assert_eq "sshd one-line allowusers" "ubuntu,deploy" "$(parse_sshd_value allowusers <<< 'allowusers ubuntu deploy')"
assert_eq "sshd absent key" "" "$(parse_sshd_value kbdinteractiveauthentication <<< "$SSHD")"

# apt-check writes "<updates>;<security>" on stderr
assert_eq "apt-check" "7 2" "$(parse_apt_check <<< '7;2')"
assert_eq "apt-check zero" "0 0" "$(parse_apt_check <<< '0;0')"
assert_eq "apt-check noise" "unknown unknown" "$(parse_apt_check <<< 'E: could not open lock')"
assert_eq "apt-check empty" "unknown unknown" "$(parse_apt_check < /dev/null)"

# auditctl -l
assert_eq "auditctl no rules" "0" "$(count_audit_rules <<< 'No rules')"
assert_eq "auditctl empty" "0" "$(count_audit_rules < /dev/null)"
assert_eq "auditctl rules" "2" "$(count_audit_rules <<< $'-w /etc/passwd -p wa -k identity\n-w /etc/sudoers -p wa -k sudoers')"

# docker inspect / RepoDigests with a fake docker
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/bin/docker" <<'FAKE'
#!/usr/bin/env bash
case "$1 $2" in
  "inspect -f")
    [ "$4" = gone ] && exit 1
    echo "sha256:img-of-$4" ;;
  "image inspect")
    case "$5" in
      sha256:img-of-built) exit 1 ;;   # no RepoDigests: the index fails
      sha256:img-of-pulled) echo "ghcr.io/nerdifica/nerdifica-site@sha256:aaaa" ;;
    esac ;;
esac
FAKE
chmod +x "$tmp/bin/docker"
export PATH="$tmp/bin:$PATH"
assert_eq "image digest of a pulled image" "ghcr.io/nerdifica/nerdifica-site@sha256:aaaa" "$(container_image_digest pulled)"
assert_eq "image without RepoDigests" "unknown" "$(container_image_digest built)"
assert_eq "missing container" "unknown" "$(container_image_digest gone)"

finish
