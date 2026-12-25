# Upstream certbot plus the Alpine security patches (openssl, busybox) and a
# newer pip. The Python findings (msgpack, urllib3, setuptools) are the
# copies vendored inside pip (pip/_vendor), not separate packages: upgrading
# pip is what replaces them. The pin must be bumped by hand when a newer pip
# vendors fixes (manual: Dependabot does not see pip inside a RUN) (the scan in .github/workflows/images.yml fails until then).
# USER, ENTRYPOINT and CMD are inherited unchanged and no package is added.
FROM certbot/certbot:v5.12.1@sha256:413b8d8eecba42541b89c2e0fa9bcc858ac110447371a7f4fd79b789283344dc
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache \
 && python -m pip install --no-cache-dir --root-user-action=ignore pip==26.3
