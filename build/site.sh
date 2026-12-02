#!/bin/sh
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

tag=$(sh .release/ysh --version)
[ "$(printf 'answer: 42\n' | sh .release/ysh '.answer')" = 42 ]
if command -v sha256sum >/dev/null 2>&1; then
    (cd .release && sha256sum ysh > ysh.sha256)
else
    (cd .release && shasum -a 256 ysh > ysh.sha256)
fi
if [ -n "${YSH_RELEASE_SHA256:-}" ]; then
    case "$YSH_RELEASE_SHA256" in
    *[!0-9a-f]*)
        printf '%s\n' 'site.sh: YSH_RELEASE_SHA256 must be 64 lowercase hex characters' >&2
        exit 1
        ;;
    esac
    if [ "${#YSH_RELEASE_SHA256}" -ne 64 ]; then
        printf '%s\n' 'site.sh: YSH_RELEASE_SHA256 must be 64 lowercase hex characters' >&2
        exit 1
    fi
    sha=$YSH_RELEASE_SHA256
else
    sha=$(cut -d' ' -f1 .release/ysh.sha256)
fi
rm -rf .release/site
mkdir -p .release/site
cp -R _static/_www/. .release/site/
YSH_DOCS_OUTPUT="$ROOT/.release/site/docs" ./build/docs.sh
find .release/site -name '*.md' -delete
awk -v version="${tag#v}" -v sha256="$sha" -f build/docbuilder.awk _static/_www/install > .release/site/install
awk -v version="${tag#v}" -f build/docbuilder.awk _static/_www/index.html > .release/site/index.html
