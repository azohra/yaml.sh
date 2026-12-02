#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
CONTRACT=${YSH_PUBLIC_CONTRACT:-$SCRIPT_DIR/public-contract.tsv}
TESTS=$SCRIPT_DIR/test.sh

YSH_PROJECT_DIR=$PROJECT_DIR LC_ALL=C awk -F '\t' '
function file_nonempty(path,    line, rc) {
    rc = (getline line < path)
    if (rc >= 0) close(path)
    return rc > 0
}
BEGIN {
    project_dir = ENVIRON["YSH_PROJECT_DIR"]
    rows = 0
    failed = 0
}
NR == FNR {
    line = $0
    while (match(line, /[A-Za-z_][A-Za-z0-9_]*\(\)/)) {
        known_tests[substr(line, RSTART, RLENGTH - 2)] = 1
        line = substr(line, RSTART + RLENGTH)
    }
    next
}
$1 == "" || substr($1, 1, 1) == "#" { next }
{
    rows++
    if (NF != 5 || $2 == "" || $3 == "" || $4 == "" || $5 == "") {
        printf "Invalid public contract row %d: expected five populated fields\n", rows > "/dev/stderr"
        failed = 1
        next
    }
    surface = $1
    capability = $2
    status = $3
    role = $4
    evidence = $5
    key = surface "/" capability
    if (status != "supported" && status != "focused" && status != "excluded") {
        printf "Invalid status for %s: %s\n", key, status > "/dev/stderr"
        failed = 1
    }
    if (role != "core" && role != "supporting" && role != "compatibility" && role != "boundary") {
        printf "Invalid product role for %s: %s\n", key, role > "/dev/stderr"
        failed = 1
    }
    if (key in seen) {
        printf "Duplicate public contract capability: %s\n", key > "/dev/stderr"
        failed = 1
    } else {
        seen[key] = 1
    }
    if (substr(evidence, 1, 5) == "test:") {
        test_name = substr(evidence, 6)
        if (!(test_name in known_tests)) {
            printf "Missing behavioral evidence for %s: %s\n", key, test_name > "/dev/stderr"
            failed = 1
        }
    } else if (substr(evidence, 1, 5) == "gate:" || substr(evidence, 1, 9) == "manifest:") {
        evidence_file = substr(evidence, index(evidence, ":") + 1)
        if (evidence_file == "" || !file_nonempty(project_dir "/" evidence_file)) {
            printf "Missing evidence file for %s: %s\n", key, evidence_file > "/dev/stderr"
            failed = 1
        }
    } else {
        printf "Unknown evidence kind for %s: %s\n", key, evidence > "/dev/stderr"
        failed = 1
    }
    roles[role]++
    statuses[status]++
}
END {
    if (failed) exit 1
    printf "Public contract: %d named capabilities; %d core, %d supporting, %d compatibility, %d boundaries; %d supported, %d focused, %d excluded\n",
        rows, roles["core"] + 0, roles["supporting"] + 0, roles["compatibility"] + 0, roles["boundary"] + 0,
        statuses["supported"] + 0, statuses["focused"] + 0, statuses["excluded"] + 0
}
' "$TESTS" "$CONTRACT"
