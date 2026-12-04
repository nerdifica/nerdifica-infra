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

O script também cria o usuário `deploy` (senha bloqueada, comando forçado
`sudo -n /usr/local/sbin/nerdifica-deploy "$SSH_ORIGINAL_COMMAND"`), ativa o ufw (entrada só nas portas 22,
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

Para trocar a chave de deploy: gere uma nova chave ed25519, rode o `bootstrap.sh` de novo com a chave
pública nova e atualize o segredo `DEPLOY_SSH_KEY` (e, se o servidor mudar, `DEPLOY_KNOWN_HOSTS` e a variável `DEPLOY_HOST`) do ambiente `production` em nerdifica-infra,
nerdifica-api e nerdifica-site.

## Auditoria semanal de segurança

`.github/workflows/security-audit.yml` roda às segundas, 07:00 UTC, e sob demanda. Jobs:

| Job | O que verifica |
|---|---|
| `server` | executa `audit` por SSH (mesma chave e mesma chave de host do deploy) e avalia com `scripts/audit-eval`; informa os digests das imagens em uso |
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
