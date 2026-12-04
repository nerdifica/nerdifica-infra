# Upstream nginx plus the Alpine security patches (openssl, busybox, libxml2)
# that upstream has not republished yet. The base is pinned by digest and kept
# current by Dependabot; USER, ENTRYPOINT and CMD are inherited unchanged and
# no package is added, only upgraded.
FROM nginx:1.30.8-alpine@sha256:8eb04fe3b385090e9aa02961f77398ad09b6bf33ab07f6669a5bb7acce22c0d3
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
