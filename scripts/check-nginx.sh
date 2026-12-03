#!/usr/bin/env bash
# Verifies F0.13 (www -> apex 301, ACME webroot intact, gzip) against a live host.
# Usage: scripts/check-nginx.sh [apex_host]   (default: nerdifica.com)
set -u
APEX="${1:-nerdifica.com}"
WWW="www.${APEX}"
fail=0

ok()   { echo "PASS: $1"; }
bad()  { echo "FAIL: $1"; fail=1; }

# header <url> [curl args...] -> prints status code and Location
probe() { curl -s -o /dev/null -D - --max-time 15 "$@" | tr -d '\r'; }
status_of()   { head -n1 | awk '{print $2}'; }
location_of() { awk 'tolower($1)=="location:"{print $2}'; }

check_redirect() { # desc url expected_location
  local h; h="$(probe "$2")"
  local s l; s="$(echo "$h" | status_of)"; l="$(echo "$h" | location_of)"
  if [ "$s" = "301" ] && [ "$l" = "$3" ]; then ok "$1 -> 301 $l"
  else bad "$1: got status=$s location=$l (expected 301 $3)"; fi
}

check_redirect "https://$WWW/x" "https://$WWW/x" "https://$APEX/x"
check_redirect "http://$WWW/x" "http://$WWW/x" "https://$APEX/x"
check_redirect "http://$APEX/x" "http://$APEX/x" "https://$APEX/x"

# ACME challenge must not redirect to https (404 from webroot is fine)
for host in "$APEX" "$WWW"; do
  h="$(probe "http://$host/.well-known/acme-challenge/teste")"
  s="$(echo "$h" | status_of)"; l="$(echo "$h" | location_of)"
  case "$l" in
    https://*) bad "http://$host acme-challenge redirects to $l (status $s)";;
    *) ok "http://$host acme-challenge not redirected (status $s)";;
  esac
done

# gzip on the home page
h="$(probe -H 'Accept-Encoding: gzip' "https://$APEX/pt-br")"
if echo "$h" | grep -qi '^content-encoding: *gzip'; then ok "https://$APEX/pt-br served with Content-Encoding: gzip"
else bad "https://$APEX/pt-br without Content-Encoding: gzip"; fi
size="$(curl -s --compressed --max-time 15 -o /dev/null -w '%{size_download}' "https://$APEX/pt-br")"
if [ "${size:-0}" -gt 0 ] && [ "$size" -lt 10240 ]; then ok "/pt-br compressed download = ${size} bytes (< 10 KB)"
else bad "/pt-br compressed download = ${size} bytes (expected < 10240)"; fi

# gzip on the largest asset: the Nuxt JS bundles (served as text/javascript)
js_path="$(curl -s --max-time 15 -H 'Accept-Encoding: identity' "https://$APEX/pt-br" \
  | grep -oE '/_nuxt/[^"'"'"' <>]+\.js' | head -n1)"
if [ -z "$js_path" ]; then bad "no /_nuxt/*.js found in https://$APEX/pt-br HTML"
else
  h="$(probe -H 'Accept-Encoding: gzip' "https://$APEX$js_path")"
  if echo "$h" | grep -qi '^content-encoding: *gzip'; then ok "https://$APEX$js_path served with Content-Encoding: gzip"
  else bad "https://$APEX$js_path without Content-Encoding: gzip (content-type: $(echo "$h" | awk -F': *' 'tolower($1)=="content-type"{print $2}'))"; fi
fi

# 301 from www must preserve the query string
check_redirect "https://$WWW/x?a=1 (query preserved)" "https://$WWW/x?a=1" "https://$APEX/x?a=1"

[ "$fail" -eq 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit "$fail"
