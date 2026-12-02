#!/bin/sh

set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE=$ROOT/_static/_www/docs
DOCS=${YSH_DOCS_OUTPUT:-$ROOT/.release/site/docs}
RENDERER=$ROOT/build/docs-page.awk

# Single canonical ordered manifest: group|page|nav label.
MANIFEST=$(
    printf '%s;' \
        'Start|README|Overview' \
        'Start|getting-started|Install & quick start' \
        'Start|recipes|Recipes' \
        'Use|queries|Query language' \
        'Use|operators|Operator reference' \
        'Use|documents|Editing files' \
        'Use|output|Output formats' \
        'Reference|contracts|Validate, patch & convert' \
        'Reference|yaml-support|YAML support' \
        'Reference|yq-compatibility|yq compatibility' \
        'Reference|security|Security & limits' \
        'Build|internals|How it works' \
        'Build|development|Development' \
        'Build|migration|Migration'
)
MANIFEST=${MANIFEST%;}
PAGES=$(printf '%s\n' "$MANIFEST" | tr ';' '\n' | awk -F'|' '{ print $2 }')

mkdir -p "$DOCS"

description_for() {
    case "$1" in
    README) printf '%s\n' 'Install, query, transform, and understand YAML.sh.' ;;
    getting-started) printf '%s\n' 'Install one file and solve the first YAML task.' ;;
    recipes) printf '%s\n' 'Copyable solutions for configuration work.' ;;
    queries) printf '%s\n' 'Paths, filters, construction, updates, and context.' ;;
    contracts) printf '%s\n' 'Validate schemas, apply standard patches, and convert configuration formats.' ;;
    operators) printf '%s\n' 'Operators, supported forms, and practical boundaries.' ;;
    documents) printf '%s\n' 'Edit one file or many: preview first, write safely.' ;;
    output) printf '%s\n' 'Choose the output format and inspect how YAML was read.' ;;
    yq-compatibility) printf '%s\n' 'What carries over from yq, what differs, and when to use each tool.' ;;
    yaml-support) printf '%s\n' 'Supported YAML syntax, resolution, and parser boundaries.' ;;
    security) printf '%s\n' 'Bound hostile input and understand the security model.' ;;
    migration) printf '%s\n' 'Move scripts from the pre-v1 interface.' ;;
    internals) printf '%s\n' 'Follow YAML from source text into the node graph.' ;;
    development) printf '%s\n' 'Build, test, and extend the portable implementation.' ;;
    *)
        printf 'docs.sh: missing description for page: %s\n' "$1" >&2
        return 1
        ;;
    esac
}

for page in $PAGES; do
    source_file=$SOURCE/$page.md
    if [ "$page" = README ]; then
        slug=index
        output_file=$DOCS/index.html
    else
        slug=$page
        mkdir -p "$DOCS/$slug"
        output_file=$DOCS/$slug/index.html
    fi
    title=$(awk '/^# / { print substr($0, 3); exit }' "$source_file")
    if [ -z "$title" ]; then
        printf 'docs.sh: missing top-level heading in %s\n' "$source_file" >&2
        exit 1
    fi
    description=$(description_for "$page")
    awk \
        -v page_slug="$slug" \
        -v page_title="$title" \
        -v page_description="$description" \
        -v page_manifest="$MANIFEST" \
        -f "$RENDERER" "$source_file" > "$output_file"
done

set --
for page in $PAGES; do
    set -- "$@" "$SOURCE/$page.md"
done
awk -f "$ROOT/build/docs-search.awk" "$@" > "$DOCS/search-index.json"

printf 'Generated %s static documentation pages.\n' "$(printf '%s\n' "$PAGES" | wc -w | tr -d ' ')"
