#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
YSH_BINARY=${YSH_BINARY:-$PROJECT_DIR/ysh}
is_positive_int() {
    case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *[1-9]*) return 0 ;;
    *) return 1 ;;
    esac
}

BENCH_REPEATS=${YSH_BENCH_REPEATS:-20}
if ! is_positive_int "$BENCH_REPEATS"; then
    printf '%s\n' 'YSH_BENCH_REPEATS must be a positive integer.' >&2
    exit 2
fi
# Ceilings are ~3x the release-machine measurements so only a real
# regression trips them; YSH_BENCHMARK_SCALE loosens them on slow hosts.
BENCH_SCALE=${YSH_BENCHMARK_SCALE:-1}
if ! is_positive_int "$BENCH_SCALE"; then
    printf '%s\n' 'YSH_BENCHMARK_SCALE must be a positive integer.' >&2
    exit 2
fi
budget_for() {
    case "$1" in
    plain:100) printf '%s' $((3 * BENCH_SCALE)) ;;
    plain:1000) printf '%s' $((10 * BENCH_SCALE)) ;;
    config:1000) printf '%s' $((10 * BENCH_SCALE)) ;;
    plain:5000) printf '%s' $((45 * BENCH_SCALE)) ;;
    esac
}
BENCH_STATUS=0

INPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-benchmark.XXXXXX")
TIME_OUTPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-benchmark-time.XXXXXX")
trap 'rm -f "$INPUT" "$TIME_OUTPUT"' 0 1 2 3 15

# The config shape carries what hand-written files do: comments, quotes, URLs,
# image tags, slashed keys, expressions, and flow lists.
printf 'shape,items,bytes,repeats,seconds\n'
for bench_case in plain:100 plain:1000 plain:5000 config:1000; do
    shape=${bench_case%%:*}
    item_count=${bench_case#*:}
    awk -v count="$item_count" -v shape="$shape" 'BEGIN {
        print "items:"
        for (i = 1; i <= count; i++) {
            print "  - name: service-" i
            print "    port: " (2000 + i)
            print "    enabled: " (i % 2 ? "true" : "false")
            if (shape != "config") continue
            print "    # Routed through the edge."
            print "    image: registry.example.com/app/service:v1." i "  # pinned"
            print "    url: https://service-" i ".example.com:8443/health"
            printf "    app.kubernetes.io/name: %cservice-%d%c\n", 39, i, 39
            print "    token: ${{ secrets.TOKEN }}"
            print "    needs: [build, test]"
        }
    }' > "$INPUT"
    byte_count=$(wc -c < "$INPUT" | tr -d ' ')
    LC_ALL=C \
    YSH_BENCH_BINARY=$YSH_BINARY \
    YSH_BENCH_INPUT=$INPUT \
    YSH_BENCH_REPEATS=$BENCH_REPEATS \
        /usr/bin/time -p sh -c '
            iteration=0
            while [ "$iteration" -lt "$YSH_BENCH_REPEATS" ]; do
                "$YSH_BENCH_BINARY" --json ".items | map(select(.enabled) | .port) | length" "$YSH_BENCH_INPUT" >/dev/null
                iteration=$((iteration + 1))
            done
        ' 2> "$TIME_OUTPUT"
    seconds=$(LC_ALL=C awk '/^real / { print $2; exit }' "$TIME_OUTPUT")
    printf '%s,%s,%s,%s,%s\n' "$shape" "$item_count" "$byte_count" "$BENCH_REPEATS" "$seconds"
    budget=$(budget_for "$bench_case")
    if [ "$(LC_ALL=C awk -v s="$seconds" -v b="$budget" 'BEGIN { print (s + 0 > b + 0) ? 1 : 0 }')" -eq 1 ]; then
        printf 'Benchmark budget exceeded: %s took %ss (budget %ss)\n' "$bench_case" "$seconds" "$budget" >&2
        BENCH_STATUS=1
    fi
done

exit "$BENCH_STATUS"
