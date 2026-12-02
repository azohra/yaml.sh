#!/bin/sh

set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE=$ROOT/_static/_www/docs
GENERATED=$ROOT/.release/site
PUBLISHED=$GENERATED/docs
STORY=$GENERATED/story
LINKS=$(mktemp "${TMPDIR:-/tmp}/ysh-links.XXXXXX")
trap 'rm -f "$LINKS"' 0 1 2 3 15

make -C "$ROOT" build >/dev/null
PAGES=
for page_source in "$SOURCE"/*.md; do
    page=$(basename "$page_source" .md)
    if [ "$page" != README ]; then
        PAGES="$PAGES $page"
        [ -s "$PUBLISHED/$page/index.html" ] || { printf 'Missing generated page: %s\n' "$page" >&2; exit 1; }
    fi
done

node -e '
const fs = require("fs");
const path = require("path");
const index = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const publishedDir = process.argv[2];
if (!Array.isArray(index) || index.length < 14) {
  throw new Error("search-index.json must contain page and section entries");
}
let hasCurl = false;
let hasAnchor = false;
let hasRootDot = false;
for (const entry of index) {
  if (
    typeof entry.title !== "string" ||
    typeof entry.section !== "string" ||
    typeof entry.url !== "string" ||
    typeof entry.text !== "string"
  ) {
    throw new Error("search-index.json entry missing required string fields");
  }
  if (entry.text.includes("--- ---") || /\|[-: ]+\|/.test(entry.text)) {
    throw new Error(`table divider leaked into search index: ${entry.url}`);
  }
  if (entry.text.includes("curl")) hasCurl = true;
  if (entry.text.includes(". selects the document root.")) hasRootDot = true;
  if (entry.url.includes("#")) {
    hasAnchor = true;
    const [pagePath, anchor] = entry.url.split("#");
    const rel = pagePath.replace(/^\/docs\//, "");
    const htmlFile = path.join(publishedDir, rel, "index.html");
    const html = fs.readFileSync(htmlFile, "utf8");
    if (!html.includes(`id="${anchor}"`)) {
      throw new Error(`search-index.json anchor not found in HTML: ${entry.url}`);
    }
  }
}
if (!hasCurl) throw new Error("search-index.json did not index code blocks (missing curl)");
if (!hasAnchor) throw new Error("search-index.json has no section anchors");
if (!hasRootDot) throw new Error("search-index.json stripped leading dot from prose");
' "$PUBLISHED/search-index.json" "$PUBLISHED"

if ! awk -v version=9.9.9 -f "$ROOT/build/docbuilder.awk" "$ROOT/_static/_www/index.html" | grep -Fq 'data-ysh-version>v9.9.9'; then
    printf '%s\n' 'Homepage release text is not generated from the published version.' >&2
    exit 1
fi
if ! awk -v version=9.9.9 -v sha256=abc123 -f "$ROOT/build/docbuilder.awk" "$ROOT/_static/_www/install" | grep -Fq 'expected_sha256=abc123'; then
    printf '%s\n' 'Installer checksum is not generated from the release artifact.' >&2
    exit 1
fi
expected_sha256=$(sed -n 's/^expected_sha256=//p' "$ROOT/_static/_www/install")
if ! awk -v version=9.9.9 -f "$ROOT/build/docbuilder.awk" "$ROOT/_static/_www/install" | grep -Fq "expected_sha256=$expected_sha256"; then
    printf '%s\n' 'Ordinary documentation builds rewrite the pinned release checksum.' >&2
    exit 1
fi
release_url=$(sed -n 's/^release_url=//p' "$ROOT/_static/_www/install")
if ! awk -f "$ROOT/build/docbuilder.awk" "$ROOT/_static/_www/install" | grep -Fxq "release_url=$release_url"; then
    printf '%s\n' 'Ordinary documentation builds rewrite the pinned release URL.' >&2
    exit 1
fi
if ! awk -v version=9.9.9 -v sha256=abc123 -f "$ROOT/build/docbuilder.awk" "$ROOT/_static/_www/install" | grep -Fq 'releases/download/v9.9.9/ysh'; then
    printf '%s\n' 'Installer download URL is not generated from the release version.' >&2
    exit 1
fi

OVERRIDE_SHA256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
if ! YSH_RELEASE_SHA256="$OVERRIDE_SHA256" "$ROOT/build/site.sh" >/dev/null ||
    ! grep -Fxq "expected_sha256=$OVERRIDE_SHA256" "$GENERATED/install"; then
    printf '%s\n' 'build/site.sh did not stamp YSH_RELEASE_SHA256 into .release/site/install.' >&2
    exit 1
fi
for bad_sha in abc123 0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdeg; do
    if YSH_RELEASE_SHA256="$bad_sha" "$ROOT/build/site.sh" >/dev/null 2>&1; then
        printf 'build/site.sh accepted invalid YSH_RELEASE_SHA256: %s\n' "$bad_sha" >&2
        exit 1
    fi
done
# Restore the normal site build with the artifact's own SHA-256.
"$ROOT/build/site.sh" >/dev/null

CACHE_KEY=$(awk 'match($0, /\/css\/base\.css\?v=[0-9.]+/) { s = substr($0, RSTART, RLENGTH); sub(/^.*\?/, "", s); print s; exit }' "$ROOT/_static/_www/index.html")
if [ -z "$CACHE_KEY" ]; then
    printf '%s\n' 'Homepage no longer carries a base stylesheet cache key (/css/base.css?v=...).' >&2
    exit 1
fi
for checked_page in "$STORY/index.html" "$GENERATED/404.html" "$PUBLISHED"/*.html "$PUBLISHED"/*/index.html; do
    if ! grep -Fq "/css/base.css?$CACHE_KEY" "$checked_page"; then
        printf 'Stylesheet cache key in %s does not match the homepage key %s.\n' "$checked_page" "$CACHE_KEY" >&2
        exit 1
    fi
done

if grep -En 'docsify|cdn\.jsdelivr|href="#/|theme\.css' "$PUBLISHED"/*.html "$PUBLISHED"/*/index.html >/dev/null; then
    printf '%s\n' 'Generated documentation still references the retired runtime renderer.' >&2
    exit 1
fi

if grep -En 'href="[[:alnum:]_-]+\.md([#"]|$)' "$PUBLISHED"/*.html "$PUBLISHED"/*/index.html >/dev/null; then
    printf '%s\n' 'Generated documentation contains a source Markdown link.' >&2
    exit 1
fi

# Content tripwires (moved from test/test.sh): retired copy, layouts, and
# release-specific artifacts must not return, and required copy must stay.
if ! grep -Fq 'One POSIX shell file' "$STORY/index.html"; then
    printf '%s\n' 'Story page lost its "One POSIX shell file" framing.' >&2
    exit 1
fi
if grep -Fq 'story-timeline' "$STORY/index.html"; then
    printf '%s\n' 'Story page reintroduced the retired story-timeline layout.' >&2
    exit 1
fi
if grep -Fq 'releases/tag/' "$STORY/index.html"; then
    printf '%s\n' 'Story page links to a release tag again.' >&2
    exit 1
fi
if grep -Fq 'YAML.sh v1.17' "$STORY/index.html"; then
    printf '%s\n' 'Story page hardcodes a release version.' >&2
    exit 1
fi
if grep -Fq 'class="cursor"' "$ROOT/_static/_www/index.html"; then
    printf '%s\n' 'Homepage reintroduced the retired cursor animation.' >&2
    exit 1
fi
if grep -Fq 'A real parser this time' "$ROOT/_static/_www/index.html"; then
    printf '%s\n' 'Homepage reintroduced retired tagline copy.' >&2
    exit 1
fi
if grep -Fq 'transform: rotate(1.25deg)' "$ROOT/_static/_www/css"/*.css; then
    printf '%s\n' 'Stylesheet reintroduced the retired rotated-card transform.' >&2
    exit 1
fi
if ! grep -Fq '/docs/docs.css' "$PUBLISHED/index.html" ||
    ! grep -Fq '/docs/docs.js' "$PUBLISHED/index.html"; then
    printf '%s\n' 'Documentation index lost its generated docs.css or docs.js link.' >&2
    exit 1
fi
if ! grep -Fq 'brand/hero.svg' "$ROOT/README.md"; then
    printf '%s\n' 'README no longer shows the evergreen hero image.' >&2
    exit 1
fi
if ! grep -Fq 'og.png' "$ROOT/_static/_www/index.html"; then
    printf '%s\n' 'Homepage no longer references the social preview image.' >&2
    exit 1
fi
if ! grep -Fq '# Operator reference' "$SOURCE/operators.md" ||
    ! grep -Fq 'array_to_map' "$SOURCE/operators.md" ||
    ! grep -Fq 'split_doc' "$SOURCE/operators.md"; then
    printf '%s\n' 'Operator reference lost its heading or a portable operator entry.' >&2
    exit 1
fi
if grep -Fq 'testExpression' "$SOURCE/operators.md"; then
    printf '%s\n' 'Operator reference leaks internal test function names.' >&2
    exit 1
fi
if ! grep -Fq '# Validate, patch & convert' "$SOURCE/contracts.md"; then
    printf '%s\n' 'Contracts page lost its heading.' >&2
    exit 1
fi
if ! grep -Fq '# YAML support' "$SOURCE/yaml-support.md"; then
    printf '%s\n' 'YAML support page lost its heading.' >&2
    exit 1
fi
if grep -Fq 'Date/time, XML' "$SOURCE/yaml-support.md"; then
    printf '%s\n' 'YAML support page reintroduced retired capability copy.' >&2
    exit 1
fi
OPERATOR_TAB=$(printf '\t')
if ! grep -Fq "operator${OPERATOR_TAB}Array to map${OPERATOR_TAB}supported" "$ROOT/test/operator-manifest.tsv" ||
    ! grep -Fq "operator${OPERATOR_TAB}Split into documents${OPERATOR_TAB}focused" "$ROOT/test/operator-manifest.tsv"; then
    printf '%s\n' 'Operator manifest lost its portable operator rows.' >&2
    exit 1
fi
if grep -Fq '35/35' "$ROOT/_static/_www/index.html" || grep -Fq '35/35' "$ROOT/README.md"; then
    printf '%s\n' 'A retired 35/35 conformance badge returned.' >&2
    exit 1
fi

if ! grep -Fq '<code>|=</code>' "$PUBLISHED/operators/index.html" ||
    grep -Fq '<td>=<code>' "$PUBLISHED/operators/index.html"; then
    printf '%s\n' 'A pipe inside inline code broke a generated documentation table.' >&2
    exit 1
fi

if ! grep -Eq 'scroll-margin-top: calc\(var\(--header\) \+ 28px\)' "$PUBLISHED/docs.css"; then
    printf '%s\n' 'Documentation headings have lost their sticky-header offset.' >&2
    exit 1
fi

if grep -En 'scroll-behavior:[[:space:]]*smooth' "$PUBLISHED/docs.css" >/dev/null; then
    printf '%s\n' 'Smooth scrolling reintroduced anchor movement.' >&2
    exit 1
fi

for asset in \
    "$ROOT/_static/_www/brand/hero.svg" \
    "$ROOT/_static/_www/brand/og.svg" \
    "$ROOT/_static/_www/og.png" \
    "$STORY/story.css" \
    "$PUBLISHED/docs.css" \
    "$PUBLISHED/docs.js" \
    "$GENERATED/404.html" \
    "$GENERATED/favicon.svg" \
    "$GENERATED/js/site.js" \
    "$GENERATED/sitemap.xml" \
    "$GENERATED/robots.txt"; do
    if [ ! -s "$asset" ]; then
        printf 'Missing documentation asset: %s\n' "$asset" >&2
        exit 1
    fi
done

if ! grep -Fq 'https://yaml.azohra.com/' "$GENERATED/sitemap.xml" ||
    ! grep -Fq 'https://yaml.azohra.com/docs/getting-started/' "$GENERATED/sitemap.xml"; then
    printf '%s\n' 'Generated sitemap.xml is missing expected site URLs.' >&2
    exit 1
fi
if ! grep -Fq 'Sitemap: https://yaml.azohra.com/sitemap.xml' "$GENERATED/robots.txt"; then
    printf '%s\n' 'Generated robots.txt is missing its Sitemap directive.' >&2
    exit 1
fi

for brand_source in "$ROOT/_static/_www/brand/hero.svg" "$ROOT/_static/_www/brand/og.svg"; do
    if ! grep -Fq 'YAML in shell' "$brand_source" || grep -Eqi 'yq energy|v[0-9]+\.[0-9]+' "$brand_source"; then
        printf 'Brand source is stale or release-specific: %s\n' "$brand_source" >&2
        exit 1
    fi
done

for source in "$GENERATED/index.html" "$GENERATED/404.html" "$STORY/index.html" "$PUBLISHED"/*.html "$PUBLISHED"/*/index.html; do
    awk -v source="$source" '
    {
        line = $0
        while (match(line, /(href|src)="[^"]+"/)) {
            link = substr(line, RSTART, RLENGTH)
            sub(/^[^=]+="/, "", link)
            sub(/"$/, "", link)
            print source "\t" link
            line = substr(line, RSTART + RLENGTH)
        }
    }
    ' "$source" >> "$LINKS"
done

while IFS="	" read -r source link; do
    case "$link" in
    http://*|https://*|mailto:*|data:*) continue ;;
    esac
    anchor=""
    case "$link" in
    *#*) anchor=${link#*#}; link=${link%%#*} ;;
    esac
    link=${link%%\?*}
    if [ -z "$link" ]; then
        target=$source
    else
        case "$link" in
        /) target=$GENERATED/index.html ;;
        /*/) target=$GENERATED${link}index.html ;;
        /*) target=$GENERATED$link ;;
        *) target=$(dirname "$source")/$link ;;
        esac
    fi
    if [ ! -f "$target" ]; then
        printf 'Broken local link: %s -> %s\n' "$source" "$link" >&2
        exit 1
    fi
    if [ -n "$anchor" ] && ! grep -Fq "id=\"$anchor\"" "$target"; then
        printf 'Broken local anchor: %s -> #%s\n' "$source" "$anchor" >&2
        exit 1
    fi
done < "$LINKS"

if grep -En 'og-v[0-9]|v[0-9]+\.[0-9]+.*(\.png|\.svg)' "$ROOT/README.md" "$ROOT/_static/_www/index.html" "$STORY/index.html" "$PUBLISHED"/*.html "$PUBLISHED"/*/index.html >/dev/null; then
    printf '%s\n' 'A release-specific image reference returned.' >&2
    exit 1
fi

page_count=$(printf '%s\n' "$PAGES" | wc -w | tr -d ' ')
# The +1 counts the generated landing index page, which is not in $PAGES.
printf 'Static documentation: %s generated pages, local links, stable anchors, evergreen identity.\n' "$((page_count + 1))"
