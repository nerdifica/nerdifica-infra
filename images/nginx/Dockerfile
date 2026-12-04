# Upstream nginx plus the Alpine security patches (openssl, busybox, libxml2)
# that upstream has not republished yet. The base is pinned by digest and kept
# current by Dependabot; USER, ENTRYPOINT and CMD are inherited unchanged and
# no package is added, only upgraded.
FROM nginx:1.31.0-alpine@sha256:2f07d83bf561b506400dc183b1b2003803e39efbd22451f848adaba14d28c7c7
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
