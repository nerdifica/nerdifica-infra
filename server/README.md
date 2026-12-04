# Server hardening

Host configuration for the production server, applied by `bootstrap.sh`
(idempotent; run as root from a checkout of this repo):

```
sudo API_TAG=<sha> SITE_TAG=<sha> server/bootstrap.sh <deploy_key.pub> [<admin_key.pub>]
```

| File | Installed as | What it does |
|---|---|---|
| `10-nerdifica-hardening.conf` | `/etc/ssh/sshd_config.d/` | key-only SSH, no root, no forwarding, `AllowUsers ubuntu deploy` |
| `fail2ban-sshd.local` | `/etc/fail2ban/jail.d/nerdifica-sshd.local` | bans brute force on SSH (1h, growing up to 1 week) |
| `daemon.json` | `/etc/docker/daemon.json` | live-restore, no-new-privileges by default, log rotation |
| `nerdifica-block-imds.service` | systemd unit | blocks 169.254.169.254 from containers (IAM credentials) |
| `60-nerdifica-hardening.sysctl` | `/etc/sysctl.d/` | no ICMP redirects/source routing, hidden kernel pointers |
| `52-nerdifica-unattended` | `/etc/apt/apt.conf.d/` | automatic reboot at 05:00 UTC after kernel/libc updates |
| `nerdifica.audit.rules` | `/etc/audit/rules.d/` | audit trail for accounts, sudoers, SSH keys, deploy script |
| `sudoers-nerdifica-deploy` | `/etc/sudoers.d/nerdifica-deploy` | `deploy` may only run `/usr/local/sbin/nerdifica-deploy` |

It also creates the `deploy` user (locked password, forced command
`sudo -n /usr/local/sbin/nerdifica-deploy "$SSH_ORIGINAL_COMMAND"`), enables
ufw (22, 80, 443 in), makes `/opt/nerdifica/.env` root-only and the nginx logs
not world-readable.

## Deploys

CI connects as `deploy` with a key kept only in each repo's `production`
environment (deployable from `master` only) and a pinned host key
(`HostKeyAlias=nerdifica-prod`, so an IP change needs no new known_hosts).
The forced command accepts exactly `site <sha>`, `api <sha>` or `infra`; see
`scripts/nerdifica-deploy`. Site/api deploys roll back to the previous tag if
the container does not come up healthy.

The site's Content-Security-Policy mode comes from `NUXT_CSP_MODE` in
`/opt/nerdifica/.env` (`report-only` when unset, or `enforce`).

To rotate the deploy key: generate a new ed25519 key, re-run `bootstrap.sh`
with the new public key, and update the `DEPLOY_SSH_KEY` secret of the
`production` environment in nerdifica-infra, nerdifica-api and nerdifica-site.
