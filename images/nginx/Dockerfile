# Upstream nginx plus the Alpine security patches (openssl, busybox, libxml2)
# that upstream has not republished yet. The base is pinned by digest and kept
# current by Dependabot; USER, ENTRYPOINT and CMD are inherited unchanged and
# no package is added, only upgraded.
FROM nginx:1.30.9-alpine@sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache
