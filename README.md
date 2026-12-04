# nerdifica-infra

Infraestrutura do [nerdifica.com](https://nerdifica.com): `docker compose`, nginx, certbot, scripts de deploy,
endurecimento do servidor e as rotinas de monitoramento e de auditoria de segurança.

Este repositório é público. Por isso ele **não contém** segredos, chaves, o conteúdo do `.env` do servidor,
o endereço do servidor nem detalhes internos do host. Esses dados ficam nos segredos do GitHub e na
documentação privada do projeto.

Repositórios relacionados:

| Repositório | O que contém |
|---|---|
| [nerdifica-site](https://github.com/nerdifica/nerdifica-site) | Site (Nuxt 4, SSR). Imagem `ghcr.io/nerdifica/nerdifica-site` |
| [nerdifica-api](https://github.com/nerdifica/nerdifica-api) | API (FastAPI). Imagem `ghcr.io/nerdifica/nerdifica-api` |
| nerdifica-docs (privado) | Arquitetura, operação e roadmap |

## Visão geral

Um único servidor (AWS Lightsail, Ubuntu, 512 MB de RAM mais swap) roda tudo com `docker compose` em
`/opt/nerdifica`, que é um clone deste repositório (branch `master`).

```mermaid
flowchart LR
    V[Visitante] -->|"80 / 443"| N[nginx]
    N -->|"/"| S[site :3000<br/>Nuxt SSR]
    N -->|"/api/"| A[api :8000<br/>FastAPI]
    CB[certbot<br/>renovação a cada 12 h] --> N
    CI[cert-init<br/>certificado temporário] -.-> N
```

| Serviço | Imagem | Fixada por |
|---|---|---|
| `api` | `ghcr.io/nerdifica/nerdifica-api` | SHA do commit (`API_TAG`) |
| `site` | `ghcr.io/nerdifica/nerdifica-site` | SHA do commit (`SITE_TAG`) |
| `nginx` | `nginx:1.30.8-alpine` | versão + digest |
| `certbot` | `certbot/certbot:v5.10.0` | versão + digest |
| `cert-init` | `alpine/openssl:3.5.9` | versão + digest |

As imagens de terceiros são atualizadas pelo Dependabot (PRs no `docker-compose.yml`). As imagens
próprias são privadas no GHCR.

Os contêineres usam endurecimento padrão (ver `docker-compose.yml`): `no-new-privileges`, todas as
capabilities removidas (o nginx e o certbot recuperam só as necessárias), limite de processos, limite de
memória por serviço, sistema de arquivos somente leitura (`read_only` com `tmpfs` onde precisa escrever) e
rotação dos logs do Docker (3 arquivos de 10 MB).

## Estrutura do repositório

| Caminho | Para que serve |
|---|---|
| `docker-compose.yml` | Serviços, limites e endurecimento dos contêineres |
| `nginx/` | `00-http.conf` (TLS, limites, rate limit), `nginx.conf` (servidores e rotas), `security-headers.inc`, `proxy-headers.inc` |
| `ensure-cert.sh` | Emite o certificado real da Let's Encrypt se ainda não existir (idempotente) |
| `logrotate/nerdifica-nginx` | Modelo da rotação dos logs do nginx (180 dias) |
| `scripts/nerdifica-deploy` | Único comando que a chave de deploy pode executar no servidor |
| `scripts/audit-eval`, `grade-check`, `worst-grade`, `zap-rc`, `security-issue` | Auxiliares da auditoria semanal |
| `scripts/check-nginx.sh` | Confere redirecionamentos, ACME e gzip contra um host no ar |
| `server/` | Configuração do host e `bootstrap.sh` (ver [`server/README.md`](server/README.md)) |
| `tests/` | Testes dos scripts e dos workflows (`bash tests/run.sh`) |
| `.zap/rules.tsv`, `.trivyignore` | Exceções da auditoria (sempre com motivo e prazo) |
| `.github/workflows/` | `deploy.yml`, `monitor.yml`, `security-audit.yml` |
| `.github/dependabot.yml` | Atualizações semanais: GitHub Actions e imagens do compose |

## nginx e TLS

- TLS 1.2 e 1.3 no perfil "intermediate" da Mozilla (só cifras AEAD), sem tíquetes de sessão e sem versão do
  nginx nos cabeçalhos. Nota atual no SSL Labs: A+.
- Cabeçalhos de segurança em `nginx/security-headers.inc`: HSTS (um ano, `includeSubDomains`), CSP com o que
  não afeta anúncios (`frame-ancestors`, `base-uri`, `object-src`, `form-action`), `X-Frame-Options`,
  `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, COOP e `X-Permitted-Cross-Domain-Policies`.
  A CSP de scripts (com nonce) é enviada pelo próprio site; os navegadores aplicam as duas ao mesmo tempo.
- Limite de requisições por IP (`site` 20 req/s, `heavy` 5 req/s), no máximo 40 conexões simultâneas por IP,
  tempos curtos contra clientes lentos e corpo de requisição limitado.
- Qualquer `Host` ou SNI que não seja `nerdifica.com` ou `www.nerdifica.com` recebe `444` (HTTP) ou é
  recusado no handshake (HTTPS). `www` redireciona (301) para o domínio sem `www`.
- Arquivos que começam com ponto (exceto `.well-known`) respondem 404.
- Logs de acesso e de erro ficam no host (`logs/nginx`), com rotação diária e retenção de 180 dias, como
  promete a política de privacidade.

## Deploy

```mermaid
flowchart LR
    PR[Pull request] --> V[validate:<br/>shellcheck, testes,<br/>actionlint, compose,<br/>nginx -t]
    V --> M[merge em master]
    M --> D[job deploy<br/>environment production]
    D -->|"SSH, usuário deploy<br/>comando forçado: infra"| S[nerdifica-deploy infra]
    S --> G[git pull, nginx -t,<br/>compose pull + up,<br/>ensure-cert.sh]
```

O `deploy.yml` roda em todo pull request (só o job `validate`, sem publicar nada) e em todo push em `master`
(`validate` e depois `deploy`).

- `validate`: `bash -n` e `shellcheck` nos scripts, `bash tests/run.sh`, `actionlint`, `docker compose config`
  e `nginx -t` com certificado descartável e upstreams de mentira.
- `deploy`: roda no ambiente `production` do GitHub (liberado só para `master`) e conecta por SSH com o
  usuário `deploy`. A chave de deploy só consegue executar `nerdifica-deploy` (comando forçado no servidor),
  que aceita exatamente `site <sha>`, `api <sha>`, `infra` ou `audit`. A chave do servidor é conferida por
  `HostKeyAlias=nerdifica-prod`, com `StrictHostKeyChecking=yes`.
- `infra`: faz `git pull --ff-only`, valida o nginx (`nginx -t` num contêiner descartável) **antes** de
  mexer na pilha, aplica `docker compose pull` e `up -d`, falha se algum serviço ficar reiniciando, roda
  `ensure-cert.sh` e atualiza a cópia do próprio script de deploy.
- `site <sha>` e `api <sha>` (chamados pelos workflows dos outros repositórios): gravam o novo SHA no `.env`
  do servidor, puxam a imagem e sobem só aquele serviço. Se ele não ficar saudável em até 120 s, o script
  volta sozinho para o SHA anterior.
- Um `flock` garante um deploy por vez.
- Todas as GitHub Actions estão fixadas por SHA de commit (um teste confere) e o Dependabot as atualiza.

### Rollback

- Pelo Git: `git revert` do commit problemático em `master`, via PR. O pipeline publica de novo.
- Site ou API: o servidor já volta sozinho se o novo contêiner não ficar saudável. Para voltar manualmente a
  uma versão anterior, execute no servidor `nerdifica-deploy site <sha>` (ou `api <sha>`) com o SHA bom;
  as imagens por SHA continuam no GHCR.
- Infra: `git revert` em `master`. O deploy seguinte reaplica a configuração.

### Modo da CSP de scripts do site

A variável `NUXT_CSP_MODE` é lida do `.env` do servidor pelo `docker-compose.yml` e repassada ao contêiner
`site`: `report-only` (padrão quando ausente), `enforce` ou `off`. Não precisa de rebuild. Para trocar,
altere o valor no `.env` e rode `docker compose up -d site` no diretório da pilha. Os relatórios de
violação chegam em `/_csp-report` e saem no log do contêiner `site`. Os critérios para passar para `enforce`
estão no README do `nerdifica-site`.

## Monitoramento e auditoria de segurança

| Workflow | Quando | O que faz |
|---|---|---|
| `monitor.yml` | a cada 30 minutos | Confere se `/pt-br` responde 200, se o certificado tem pelo menos 21 dias de validade e se os cabeçalhos de segurança estão presentes (e a versão do nginx oculta). Falhas notificam os administradores do repositório |
| `security-audit.yml` | segunda-feira, 07:00 UTC, e manual | Auditoria semanal: servidor (via SSH, só leitura), imagens em uso (Trivy), ZAP passivo, SSL Labs e Mozilla Observatory |

O resumo público da auditoria mostra apenas **OK, WARN ou FAIL** por verificação, sem valores. Uma única
issue com o rótulo `security-audit` é aberta (ou comentada) enquanto algo falha e fechada quando a
auditoria volta ao verde. Os detalhes, as faixas de aceitação e como tratar um achado estão em
[`server/README.md`](server/README.md#auditoria-semanal-de-segurança).

Também estão ativos neste repositório: secret scanning com push protection, Dependabot (atualizações de
segurança e semanais) e um ruleset em `master` que impede apagar a branch e fazer force push.

## Imagens de terceiros corrigidas

Existe um trabalho em andamento (PR separado) com imagens corrigidas de nginx, certbot e openssl, para
tratar CVEs de gravidade alta apontadas pela auditoria. Quando for integrado, o `docker-compose.yml`
passará a usar essas imagens e esta seção será atualizada.

## Testes

```bash
bash tests/run.sh      # roda todos os tests/*.test.sh, sem dependências
```

Cobrem o contrato entre `nerdifica-deploy audit` e `audit-eval`, os analisadores de saída, o resumo
público, as notas de TLS, a lógica da issue de segurança, o `bootstrap.sh` e regras estáticas dos
workflows (ações fixadas por SHA, permissões mínimas, imagens por digest).
