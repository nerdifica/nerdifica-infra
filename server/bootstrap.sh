#!/usr/bin/env bash
# Host hardening for the nerdifica server (Ubuntu 22.04/24.04, Lightsail).
# Idempotent: safe to re-run. Run as root from a checkout of this repo:
#
#   sudo [API_TAG=<sha> SITE_TAG=<sha>] server/bootstrap.sh <deploy_pubkey_file> [<admin_pubkey_file>]
#
# - deploy_pubkey_file: public key of the CI deploy key (forced command).
# - server/audit_ed25519.pub (in the repo): key of the weekly security audit,
#                       added to deploy with a command forced to `audit`.
# - admin_pubkey_file:  optional personal key appended to ubuntu's
#                       authorized_keys (existing keys are kept; removing the
#                       old Lightsail default key is a separate, manual step).
#
# Docker daemon.json changes only take effect after a docker restart/reboot.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
INFRA_DIR=/opt/nerdifica
DEPLOY_PUB="${1:?deploy public key file}"
ADMIN_PUB="${2:-}"

step() { echo; echo "### $*"; }

step "packages (fail2ban, auditd, ufw, jq, lynis)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends fail2ban auditd ufw jq lynis > /dev/null

step "docker daemon defaults"
install -m 0644 "$HERE/daemon.json" /etc/docker/daemon.json

step "kernel network hardening (sysctl)"
install -m 0644 "$HERE/60-nerdifica-hardening.sysctl" /etc/sysctl.d/60-nerdifica-hardening.conf
sysctl -q --system

step "unattended-upgrades: automatic reboot at 05:00 UTC when needed"
install -m 0644 "$HERE/52-nerdifica-unattended" /etc/apt/apt.conf.d/52nerdifica-unattended

step "block instance metadata from containers"
install -m 0644 "$HERE/nerdifica-block-imds.service" /etc/systemd/system/nerdifica-block-imds.service
systemctl daemon-reload
systemctl enable --now nerdifica-block-imds.service
systemctl restart nerdifica-block-imds.service

step "deploy user (forced command, no shell access)"
if ! id deploy > /dev/null 2>&1; then
  useradd --create-home --shell /bin/bash deploy
fi
passwd -l deploy > /dev/null
install -d -m 0700 -o deploy -g deploy /home/deploy/.ssh
key="$(grep -E '^ssh-ed25519 ' "$DEPLOY_PUB" | head -n1)"
[ -n "$key" ] || { echo "deploy key must be ssh-ed25519"; exit 1; }
audit_key="$(grep -E '^ssh-ed25519 ' "$HERE/audit_ed25519.pub" | head -n1)"
[ -n "$audit_key" ] || { echo "server/audit_ed25519.pub must hold an ssh-ed25519 key"; exit 1; }
{
  printf 'command="sudo -n /usr/local/sbin/nerdifica-deploy \\"$SSH_ORIGINAL_COMMAND\\"",restrict %s\n' "$key"
  # The audit key ignores what the client asks for: it can only run `audit`.
  printf 'command="sudo -n /usr/local/sbin/nerdifica-deploy audit",restrict %s\n' "$audit_key"
} > /home/deploy/.ssh/authorized_keys
chown deploy:deploy /home/deploy/.ssh/authorized_keys
chmod 0600 /home/deploy/.ssh/authorized_keys
install -m 0755 -o root -g root "$REPO/scripts/nerdifica-deploy" /usr/local/sbin/nerdifica-deploy
install -m 0440 -o root -g root "$HERE/sudoers-nerdifica-deploy" /etc/sudoers.d/nerdifica-deploy
visudo -cq -f /etc/sudoers.d/nerdifica-deploy

if [ -n "$ADMIN_PUB" ]; then
  step "personal admin key for ubuntu"
  admin="$(grep -E '^ssh-ed25519 ' "$ADMIN_PUB" | head -n1)"
  [ -n "$admin" ] || { echo "admin key must be ssh-ed25519"; exit 1; }
  grep -qxF "$admin" /home/ubuntu/.ssh/authorized_keys || echo "$admin" >> /home/ubuntu/.ssh/authorized_keys
fi

step "fail2ban (sshd)"
install -m 0644 "$HERE/fail2ban-sshd.local" /etc/fail2ban/jail.d/nerdifica-sshd.local
systemctl enable fail2ban > /dev/null 2>&1
systemctl restart fail2ban

step "auditd rules"
install -m 0640 "$HERE/nerdifica.audit.rules" /etc/audit/rules.d/nerdifica.rules
systemctl enable --now auditd > /dev/null 2>&1
augenrules --load > /dev/null

step "sshd hardening"
install -m 0644 "$HERE/10-nerdifica-hardening.conf" /etc/ssh/sshd_config.d/10-nerdifica-hardening.conf
sshd -t
systemctl reload ssh

step "host firewall (ufw): only 22, 80, 443 inbound"
ufw --force default deny incoming > /dev/null
ufw --force default allow outgoing > /dev/null
ufw allow 22/tcp > /dev/null
ufw allow 80/tcp > /dev/null
ufw allow 443/tcp > /dev/null
ufw --force enable > /dev/null
ufw status verbose | head -12

step "stack files: .env (root only) and logs (not world-readable)"
cd "$INFRA_DIR"
touch .env
chown root:root .env
chmod 0600 .env
if ! grep -q '^CERTBOT_EMAIL=' .env; then
  email="$(grep -ho '"mailto:[^"]*"' certbot/conf/accounts/*/directory/*/regr.json 2>/dev/null | head -n1 | sed 's/"mailto:\(.*\)"/\1/' || true)"
  if [ -n "$email" ]; then echo "CERTBOT_EMAIL=$email" >> .env; fi
fi
# Image tags the stack runs at (the deploy script updates them afterwards).
# Pass API_TAG=<sha> SITE_TAG=<sha> in the environment on first run.
for k in API_TAG SITE_TAG; do
  v="${!k:-}"
  if ! grep -q "^$k=" .env && [ -n "$v" ]; then echo "$k=$v" >> .env; fi
done
echo ".env keys: $(sed 's/=.*//' .env | xargs)"
install -d -m 0750 -o root -g adm logs logs/nginx
find logs/nginx -type f -exec chmod 0640 {} +
rm -f "$INFRA_DIR/{{.Destination}}"

step "drop ubuntu from the unused lxd group (root-equivalent)"
gpasswd -d ubuntu lxd > /dev/null 2>&1 || true

step "done"
echo "Pending: reboot (kernel/libc + docker daemon.json)."
