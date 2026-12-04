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

## Imagens corrigidas de terceiros

`nginx`, `certbot` e `alpine/openssl` (usada pelo `cert-init`) tinham CVEs
HIGH com correção já disponível no Alpine (openssl/libssl3/libcrypto3 3.5.10,
busybox 1.37.0-r32, libxml2 no nginx) sem build novo do upstream. Os
Dockerfiles em `images/<nome>/` partem da imagem upstream **fixada por digest**
e rodam `apk upgrade --no-cache`; USER, entrypoint e CMD ficam os do upstream e
nenhum pacote é adicionado. No certbot, os achados Python (msgpack, urllib3,
setuptools) são cópias embutidas no pip (`pip/_vendor`); atualizar o pip para a
versão fixada no Dockerfile as substitui. O que o pip ainda embute de
vulnerável (setuptools 70.3.0, CVE-2025-47273, só em `pkg_resources`, nunca
chamado) está em `.trivyignore-images.yaml`, restrito por purl a
`pkg:pypi/setuptools@70.3.0` e com validade 2027-03-04; esse arquivo só é lido
por `scripts/scan-image`, então o `security-audit` (que lê `.trivyignore`) não
herda a exceção para api/site. O pin `pip==26.3` é atualizado à mão: o
Dependabot não enxerga pacotes pip dentro de um `RUN`. O scan falha quando um
achado novo aparecer, e é o sinal para subir o pin e rever a exceção.

Workflow `.github/workflows/images.yml`:

- Pull request: builda e roda Trivy (CRITICAL/HIGH com correção falha; exceções em
  `.trivyignore-images.yaml`) e confere a versão (`scripts/check-image`: nginx
  1.30.x, certbot 5.10.x, OpenSSL 3.5.x). Não publica.
- Push no `master` (paths `images/**`, `.trivyignore-images.yaml`, `scripts/scan-image`, `scripts/check-image` e o
  próprio workflow) e reconstrução semanal (segunda, 05:00 UTC, antes da
  auditoria das 07:00): builda, escaneia a imagem exata e publica em
  `ghcr.io/nerdifica/<nome>`. Só o job `publish` tem `packages: write`.
- Tag = `AAAAMMDD-<sha7>-<run id>-<tentativa>`: única por execução, então uma
  tag nunca é sobrescrita (regra "nunca refazer o build do mesmo sha"); a
  reconstrução semanal gera tag e digest novos. O digest publicado aparece no
  summary do run, no formato pronto para o compose.

### Visibilidade: pacotes públicos

O servidor não faz `docker login` (nem `scripts/nerdifica-deploy` nem
`server/bootstrap.sh`; só o CI loga no GHCR), então `docker compose pull` do
deploy `infra` só funciona sem credenciais se os pacotes forem públicos. As
três imagens contêm apenas upstream mais patches, nada próprio, e o Trivy do
`security-audit` também as puxa sem credenciais. Decisão: tornar os três
pacotes públicos. (`nerdifica-api` e `nerdifica-site` seguem privados, com
leitura concedida ao repositório.)

### Passos manuais do dono (nesta ordem)

1. Mesclar o PR; o push no `master` publica as três imagens. Abrir o run de
   "Corrected images" e copiar de cada summary a linha `image: ...@sha256:...`.
2. Em github.com/orgs/nerdifica/packages, para `nginx`, `certbot` e `openssl`:
   Package settings, Change visibility, Public (o rótulo
   `org.opencontainers.image.source` já liga o pacote ao repositório).
3. Em PR seguinte, trocar no `docker-compose.yml` as imagens de `nginx`,
   `certbot` e `cert-init` pelas linhas copiadas
   (`ghcr.io/nerdifica/nginx:<tag>@sha256:<digest>` etc.), sem mexer em
   `read_only`, caps, tmpfs, healthchecks nem user. Para conferir um digest:
   `docker buildx imagetools inspect ghcr.io/nerdifica/nginx:<tag>`
   (ou `gh api /orgs/nerdifica/packages/container/nginx/versions`).
   O job `validate` do deploy roda `nginx -t` com a imagem do compose e exige
   digest em tudo que não é api/site, então o PR só fica verde se a imagem
   puxar sem login.
4. Depois disso o Dependabot (`docker` em `/images/*`) mantém os `FROM`; o
   digest do compose é atualizado à mão a cada reconstrução que se queira
   adotar.

Por que o compose não muda neste PR: o digest só existe depois da primeira
publicação, e um placeholder quebraria o CI e a produção.

### Cuidados adicionais

- **Arquitetura.** O CI builda para a arquitetura do runner (amd64); sem
  qemu/buildx não há imagem multi-arch. Nada no repositório declara a
  arquitetura do servidor. Pendência explícita: confirmar que o servidor é
  amd64 (`uname -m` deve responder `x86_64`) antes de trocar o compose; se for
  arm64, a imagem não roda lá e é preciso um build multi-arch.
- **Permissões dos pacotes.** Depois do primeiro push, em cada pacote
  (Package settings, Manage Actions access) deixar acesso de escrita só para
  este repositório, sem usuários ou outros repositórios, para que apenas o job
  `publish` consiga publicar.
- **Dependabot e as tags novas.** Depois da troca do compose, a tag
  `AAAAMMDD-sha7-runid-tentativa` não é semver e o Dependabot pode não
  entendê-la; o digest do compose é atualizado à mão a partir do summary do
  run. O Dependabot segue valendo para os `FROM` em `images/*`.
- **Execução manual.** `workflow_dispatch` fora do `master` só faz build e
  scan (job `scan`), em grupo de concurrency próprio por branch; nunca publica.
- **Melhoria futura (não implementada).** Attestation de proveniência
  (`actions/attest-build-provenance`) para as imagens publicadas.
