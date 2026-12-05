#!/usr/bin/env bash
# Static checks on the corrected third-party images and their workflow.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
WF="$ROOT/.github/workflows/images.yml"

echo "images"
for name in nginx certbot openssl; do
  df="$ROOT/images/$name/Dockerfile"
  if [ ! -f "$df" ]; then fail "images/$name/Dockerfile exists"; continue; fi
  d=$(<"$df")
  froms=$(grep -c '^FROM ' "$df" || true)
  assert_eq "$name: single FROM" "1" "$froms"
  assert_eq "$name: base pinned by digest" "" "$(grep '^FROM ' "$df" | grep -Ev '^FROM [a-z0-9./_-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$' || true)"
  assert_contains "$name: upgrades Alpine packages" "$d" "apk upgrade --no-cache"
  assert_not_contains "$name: adds no package" "$d" "apk add"
  assert_eq "$name: keeps the base USER, ENTRYPOINT and CMD" "" "$(grep -E '^(USER|ENTRYPOINT|CMD) ' "$df" || true)"
  assert_contains "$name: linked to the repository" "$d" "org.opencontainers.image.source=\"https://github.com/nerdifica/nerdifica-infra\""
  assert_contains "dependabot tracks $name" "$(<"$ROOT/.github/dependabot.yml")" "directory: \"/images/$name\""
done
assert_contains "certbot pins pip" "$(<"$ROOT/images/certbot/Dockerfile")" "pip==26."

[ -f "$WF" ] || { fail "images.yml exists"; finish; }
yml=$(<"$WF")
assert_contains "top-level permissions are empty" "$yml" $'\npermissions: {}\n'
assert_contains "weekly rebuild" "$yml" 'cron: "0 5 * * 1"'
assert_contains "trivy gate script" "$yml" 'scripts/scan-image'
assert_eq "packages: write only once (publish job)" "1" "$(grep -c 'packages: write' "$WF")"
publish_perm=$(awk '/^  publish:/{p=1} p&&/packages: write/{print "yes"; exit}' "$WF")
assert_eq "packages: write belongs to the publish job" "yes" "$publish_perm"
assert_contains "publish runs from master only" "$yml" "github.ref == 'refs/heads/master'"
assert_contains "tag is unique per run" "$yml" '${SHA::7}-${RUN_ID}-${ATTEMPT}'
assert_contains "pushed digest reaches the summary" "$yml" '$GITHUB_STEP_SUMMARY'
assert_not_contains "no mutable latest tag" "$yml" ":latest"
# propose-update: a PR moves the compose to the new images, never a direct push
assert_eq "contents: write only once (propose-update job)" "1" "$(grep -c 'contents: write' "$WF")"
propose_perm=$(awk '/^  propose-update:/{p=1} p&&/contents: write/{print "yes"; exit}' "$WF")
assert_eq "contents: write belongs to propose-update" "yes" "$propose_perm"
assert_contains "propose-update waits for every publish leg" "$yml" "needs: publish"
assert_contains "compose edited by the tested script" "$yml" 'scripts/update-compose-images docker-compose.yml'
assert_contains "pushes only the bot branch" "$yml" 'git push --force origin "$BRANCH"'
assert_contains "bot branch name" "$yml" "BRANCH: bot/imagens-corrigidas"
assert_not_contains "never pushes master" "$yml" "push origin master"
assert_contains "validation dispatched on the PR branch" "$yml" 'gh workflow run deploy.yml --ref "$BRANCH"'
assert_contains "deploy.yml accepts the dispatch" "$(<"$ROOT/.github/workflows/deploy.yml")" "workflow_dispatch:"
assert_contains "deploy job still needs a push" "$(<"$ROOT/.github/workflows/deploy.yml")" "if: github.event_name == 'push'"
assert_contains "scan gate: critical/high with fix" "$(<"$ROOT/scripts/scan-image")" "--severity CRITICAL,HIGH --ignore-unfixed --ignorefile .trivyignore-images.yaml"
assert_contains "keepalive re-enables images.yml" "$(<"$ROOT/.github/workflows/security-audit.yml")" "images.yml"
# secrets/external data never interpolated into run: blocks
bad=$(awk '
  { match($0, /^ */); ind = RLENGTH }
  inrun && $0 !~ /^ *$/ && ind <= runind { inrun = 0 }
  /^ *(- )?run:/ { if ($0 ~ /\$\{\{/) print; inrun = 1; runind = ind; next }
  inrun && /\$\{\{/ { print }
' "$WF")
assert_eq "no \${{ }} inside run blocks" "" "$bad"

# compose: every image except our own api/site must carry a digest
if ! command -v docker > /dev/null || ! command -v jq > /dev/null; then
  fail "docker and jq are required for the compose digest check"
else
  images=$(cd "$ROOT" && API_TAG=0 SITE_TAG=0 docker compose config --format json 2> /dev/null | jq -r '.services[].image // empty')
  assert_eq "compose lists the images (nginx, certbot, cert-init, api, site)" "5" "$(grep -c . <<< "$images")"
  unpinned=$(grep -Ev '^ghcr\.io/nerdifica/nerdifica-(api|site):[0-9a-f]+$' <<< "$images" | grep -Ev '@sha256:[0-9a-f]{64}$' || true)
  assert_eq "compose images pinned by digest" "" "$unpinned"
fi
assert_contains "ignore file is scoped to the rebuilt images" "$(<"$ROOT/scripts/scan-image")" "--ignorefile .trivyignore-images.yaml"
audit_yml="$(<"$ROOT/.github/workflows/security-audit.yml")"
assert_contains "audit uses the image exceptions only for the rebuilt images" "$audit_yml" "ghcr.io/nerdifica/nginx|ghcr.io/nerdifica/certbot|ghcr.io/nerdifica/openssl) ignorefile=.trivyignore-images.yaml ;;"
assert_contains "audit keeps .trivyignore for everything else" "$audit_yml" "*) ignorefile=.trivyignore ;;"
assert_not_contains "audit ignore file has no pip exception" "$(<"$ROOT/.trivyignore")" "CVE-2025-47273"
assert_contains "repository guard" "$yml" "github.repository == 'nerdifica/nerdifica-infra'"
assert_contains "version check before push" "$yml" 'scripts/check-image "$NAME" "$ref"'
finish
