# Upstream certbot plus the Alpine security patches (openssl, busybox) and a
# newer pip. The Python findings (msgpack, urllib3, setuptools) are the
# copies vendored inside pip (pip/_vendor), not separate packages: upgrading
# pip is what replaces them. The pin must be bumped by hand when a newer pip
# vendors fixes (manual: Dependabot does not see pip inside a RUN) (the scan in .github/workflows/images.yml fails until then).
# USER, ENTRYPOINT and CMD are inherited unchanged and no package is added.
FROM certbot/certbot:v5.10.0@sha256:c5698da859429ccee0fcc299a8000368198222d1f9e789ab6e388b491e8ce06d
LABEL org.opencontainers.image.source="https://github.com/nerdifica/nerdifica-infra"
RUN apk upgrade --no-cache \
 && python -m pip install --no-cache-dir --root-user-action=ignore pip==26.3
