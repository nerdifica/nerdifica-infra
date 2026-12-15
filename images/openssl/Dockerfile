# Upstream alpine/openssl plus the Alpine security patches (openssl, busybox)
# that upstream has not republished yet. Base pinned by digest (Dependabot);
# USER, ENTRYPOINT and CMD are inherited unchanged and no package is added.
FROM alpine/openssl:3.5.10@sha256:397a274428e17bcddd5c4b3a9d8d7ae8c37fe478ccba90456c4e2354153f86b0
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
