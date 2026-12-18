# Upstream alpine/openssl plus the Alpine security patches (openssl, busybox)
# that upstream has not republished yet. Base pinned by digest (Dependabot);
# USER, ENTRYPOINT and CMD are inherited unchanged and no package is added.
FROM alpine/openssl:3.5.10@sha256:5a8034c63380257ea9aa9b7e3f34a0c3a454103cadc1ac5f401a11ead041736c
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
