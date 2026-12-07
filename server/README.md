# Endurecimento do servidor

Configuração do host de produção, aplicada pelo `bootstrap.sh` (idempotente; rode como root a partir de um
checkout deste repositório):

```
sudo API_TAG=<sha> SITE_TAG=<sha> server/bootstrap.sh <deploy_key.pub> [<admin_key.pub>]
```

| Arquivo | Instalado como | O que faz |
|---|---|---|
| `10-nerdifica-hardening.conf` | `/etc/ssh/sshd_config.d/` | SSH só com chave, sem root, sem encaminhamento, `AllowUsers ubuntu deploy` |
| `fail2ban-sshd.local` | `/etc/fail2ban/jail.d/nerdifica-sshd.local` | bloqueia força bruta no SSH (1 h, crescendo até 1 semana) |
| `daemon.json` | `/etc/docker/daemon.json` | live-restore, `no-new-privileges` por padrão, rotação de logs |
| `nerdifica-block-imds.service` | unidade systemd | bloqueia 169.254.169.254 a partir dos contêineres (credenciais IAM) |
| `60-nerdifica-hardening.sysctl` | `/etc/sysctl.d/` | não envia redirecionamentos ICMP, sem roteamento pela origem, ponteiros do kernel ocultos |
| `52-nerdifica-unattended` | `/etc/apt/apt.conf.d/` | reinício automático às 05:00 UTC após atualizações de kernel/libc |
| `nerdifica.audit.rules` | `/etc/audit/rules.d/` | trilha de auditoria de contas, sudoers, chaves SSH e do script de deploy |
| (pacote apt `lynis`) | instalado pelo `bootstrap.sh` | scanner de segurança executado pela `audit` semanal (pacote do Ubuntu, sem repositório extra) |
| `sudoers-nerdifica-deploy` | `/etc/sudoers.d/nerdifica-deploy` | `deploy` só pode executar `/usr/local/sbin/nerdifica-deploy` |

O script também cria o usuário `deploy` (senha bloqueada) com duas chaves no `authorized_keys`: a de deploy
(comando forçado `sudo -n /usr/local/sbin/nerdifica-deploy "$SSH_ORIGINAL_COMMAND"`) e a da auditoria semanal
(`server/audit_ed25519.pub`, comando forçado `sudo -n /usr/local/sbin/nerdifica-deploy audit`, que ignora o
que o cliente pede). Também ativa o ufw (entrada só nas portas 22,
80 e 443), deixa o `.env` da pilha legível só por root, torna os logs do nginx ilegíveis para o público e
remove o usuário `ubuntu` do grupo `lxd` (não usado e equivalente a root).

O Docker só aplica mudanças do `daemon.json` depois de reiniciar o serviço ou o servidor.

## Deploys

O CI conecta como `deploy`, com uma chave guardada só no ambiente `production` de cada repositório
(liberado apenas para `master`) e com a chave do servidor fixada (`HostKeyAlias=nerdifica-prod`, então uma
troca de IP não exige novo `known_hosts`). O comando forçado aceita exatamente `site <sha>`, `api <sha>`,
`infra` ou `audit`; veja `scripts/nerdifica-deploy`. Os deploys de site e API voltam para a tag anterior se o
contêiner não ficar saudável.

O modo da Content-Security-Policy do site vem de `NUXT_CSP_MODE` no `.env` da pilha (`report-only` quando
ausente, `enforce` ou `off`). Para trocar, edite o `.env` e rode `sudo docker compose up -d site` em
`/opt/nerdifica`, sem rebuild. Os relatórios de violação (`/_csp-report`) saem no log do contêiner `site`
(`sudo docker compose logs site | grep csp-report`, em `/opt/nerdifica`).

`audit` é somente leitura: não pega o lock de deploy (só verifica se ele está ocupado), não grava nada, lê
do `.env` apenas `API_TAG` e `SITE_TAG` e imprime linhas `CHAVE=VALOR` (ufw, fail2ban, auditd, opções do
sshd, contêineres e digests das imagens, atualizações pendentes, disco/memória, índice do Lynis), terminando
em `AUDIT_END=1`. Não aceita argumento (`audit x` é recusado).

A auditoria semanal usa a própria chave, guardada no ambiente `audit` do nerdifica-infra (liberado apenas
para `master`, segredos `AUDIT_SSH_KEY` e `AUDIT_KNOWN_HOSTS`, variável `DEPLOY_HOST`). O job não entra no
ambiente `production`, então nunca recebe a chave de deploy; e, se a chave do audit vazar, ela só consegue
gerar o relatório somente leitura. O `audit-eval` exige exatamente essas duas chaves em `deploy`
(`AUTHORIZED_KEYS_DEPLOY=2`, `DEPLOY_KEY_FORCED=1`, `AUDIT_KEY_FORCED=1`).

Para trocar a chave do audit: gere uma ed25519 nova, troque `server/audit_ed25519.pub`, troque a linha
`...nerdifica-deploy audit",restrict` em `/home/deploy/.ssh/authorized_keys` (ou rode o `bootstrap.sh` de novo)
e atualize o segredo `AUDIT_SSH_KEY` do ambiente `audit`.

Para trocar a chave de deploy: gere uma nova chave ed25519, rode o `bootstrap.sh` de novo com a chave
pública nova e atualize o segredo `DEPLOY_SSH_KEY` (e, se o servidor mudar, `DEPLOY_KNOWN_HOSTS` e a variável `DEPLOY_HOST`) do ambiente `production` em nerdifica-infra,
nerdifica-api e nerdifica-site.

## Auditoria semanal de segurança

`.github/workflows/security-audit.yml` roda às segundas, 07:00 UTC, e sob demanda. Jobs:

| Job | O que verifica |
|---|---|
| `server` | executa `audit` por SSH (chave própria, forçada a `audit`, e a mesma chave de host do deploy) e avalia com `scripts/audit-eval`; informa os digests das imagens em uso |
| `images` | Trivy exatamente nesses digests: CRITICAL/HIGH com correção disponível |
| `zap` | baseline passivo do OWASP ZAP em https://nerdifica.com/pt-br |
| `tls` | nota A ou melhor no SSL Labs (testssl.sh se a API estiver fora) e B+ com pontuação >= 80 no Mozilla Observatory (`scripts/grade-check`) |
| `report` | mantém uma issue com o rótulo `security-audit`: abre ou comenta enquanto estiver vermelho e fecha quando voltar ao verde |
| `keepalive` | só nas execuções agendadas: reativa este workflow e o `monitor.yml` para o GitHub não desativá-los após 60 dias sem atividade |

A issue e o resumo da execução são públicos: a issue lista os jobs com o resultado e um resumo curto (contagens e
notas) e aponta para a execução, e a tabela do servidor (`scripts/audit-eval --public`) mostra apenas
**OK, WARN ou FAIL** por verificação, sem valores e sem linhas informativas. O Trivy não imprime tabela de
CVEs: o resumo mostra só a contagem por severidade de cada imagem (nome curto, sem digest). Para os detalhes,
rode o Trivy localmente no digest (`docker compose images` ou as linhas `IMAGE_*` de
`sudo /usr/local/sbin/nerdifica-deploy audit`). Sem `--public`, o `audit-eval` imprime todos os valores e serve para uso
local no servidor.

Limites (variáveis de ambiente do `scripts/audit-eval`): `LYNIS_MIN=65`, `DISK_MAX_PCT=85`,
`MEM_MIN_AVAILABLE_MB=40`, `REBOOT_MAX_AGE_H=48`, `UBUNTU_KEYS_MAX=1`. Atualizações de segurança pendentes
só geram WARN; um reinício pendente há mais de 48 h gera FAIL.

Execução manual:

```
gh workflow run security-audit.yml                          # workflow inteiro
gh workflow run security-audit.yml -f simulate_failure=true # exercita o ciclo da issue
sudo /usr/local/sbin/nerdifica-deploy audit                 # no servidor
```

Como tratar um achado: leia o resumo da execução, corrija a causa e a próxima execução verde fecha a
issue. Imagem própria: deixe o Dependabot ou um commit vazio em `master` reconstruí-la; imagem de terceiros:
faça o merge do PR do Dependabot para o `docker-compose.yml`. Nunca reconstrua o mesmo sha.

Exceções exigem motivo e prazo: `.trivyignore` (`CVE-... exp:AAAA-MM-DD`) e `.zap/rules.tsv`
(`IGNORE`/`WARN`/`FAIL` por id de regra). As regras do ZAP foram revisadas depois da primeira execução.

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
`pkg:pypi/setuptools@70.3.0` e com validade 2027-03-04; esse arquivo é lido
por `scripts/scan-image` e, só para `ghcr.io/nerdifica/{nginx,certbot,openssl}`,
pelo `security-audit`; api/site continuam escaneadas com `.trivyignore`, então
não herdam a exceção. O pin `pip==26.3` é atualizado à mão: o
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
- Depois de publicar as três, o job `propose-update` troca as linhas `image:`
  de `nginx`, `certbot` e `cert-init` no `docker-compose.yml`
  (`scripts/update-compose-images`, que só aceita `ghcr.io/nerdifica/<nome>:<tag>@sha256:<digest>`
  e muda o arquivo inteiro ou nada) e abre o PR **"Adotar as imagens
  corrigidas da semana"** na branch `bot/imagens-corrigidas`. Se o PR ainda
  estiver aberto na semana seguinte, ele é atualizado (force push), não
  duplicado. Push com `GITHUB_TOKEN` não dispara `pull_request`, então o job
  dispara o `deploy.yml` por `workflow_dispatch` na branch do PR: roda só o
  `validate` (`nginx -t` com a imagem nova, digests, testes). O resultado fica
  no commit e na aba Actions (run "Deploy infra", evento `workflow_dispatch`),
  **não** na lista de checks do PR. O GitHub também cria no PR um run "Deploy
  infra" (evento `pull_request`) sem nenhum job, que fica como "aprovação
  necessária" ou falha (o PR foi aberto por bot): pode ser ignorado.
  **Produção só muda no merge desse PR**, que dispara o deploy `infra`. O
  primeiro PR automático foi o #14 (imagens `20261205-b8f6acf-47565974992-1`,
  mesclado em 05/12/2026). Requer, em Settings → Actions → General do
  repositório (e da org), "Allow GitHub Actions to create and approve pull
  requests". Na org ela está ligada; entre os repositórios, só aqui.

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
4. Depois disso o Dependabot (`docker` em `/images/*`) mantém os `FROM`, e
   cada reconstrução chega como PR do job `propose-update` (ver acima).

Por que o compose não muda neste PR: o digest só existe depois da primeira
publicação, e um placeholder quebraria o CI e a produção.

### Cuidados adicionais

- **Arquitetura.** O CI builda para a arquitetura do runner (amd64); sem
  qemu/buildx não há imagem multi-arch. O servidor é `x86_64` (conferido em
  04/12/2026). Se um dia migrar para arm64, é preciso um build multi-arch.
- **Permissões dos pacotes.** Depois do primeiro push, em cada pacote
  (Package settings, Manage Actions access) deixar acesso de escrita só para
  este repositório, sem usuários ou outros repositórios, para que apenas o job
  `publish` consiga publicar.
- **Dependabot e as tags novas.** Depois da troca do compose, a tag
  `AAAAMMDD-sha7-runid-tentativa` não é semver e o Dependabot pode não
  entendê-la, por isso quem atualiza o compose é o job `propose-update`. O
  Dependabot segue valendo para os `FROM` em `images/*`.
- **Execução manual.** `workflow_dispatch` fora do `master` só faz build e
  scan (job `scan`), em grupo de concurrency próprio por branch; nunca publica.
- **Melhoria futura (não implementada).** Attestation de proveniência
  (`actions/attest-build-provenance`) para as imagens publicadas.
