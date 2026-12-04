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
| (apt package `lynis`) | installed by `bootstrap.sh` | security scanner run by the weekly `audit` (Ubuntu package, no extra apt source) |
| `sudoers-nerdifica-deploy` | `/etc/sudoers.d/nerdifica-deploy` | `deploy` may only run `/usr/local/sbin/nerdifica-deploy` |

It also creates the `deploy` user (locked password, forced command
`sudo -n /usr/local/sbin/nerdifica-deploy "$SSH_ORIGINAL_COMMAND"`), enables
ufw (22, 80, 443 in), makes `/opt/nerdifica/.env` root-only and the nginx logs
not world-readable.

## Deploys

CI connects as `deploy` with a key kept only in each repo's `production`
environment (deployable from `master` only) and a pinned host key
(`HostKeyAlias=nerdifica-prod`, so an IP change needs no new known_hosts).
The forced command accepts exactly `site <sha>`, `api <sha>`, `infra` or `audit`; see
`scripts/nerdifica-deploy`. Site/api deploys roll back to the previous tag if
the container does not come up healthy.

The site's Content-Security-Policy mode comes from `NUXT_CSP_MODE` in
`/opt/nerdifica/.env` (`report-only` when unset, or `enforce`).

`audit` is read-only: it takes no deploy lock (it only probes it), writes
nothing, reads only `API_TAG` and `SITE_TAG` from `.env`, and prints
`KEY=VALUE` lines (ufw, fail2ban, auditd, sshd settings, containers and image
digests, pending updates, disk/memory, Lynis index) ending with `AUDIT_END=1`.
It accepts no argument (`audit x` is refused).

To rotate the deploy key: generate a new ed25519 key, re-run `bootstrap.sh`
with the new public key, and update the `DEPLOY_SSH_KEY` secret of the
`production` environment in nerdifica-infra, nerdifica-api and nerdifica-site.

## Weekly security audit

`.github/workflows/security-audit.yml` runs on Mondays at 07:00 UTC and on
demand. Jobs:

| Job | What it checks |
|---|---|
| `server` | runs `audit` over SSH (same key and pinned host key as the deploy) and evaluates it with `scripts/audit-eval`; reports the image digests in use |
| `images` | Trivy on exactly those digests: CRITICAL/HIGH with a fix available |
| `zap` | passive OWASP ZAP baseline on https://nerdifica.com/pt-br |
| `tls` | SSL Labs grade A or better (testssl.sh if the API is down) and Mozilla Observatory B+ with score >= 80 (`scripts/grade-check`) |
| `report` | keeps one issue labelled `security-audit`: opens or comments while red, closes when green again |
| `keepalive` | scheduled runs only: re-enables this workflow and `monitor.yml` so GitHub does not disable them after 60 days of inactivity |

The issue and the run summary are public: the issue only says which jobs
failed (with a count for the server) and links the run, and the server table
(`scripts/audit-eval --public`) has no values and no informational rows. Trivy
prints no CVE table: the summary shows only counts per severity for each image
(short name, no digest). For details, run Trivy locally on the digest
(`docker compose images` / the `IMAGE_*` lines of `sudo nerdifica-deploy audit`).
Without `--public`, `audit-eval` prints every value and is meant for local use
on the server.

Thresholds (environment of `scripts/audit-eval`): `LYNIS_MIN=65`,
`DISK_MAX_PCT=85`, `MEM_MIN_AVAILABLE_MB=40`, `REBOOT_MAX_AGE_H=48`,
`UBUNTU_KEYS_MAX=1`. Pending security updates only warn; a pending reboot
older than 48 h fails.

Running by hand:

```
gh workflow run security-audit.yml                          # whole workflow
gh workflow run security-audit.yml -f simulate_failure=true # exercises the issue cycle
sudo /usr/local/sbin/nerdifica-deploy audit                 # on the server
```

Handling a finding: read the run summary, fix the cause, and the next green
run closes the issue. Own images: let Dependabot or an empty commit on
master rebuild them; third-party images: merge the Dependabot PR for
`docker-compose.yml`. Never rebuild the same sha.

Exceptions need a reason and an expiry: `.trivyignore` (`CVE-... exp:YYYY-MM-DD`)
and `.zap/rules.tsv` (`IGNORE`/`WARN`/`FAIL` per rule id). Review
`.zap/rules.tsv` after the first run.

The private GHCR packages (`nerdifica-site`, `nerdifica-api`) must grant Read
to this repository (package settings, Manage Actions access), otherwise
`images` fails with a pull error. Quarterly, update by hand the pinned digests
of ZAP, testssl.sh and actionlint (and the action SHAs, via Dependabot).
