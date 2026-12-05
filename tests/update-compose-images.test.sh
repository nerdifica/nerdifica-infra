#!/usr/bin/env bash
# scripts/update-compose-images: swaps only the corrected-image lines.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
. "$ROOT/tests/lib.sh"
S="$ROOT/scripts/update-compose-images"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "update-compose-images"
d1=$(printf 'a%.0s' {1..64})
d2=$(printf 'b%.0s' {1..64})
d3=$(printf 'c%.0s' {1..64})
cat > "$tmp/compose.yml" << EOF
services:
  site:
    image: ghcr.io/nerdifica/nerdifica-site:\${SITE_TAG:?x}
  cert-init:
    image: ghcr.io/nerdifica/openssl:20261204-b05a1c2-1-1@sha256:$d1
  nginx:
    image: ghcr.io/nerdifica/nginx:20261204-b05a1c2-1-1@sha256:$d1
  certbot:
    image: ghcr.io/nerdifica/certbot:20261204-b05a1c2-1-1@sha256:$d1
EOF
cp "$tmp/compose.yml" "$tmp/orig.yml"

new_nginx="ghcr.io/nerdifica/nginx:20261205-a1b5201-99-2@sha256:$d2"
new_certbot="ghcr.io/nerdifica/certbot:20261205-a1b5201-99-2@sha256:$d3"
new_openssl="ghcr.io/nerdifica/openssl:20261205-a1b5201-99-2@sha256:$d2"
"$S" "$tmp/compose.yml" "nginx=$new_nginx" "certbot=$new_certbot" "openssl=$new_openssl"
assert_eq "exit 0 on valid input" "0" "$?"
c=$(<"$tmp/compose.yml")
assert_contains "nginx updated" "$c" "    image: $new_nginx"
assert_contains "certbot updated" "$c" "    image: $new_certbot"
assert_contains "openssl (cert-init) updated" "$c" "    image: $new_openssl"
assert_contains "site line untouched" "$c" 'image: ghcr.io/nerdifica/nerdifica-site:${SITE_TAG:?x}'
assert_eq "only the 3 image lines changed" "6" "$(diff "$tmp/orig.yml" "$tmp/compose.yml" | grep -c '^[<>]')"

# idempotent: same input, same file
cp "$tmp/compose.yml" "$tmp/once.yml"
"$S" "$tmp/compose.yml" "nginx=$new_nginx" "certbot=$new_certbot" "openssl=$new_openssl"
assert_eq "second run changes nothing" "" "$(diff "$tmp/once.yml" "$tmp/compose.yml")"

# rejected input never touches the file
cp "$tmp/orig.yml" "$tmp/compose.yml"
"$S" "$tmp/compose.yml" "redis=ghcr.io/nerdifica/redis:20261205-a1b5201-99-2@sha256:$d2" 2> /dev/null
assert_eq "unknown name -> exit 2" "2" "$?"
"$S" "$tmp/compose.yml" "nginx=ghcr.io/nerdifica/nginx:latest" 2> /dev/null
assert_eq "reference without digest -> exit 2" "2" "$?"
"$S" "$tmp/compose.yml" "nginx=ghcr.io/nerdifica/certbot:20261205-a1b5201-99-2@sha256:$d2" 2> /dev/null
assert_eq "reference of another image -> exit 2" "2" "$?"
"$S" "$tmp/compose.yml" "nginx=ghcr.io/nerdifica/nginx:20261205-a1b5201-99-2@sha256:$d2;rm" 2> /dev/null
assert_eq "trailing junk -> exit 2" "2" "$?"
"$S" "$tmp/compose.yml" "nginx=$new_nginx" "certbot=ghcr.io/nerdifica/certbot:latest" 2> /dev/null
assert_eq "one bad argument among good ones -> exit 2" "2" "$?"
assert_eq "file unchanged after rejections" "" "$(diff "$tmp/orig.yml" "$tmp/compose.yml")"

# compose that does not match expectations
grep -v 'nerdifica/nginx:' "$tmp/orig.yml" > "$tmp/nonginx.yml"
"$S" "$tmp/nonginx.yml" "nginx=$new_nginx" 2> /dev/null
assert_eq "missing image line -> exit 1" "1" "$?"
{ cat "$tmp/orig.yml"; echo "  extra:"; echo "    image: ghcr.io/nerdifica/nginx:x@sha256:$d1"; } > "$tmp/dup.yml"
"$S" "$tmp/dup.yml" "nginx=$new_nginx" 2> /dev/null
assert_eq "duplicate image line -> exit 1" "1" "$?"

# the real compose has exactly one line per corrected image
for name in nginx certbot openssl; do
  assert_eq "docker-compose.yml: one $name line" "1" "$(grep -cE "^ +image: ghcr\.io/nerdifica/$name:" "$ROOT/docker-compose.yml")"
done
finish
