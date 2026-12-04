# Upstream alpine/openssl plus the Alpine security patches (openssl, busybox)
# that upstream has not republished yet. Base pinned by digest (Dependabot);
# USER, ENTRYPOINT and CMD are inherited unchanged and no package is added.
FROM alpine/openssl:3.5.9@sha256:b5d60ce9b9a318fa4efda9b0cd2111fa1e536342072885e8e2ce37c40f653ed9
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
