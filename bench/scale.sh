#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
YSH_BINARY=${YSH_BINARY:-$PROJECT_DIR/ysh}
SCALE_NODES=${YSH_SCALE_NODES:-125000}
SCALE_DOCUMENTS=${YSH_SCALE_DOCUMENTS:-1500}
MAX_SECONDS=${YSH_SCALE_MAX_SECONDS:-20}
MAX_RSS_KB=${YSH_SCALE_MAX_RSS_KB:-229376}

INPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-input.XXXXXX")
STREAM=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-stream.XXXXXX")
OUTPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-output.XXXXXX")
ERROR=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-error.XXXXXX")
TIME_OUTPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-time.XXXXXX")
INPUT_BEFORE=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-before.XXXXXX")
DIFF_OUTPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-scale-diff.XXXXXX")
trap 'rm -f "$INPUT" "$STREAM" "$OUTPUT" "$ERROR" "$TIME_OUTPUT" "$INPUT_BEFORE" "$DIFF_OUTPUT"' 0 1 2 3 15

awk -v count="$SCALE_NODES" 'BEGIN {
    print "items:"
    for (i = 1; i <= count; i++) print "  - " i
}' > "$INPUT"

if "$YSH_BINARY" --json . "$INPUT" > "$OUTPUT" 2> "$ERROR"; then
    printf 'Default node limit accepted %s scalar payload nodes unexpectedly.\n' "$SCALE_NODES" >&2
    exit 1
fi
if ! grep -q 'node limit exceeded' "$ERROR"; then
    printf '%s\n' 'Default node limit did not report the expected diagnostic.' >&2
    exit 1
fi

start=$(date +%s)
elapsed=
rss_kb=
case "$(uname -s)" in
Darwin)
    LC_ALL=C /usr/bin/time -l "$YSH_BINARY" --max-nodes "$((SCALE_NODES * 2 + 10))" --json '.items | length' "$INPUT" > "$OUTPUT" 2> "$TIME_OUTPUT"
    elapsed=$(LC_ALL=C awk '$2 == "real" { print $1; exit }' "$TIME_OUTPUT")
    rss_bytes=$(LC_ALL=C awk '/maximum resident set size/ { print $1; exit }' "$TIME_OUTPUT")
    if [ -n "$rss_bytes" ]; then
        rss_kb=$((rss_bytes / 1024))
    fi
    ;;
*)
    LC_ALL=C /usr/bin/time -v -o "$TIME_OUTPUT" "$YSH_BINARY" --max-nodes "$((SCALE_NODES * 2 + 10))" --json '.items | length' "$INPUT" > "$OUTPUT" 2> "$ERROR"
    elapsed=$(LC_ALL=C awk -F ': *' '/Elapsed \(wall clock\) time/ {
        n = split($2, parts, ":")
        if (n == 3) printf "%.2f\n", parts[1] * 3600 + parts[2] * 60 + parts[3]
        else if (n == 2) printf "%.2f\n", parts[1] * 60 + parts[2]
        else print $2
        exit
    }' "$TIME_OUTPUT")
    rss_kb=$(LC_ALL=C awk -F ': *' '/Maximum resident set size/ { print $2; exit }' "$TIME_OUTPUT")
    ;;
esac
finish=$(date +%s)
[ -n "$elapsed" ] || elapsed=$((finish - start))

if [ "$(cat "$OUTPUT")" != "$SCALE_NODES" ]; then
    printf 'Scale query returned %s instead of %s.\n' "$(cat "$OUTPUT")" "$SCALE_NODES" >&2
    exit 1
fi
if [ "$(LC_ALL=C awk -v e="$elapsed" -v m="$MAX_SECONDS" 'BEGIN { print (e + 0 > m + 0) ? 1 : 0 }')" -eq 1 ]; then
    printf 'Scale query took %ss; contract is at most %ss.\n' "$elapsed" "$MAX_SECONDS" >&2
    exit 1
fi
if [ -n "$rss_kb" ] && [ "$rss_kb" -gt "$MAX_RSS_KB" ]; then
    printf 'Scale query used %s KiB RSS; contract is at most %s KiB.\n' "$rss_kb" "$MAX_RSS_KB" >&2
    exit 1
fi

cp "$INPUT" "$INPUT_BEFORE"
if "$YSH_BINARY" --max-nodes "$((SCALE_NODES * 2 + 10))" --preserve-only --diff \
    ".items[$((SCALE_NODES - 1))] = 0" "$INPUT" > "$DIFF_OUTPUT" 2> "$ERROR"; then
    diff_status=0
else
    diff_status=$?
fi
if [ "$diff_status" -ne 1 ] || ! cmp -s "$INPUT" "$INPUT_BEFORE" ||
    ! grep -Fq -- "-  - $SCALE_NODES" "$DIFF_OUTPUT" ||
    ! grep -Fq -- '+  - 0' "$DIFF_OUTPUT"; then
    printf '%s\n' 'Scale edit did not produce an exact, non-writing strict diff.' >&2
    exit 1
fi
diff_lines=$(wc -l < "$DIFF_OUTPUT" | tr -d ' ')
if [ "$diff_lines" -gt 10 ]; then
    printf 'One-line scale edit produced a %s-line diff.\n' "$diff_lines" >&2
    exit 1
fi

awk -v count="$SCALE_DOCUMENTS" 'BEGIN {
    for (i = 0; i < count; i++) {
        print "---"
        print "index: " i
        print "value: document-" i
    }
}' > "$STREAM"
if [ "$("$YSH_BINARY" --max-nodes "$((SCALE_DOCUMENTS * 10 + 10))" --document "$((SCALE_DOCUMENTS - 1))" '.index' "$STREAM")" != "$((SCALE_DOCUMENTS - 1))" ]; then
    printf 'Could not select the final document in a %s-document stream.\n' "$SCALE_DOCUMENTS" >&2
    exit 1
fi

bytes=$(wc -c < "$INPUT" | tr -d ' ')
printf 'Scale contract: %s payload nodes, %s bytes, %ss, %s KiB RSS; strict diff and %s documents pass\n' "$SCALE_NODES" "$bytes" "$elapsed" "${rss_kb:-0}" "$SCALE_DOCUMENTS"
