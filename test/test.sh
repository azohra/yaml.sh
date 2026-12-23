#!/bin/sh

# Assert that ./ysh fails with the expected status and diagnostic message.
# Usage: assertYshFails <status|any> <message> <ysh args...>
# Note: ./ysh reads stdin when no file argument is given, so sites that pipe
# input into ysh cannot use this helper.
assertYshFails() {
    ysh_expected_status=$1
    ysh_expected_message=$2
    shift 2
    ysh_failure_output=$(./ysh "$@" 2>&1)
    ysh_failure_status=$?
    if [ "$ysh_expected_status" = any ]; then
        assertNotEquals "expected failure: $ysh_expected_message" 0 "$ysh_failure_status"
    else
        assertEquals "expected status $ysh_expected_status: $ysh_expected_message" "$ysh_expected_status" "$ysh_failure_status"
    fi
    assertContains "$ysh_failure_output" "$ysh_expected_message"
}

testVersion() {
    assertEquals "v$(sed -n 's/^YSH_VERSION=//p' src/ysh.sh)" "$(./ysh --version)"
}

testHelp() {
    result=$(./ysh --help)
    assertEquals 0 $?
    assertContains "$result" "One readable shell file"
    assertContains "$result" "familiar to yq users"
    assertContains "$result" "events"
    assertContains "$result" "explain"
    assertContains "$result" "rolling back a failed write"
    assertContains "$result" "preview edits as unified diffs"
    assertContains "$result" "cannot keep comments and formatting"
    assertContains "$result" "disable eval()"
    assertContains "$(PATH=/nonexistent ./ysh --help)" "YAML.sh"
}

testYqStyleFileQuery() {
    assertEquals "value" "$(./ysh ".key_value.key" test/test.yml)"
    assertEquals "three" "$(./ysh ".object_list.list[2].name" test/test.yml)"
}

testStandardInputQuery() {
    assertEquals "42" "$(printf "%s\n" "answer: 42" | ./ysh ".answer")"
    assertEquals "value" "$(printf "%s\n" "key: value" | ./ysh ".key")"
}

testFileOnlyEmitsRoot() {
    result=$(./ysh test/test.yml)
    assertContains "$result" 'key_value:
  key: value'
    assertContains "$result" '  list:
    - one
    - two'
}

testFileFirstCompatibility() {
    assertEquals "value" "$(./ysh test/test.yml ".key_value.key")"
}

testJsonScalarTypes() {
    assertEquals '"text"' "$(./ysh ".types.string" test/advanced.yml --json)"
    assertEquals '"12"' "$(./ysh ".types.quoted_number" test/advanced.yml --json)"
    assertEquals "null" "$(./ysh ".types.null" test/advanced.yml --json)"
    assertEquals "true" "$(./ysh ".types.boolean" test/advanced.yml --json)"
    assertEquals "42" "$(./ysh ".types.binary" test/advanced.yml --json)"
    assertEquals "15" "$(./ysh ".types.octal" test/advanced.yml --json)"
    assertEquals "42" "$(./ysh ".types.hex" test/advanced.yml --json)"
    assertEquals "5.0" "$(./ysh ".types.trailing_float" test/advanced.yml --json)"
    assertEquals '"2026-08-02"' "$(./ysh ".types.timestamp" test/advanced.yml --json)"
}

testYqStyleOutputFlags() {
    assertEquals '{"name":"two","value":2}' "$(./ysh --json -o=json ".object_list.list[1]" test/test.yml)"
    assertEquals "value" "$(./ysh --output-format=raw ".key_value.key" test/test.yml)"
    ./ysh --indent=0 -o=yaml '.' test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
    ./ysh --unwrap-scalar=maybe '.key_value.key' test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
}

testCollectionsEmitYamlByDefault() {
    default_file=$SHUNIT_TMPDIR/default.yml
    printf '%s\n' 'base: &base {q: 1}' 'list: # all' '  - name: a # first' '    on: true' '  - name: b' 'use:' '  <<: *base' '  w: 2' 'pair:' '  - &s x' '  - *s' > "$default_file"
    assertEquals '- name: a # first
  on: true
- name: b' "$(./ysh '.list' "$default_file")"
    assertEquals 'a
b' "$(./ysh '.list[].name' "$default_file")"
    assertEquals 'x
---
&base {q: 1}
---
a' "$(./ysh '.pair[0], .base, .list[0].name' "$default_file")"
    assertEquals 'q: 1
w: 2' "$(./ysh '.use' "$default_file")"
    assertEquals '- &s x
- *s' "$(./ysh '.pair' "$default_file")"
    assertEquals '{"a":[1]}' "$(printf '{"a": [1]}' | ./ysh -p json .)"
    rm -f "$default_file"
}

testFlowCollections() {
    assertEquals "request" "$(./ysh ".complex.details.type" test/issues.yml)"
    assertEquals "three, four" "$(./ysh ".inline[2]" test/issues.yml)"
    assertEquals "item" "$(./ysh ".inline[3].name" test/issues.yml)"
    assertEquals '[{"name":"api"},{"name":"worker"}]' "$(printf '%s\n' 'items: [name: api, "name": worker,]' | ./ysh --json '.items')"
}

testBlockScalars() {
    assertEquals "$(printf "This value\ncan span multiple lines")" "$(./ysh ".literal" test/issues.yml)"
    assertEquals "This value folds onto one line" "$(./ysh ".folded" test/issues.yml)"
}

testBlockAndIndentlessSequences() {
    assertEquals '["item1","item2"]' "$(./ysh --json ".indented" test/issues.yml)"
    assertEquals '["item1","item2"]' "$(./ysh --json ".indentless" test/issues.yml)"
    assertEquals "ten" "$(./ysh ".long_list[10]" test/issues.yml)"
    assertEquals '[["one","two"],[["three"]]]' "$(printf '%s\n' '- - one' '  - two' '- - - three' | ./ysh --json '.')"
}

testScalarAndCollectionAliases() {
    assertEquals "hello" "$(./ysh ".scalar_alias" test/advanced.yml)"
    assertEquals "true" "$(./ysh ".mapping_alias.nested.enabled" test/advanced.yml)"
    assertEquals '["first","second"]' "$(./ysh --json ".list_alias" test/advanced.yml)"
    assertEquals "b" "$(./ysh ".flow_alias.y[1]" test/advanced.yml)"
    assertEquals "1" "$(./ysh ".sequence_aliases[1].x" test/advanced.yml)"
    assertEquals '"unicode anchor"' "$(printf '%s\n' '- &😁 unicode anchor' | ./ysh --json '.[0]')"
    assertEquals '"value"' "$(printf '%s\n' 'key: &an:chor value' 'copy: *an:chor' | ./ysh --json '.copy')"
}

testMergeKeysAndPrecedence() {
    assertEquals '{"color":"red","size":"large","shape":"square"}' "$(./ysh --json ".merged" test/advanced.yml)"
    assertEquals '{"color":"green","size":"small"}' "$(./ysh --json ".inline_merge" test/advanced.yml)"
    assertEquals '{"from":"flow","active":true}' "$(./ysh --json ".literal_merge" test/advanced.yml)"
    assertEquals '{"color":"purple","size":"small","shape":"square"}' "$(./ysh --json ".block_merge" test/advanced.yml)"
    assertEquals "literal" "$(./ysh '.["quoted_merge_key"]["<<"]' test/advanced.yml)"
}

testEmptyCollectionsSurviveParsing() {
    assertEquals "{}" "$(./ysh ".empty_mapping" test/advanced.yml)"
    assertEquals "[]" "$(./ysh ".empty_sequence" test/advanced.yml)"
    assertEquals "mapping" "$(./ysh ".empty_mapping" test/advanced.yml --type)"
    assertEquals "sequence" "$(./ysh ".empty_sequence" test/advanced.yml --type)"
}

testQuotedQueryKeys() {
    assertEquals "dotted" "$(./ysh '.["key.with.dots"]' test/advanced.yml)"
    assertEquals "dotted" "$(./ysh ".[\"key.with.dots\"]" test/advanced.yml)"
}

testExpressionIterationAndPipes() {
    assertEquals "$(printf "%s\n" api worker web)" "$(./ysh '.services[].name' test/expressions.yml)"
    assertEquals "$(printf "%s\n" api worker web)" "$(./ysh '.services[] | .name' test/expressions.yml)"
    assertEquals "$(printf "%s\n" platform west)" "$(./ysh '.metadata[]' test/expressions.yml)"
}

testExpressionSelectAndComparisons() {
    assertEquals "$(printf "%s\n" api web)" "$(./ysh '.services[] | select(.enabled == true) | .name' test/expressions.yml)"
    assertEquals "$(printf "%s\n" api worker)" "$(./ysh '.services[] | select(.port >= 8080) | .name' test/expressions.yml)"
    assertEquals "web" "$(./ysh '.services[] | select(.tier == "frontend") | .name' test/expressions.yml)"
    assertEquals "worker" "$(./ysh '.services[] | select(.name != "api" and .enabled == false) | .name' test/expressions.yml)"
    assertEquals "$(printf "%s\n" true true false)" "$(./ysh '.services[] | .port >= 8080' test/expressions.yml)"
    assertEquals "false" "$(./ysh -n '[1, 2] == [1, 2]')"
    assertEquals "false" "$(./ysh -n '{a: 1} == {a: 1}')"
}

testExpressionBooleanFilters() {
    assertEquals "$(printf "%s\n" api web)" "$(./ysh '.services[] | select(.enabled and .port < 9000) | .name' test/expressions.yml)"
    assertEquals "$(printf "%s\n" false true false)" "$(./ysh '.services[] | .enabled | not' test/expressions.yml)"
    assertEquals "$(printf "%s\n" api web)" "$(./ysh '.services[] | select(.enabled) | .name' test/expressions.yml)"
}

testExpressionErrorGuards() {
    assertEquals 'true' "$(./ysh -n --json 'true or error("must not run")')"
    assertEquals 'false' "$(./ysh -n --json 'false and error("must not run")')"

    assertYshFails any 'guard failed' -n 'false or error("guard failed")'

    result=$(printf '%s\n' 'kind: Service' | ./ysh 'with(.kind; select(. == "Deployment") or error("expected Deployment"))' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'expected Deployment'
}

testExpressionAlternativeDefaults() {
    assertEquals "fallback" "$(./ysh '.missing // "fallback"' test/expressions.yml)"
    assertEquals "fallback" "$(./ysh '.unset // "fallback"' test/expressions.yml)"
    assertEquals "fallback" "$(./ysh '.disabled // "fallback"' test/expressions.yml)"
    assertEquals "platform" "$(./ysh '.metadata.owner // "fallback"' test/expressions.yml)"
}

testExpressionCollectionHelpers() {
    assertEquals "3" "$(./ysh '.services | length' test/expressions.yml)"
    assertEquals "8" "$(./ysh '.metadata.owner | length' test/expressions.yml)"
    assertEquals '["owner","region"]' "$(./ysh --json '.metadata | keys' test/expressions.yml)"
    assertEquals '[0,1,2]' "$(./ysh --json '.services | keys' test/expressions.yml)"
    assertEquals "true" "$(./ysh '.metadata | has("owner")' test/expressions.yml)"
    assertEquals "false" "$(./ysh '.metadata | has("missing")' test/expressions.yml)"
    assertEquals "true" "$(./ysh '.services | has(2)' test/expressions.yml)"
    assertEquals "false" "$(./ysh '.services | has(-1)' test/expressions.yml)"
    assertEquals "false" "$(./ysh '.services | has(9)' test/expressions.yml)"
}

testExpressionKindAndType() {
    assertEquals "map" "$(./ysh '.metadata | kind' test/expressions.yml)"
    assertEquals "seq" "$(./ysh '.services | kind' test/expressions.yml)"
    assertEquals "scalar" "$(./ysh '.services[0].name | kind' test/expressions.yml)"
    assertEquals "!!int" "$(./ysh '.services[0].port | type' test/expressions.yml)"
    assertEquals "!!bool" "$(./ysh '.services[0].enabled | type' test/expressions.yml)"
}

testExpressionMissingValuesAreNull() {
    assertEquals "null" "$(./ysh --json '.missing' test/expressions.yml)"
    assertEquals "null" "$(./ysh --json '.services[99]' test/expressions.yml)"
    assertEquals "null" "$(./ysh --json '.services[0].missing' test/expressions.yml)"
}

testExpressionBareRootFilters() {
    assertEquals "5" "$(./ysh 'length' test/expressions.yml)"
    assertEquals "2" "$(printf '%s\n' '[one, two]' | ./ysh 'length')"
}

testExpressionJsonStreams() {
    assertEquals "$(printf '%s\n' '{"name":"api","enabled":true,"port":8080,"tier":"backend"}' '{"name":"web","enabled":true,"port":3000,"tier":"frontend"}')" "$(./ysh --json '.services[] | select(.enabled)' test/expressions.yml)"
}

testExpressionRecursiveAndOptionalTraversal() {
    assertEquals "$(printf '%s\n' api worker web)" "$(./ysh '.. | select(has("name")) | .name' test/expressions.yml)"
    assertEquals "" "$(./ysh '.metadata.owner[]?' test/expressions.yml)"
    assertEquals "null" "$(./ysh --json '.missing?' test/expressions.yml)"
    assertEquals "null" "$(./ysh --json '.services[99]?' test/expressions.yml)"
}

testExpressionArrayAndObjectConstruction() {
    assertEquals '["platform","api","worker","web"]' "$(./ysh --json '[.metadata.owner, .services[].name]' test/expressions.yml)"
    assertEquals '{"owner":"platform","count":3}' "$(./ysh --json '{owner: .metadata.owner, count: (.services | length)}' test/expressions.yml)"
    assertEquals '{"name":"api","enabled":true}' "$(./ysh -n --json '{name: "api", enabled: true}')"
}

testExpressionArithmetic() {
    assertEquals "14" "$(./ysh -n --json '2 + 3 * 4')"
    assertEquals "2.5" "$(./ysh -n --json '5 / 2')"
    assertEquals '"yaml.sh"' "$(./ysh -n --json '"yaml" + ".sh"')"
    assertEquals '[1,2,3]' "$(./ysh -n --json '[1, 2] + [3]')"
    assertEquals '{"a":1,"b":3,"c":4}' "$(./ysh -n --json '{left: {a: 1, b: 2}, right: {b: 3, c: 4}} | .left + .right')"
}

testExpressionAssignmentAndCreation() {
    assertEquals '{"owner":"core","region":"west"}' "$(./ysh --json '.metadata.owner = "core" | .metadata' test/expressions.yml)"
    assertEquals '"stable"' "$(./ysh --json '.release.channel = "stable" | .release.channel' test/expressions.yml)"
    assertEquals "$(printf '%s\n' active backend active)" "$(./ysh '(.services[] | select(.enabled) | .tier) = "active" | .services[].tier' test/expressions.yml)"
}

testExpressionRelativeAndCompoundUpdates() {
    assertEquals "$(printf '%s\n' false true false)" "$(./ysh --json '.services[].enabled |= not | .services[].enabled' test/expressions.yml)"
    assertEquals "8100" "$(./ysh --json '.services[0].port += 20 | .services[0].port' test/expressions.yml)"
    assertEquals '"platform-team"' "$(./ysh --json '.metadata.owner += "-team" | .metadata.owner' test/expressions.yml)"
}

testExpressionDeletion() {
    assertEquals '{"owner":"platform"}' "$(./ysh --json 'del(.metadata.region) | .metadata' test/expressions.yml)"
    assertEquals "$(printf '%s\n' api web)" "$(./ysh 'del(.services[1]) | .services[].name' test/expressions.yml)"
    assertEquals '{"owner":"platform","region":"west"}' "$(./ysh --json 'del(.missing) | .metadata' test/expressions.yml)"
}

testExpressionMapAndCommaStreams() {
    assertEquals '["api","worker","web"]' "$(./ysh --json '.services | map(.name)' test/expressions.yml)"
    assertEquals '{"owner":"PLATFORM","region":"WEST"}' "$(./ysh --json '.metadata | map_values(upcase)' test/expressions.yml)"
    assertEquals "$(printf '%s\n' platform west)" "$(./ysh '.metadata.owner, .metadata.region' test/expressions.yml)"
}

testExpressionEntries() {
    assertEquals '[{"key":"owner","value":"platform"},{"key":"region","value":"west"}]' "$(./ysh --json '.metadata | to_entries' test/expressions.yml)"
    assertEquals '{"owner":"platform","region":"west"}' "$(./ysh --json '.metadata | to_entries | from_entries' test/expressions.yml)"
    assertEquals '{"owner":"PLATFORM","region":"WEST"}' "$(./ysh --json '.metadata | with_entries(.value |= upcase)' test/expressions.yml)"
}

testExpressionSequenceAndStringHelpers() {
    assertEquals '[1,1,2,3]' "$(./ysh -n --json '[3, 1, 2, 1] | sort')"
    assertEquals '[3,1,2]' "$(./ysh -n --json '[3, 1, 2, 1] | unique')"
    assertEquals '[1,2,3,4]' "$(./ysh -n --json '[[1, 2], [3, [4]]] | flatten')"
    assertEquals '["yaml","sh"]' "$(./ysh -n --json '"yaml.sh" | split(".")')"
    assertEquals '"yaml.sh"' "$(./ysh -n --json '["yaml", "sh"] | join(".")')"
    assertEquals 'true' "$(./ysh -n --json '"yaml.sh" | startswith("yaml") and endswith(".sh")')"
    assertEquals '6' "$(./ysh -n --json '[1, 2, 3] | add')"
    assertEquals '"yaml.sh"' "$(./ysh -n --json '["yaml", ".", "sh"] | add')"
}

testExpressionSlicesInterpolationAndRegex() {
    assertEquals '["worker","web"]' "$(./ysh --json '.services[1:3] | map(.name)' test/expressions.yml)"
    assertEquals '["api","worker"]' "$(./ysh --json '.services[:-1] | map(.name)' test/expressions.yml)"
    assertEquals '"platform/api/3"' "$(./ysh --json '"\(.metadata.owner)/\(.services[0].name)/\(.services | length)"' test/expressions.yml)"
    assertEquals 'true' "$(./ysh -n --json '"yaml.sh" | test("^[a-z]+\\.sh$")')"
    assertEquals '"YAML.sh/YAML.sh"' "$(./ysh -n --json '"yaml.sh/yaml.sh" | sub("yaml"; "YAML")')"
    assertEquals '"&-&"' "$(./ysh -n --json '"a-a" | sub("a"; "&")')"
    assertEquals '"-a-"' "$(./ysh -n --json '"ab" | sub("b*"; "-")')"
    assertEquals '"literal \\(text)"' "$(./ysh -n --json '"literal \\(text)"')"
}

testExpressionProjectedCollectionsAndQuantifiers() {
    assertEquals '[{"name":"api","port":80},{"name":"worker","port":443},{"name":"admin","port":443}]' "$(./ysh -n --json '[{name: "worker", port: 443}, {name: "api", port: 80}, {name: "admin", port: 443}] | sort_by(.port)')"
    assertEquals '[[{"name":"worker","port":443},{"name":"admin","port":443}],[{"name":"api","port":80}]]' "$(./ysh -n --json '[{name: "worker", port: 443}, {name: "api", port: 80}, {name: "admin", port: 443}] | group_by(.port)')"
    assertEquals '[{"name":"worker","port":443},{"name":"api","port":80}]' "$(./ysh -n --json '[{name: "worker", port: 443}, {name: "api", port: 80}, {name: "admin", port: 443}] | unique_by(.port)')"
    assertEquals '1' "$(./ysh -n --json '[3, 1, 2] | min')"
    assertEquals '3' "$(./ysh -n --json '[3, 1, 2] | max')"
    assertEquals '"web"' "$(./ysh --json '.services | min_by(.port) | .name' test/expressions.yml)"
    assertEquals '"worker"' "$(./ysh --json '.services | max_by(.port) | .name' test/expressions.yml)"
    assertEquals 'true' "$(./ysh -n --json '[false, true] | any')"
    assertEquals 'false' "$(./ysh -n --json '[true, false] | all')"
    assertEquals 'true' "$(./ysh -n --json '[1, 2, 3] | any_c(. == 2)')"
    assertEquals 'true' "$(./ysh -n --json '[1, 2, 3] | all_c(. > 0)')"
}

testExpressionVariablesAndDynamicIndexes() {
    assertEquals '"web"' "$(./ysh --json '.services[-1].name' test/expressions.yml)"
    assertEquals '"platform"' "$(./ysh -n --json '{key: "owner", data: {owner: "platform"}} | .key as $key | .data[$key]')"
    assertEquals '{"owner":"platform","region":"west"}' "$(./ysh --json '.metadata as $meta | {owner: $meta.owner, region: $meta.region}' test/expressions.yml)"
    assertEquals '{"a":{"b":"changed","c":"also"}}' "$(printf '%s\n' 'a:' '  b: one' '  c: two' | ./ysh --json '.a ref $target | $target.b = "changed" | $target.c = "also"')"
}

assertInplaceEdit() {
    printf '%b' "$1" > "$SHUNIT_TMPDIR/inplace.yml"
    ./ysh -i "$2" "$SHUNIT_TMPDIR/inplace.yml"
    assertEquals "$2" "$(printf '%b' "$3")" "$(cat "$SHUNIT_TMPDIR/inplace.yml")"
}

testInplaceEditsInsideListItems() {
    assertInplaceEdit 'm:\n  - x: 1\n    y: 2\n  - 3\n' '.m[0].z = 3' 'm:\n  - x: 1\n    y: 2\n    z: 3\n  - 3\n'
    assertInplaceEdit 'm:\n  - x: 1\n    y: 2\n  - 3\n' '.m[0] += {"z": 3}' 'm:\n  - x: 1\n    y: 2\n    z: 3\n  - 3\n'
    assertInplaceEdit 'x:\n- 1\ny: 2\n# end\n' '. += {"z": 3}' 'x:\n- 1\ny: 2\nz: 3\n# end\n'
    assertInplaceEdit 'm:\n  - x: |\n      z\n    y: 2\n' '.m[0].x = "a"' 'm:\n  - x: |-\n      a\n    y: 2\n'
    assertInplaceEdit 'm:\n  - x:\n    - 1\n    y: 2\n' '.m[0].x += [2]' 'm:\n  - x:\n    - 1\n    - 2\n    y: 2\n'
    assertInplaceEdit 'm:\n  - - 1\n    - 2\n  - - 3\n' '.m[0][0] = 5' 'm:\n  - - 5\n    - 2\n  - - 3\n'
    assertInplaceEdit 'm:\n  - - 1\n    - 2\n  - - 3\n' 'del(.m[0])' 'm:\n  - - 3\n'
    for first_entry in 'x: 1' 'x: [1]' '- 1'; do
        printf 'm:\n  - %s\n    %s\n' "$first_entry" "$(echo "$first_entry" | sed 's/x/y/;s/1/2/')" > "$SHUNIT_TMPDIR/inplace.yml"
        expected=$(./ysh --json 'del(.m[0][] | select(line == 2))' "$SHUNIT_TMPDIR/inplace.yml")
        ./ysh -i 'del(.m[0][] | select(line == 2))' "$SHUNIT_TMPDIR/inplace.yml"
        assertEquals "$first_entry" "$expected" "$(./ysh --json . "$SHUNIT_TMPDIR/inplace.yml")"
        assertContains "$expected" 2
    done
}

testInplaceEditsKeepTheQueriedValue() {
    assertInplaceEdit 'x: [1,\n  2]\n# y\ny: 1\n' 'del(.x)' '# y\ny: 1\n'
    assertInplaceEdit 'm: # c\n  x: 1\n\nb: 2\n' 'del(.m.x)' 'm: {} # c\n\nb: 2\n'
    assertInplaceEdit 'm:\n  - 1\n  - 2\nb: 2\n' 'del(.m[])' 'm: []\nb: 2\n'
    assertInplaceEdit 'x: 1\n' 'del(.x)' '{}\n'
    assertInplaceEdit 'm:\n  x: 1\nb: 2\n' '.m.y = 3 | del(.m)' 'b: 2\n'
    assertInplaceEdit 'm:\n  x: 1\n  y: 2\nb: 2\n' '.m.z = 3 | del(.m.y)' 'm:\n  x: 1\n  z: 3\nb: 2\n'
    assertInplaceEdit 'x:\nl:\n  -\n  - 2\n' '.x = 1 | .l[0] = 1' 'x: 1\nl:\n  - 1\n  - 2\n'
    assertInplaceEdit 'k: |\n  text # no\nb: 1\n' '.k = 4' 'k: 4\nb: 1\n'
    assertInplaceEdit 'k: |\n  text\n' '.k = "  x"' 'k: "  x"\n'
    assertInplaceEdit 'k:\t1\nc: |\n  a\n   \n' '.k = 7 | .d = 1' 'k: 7\nc: |\n  a\n   \nd: 1\n'
    printf "k: 'a'\n" > "$SHUNIT_TMPDIR/inplace.yml"
    ./ysh -i '.k = "a\nb"' "$SHUNIT_TMPDIR/inplace.yml"
    assertEquals 'k: "a\nb"' "$(cat "$SHUNIT_TMPDIR/inplace.yml")"
    assertInplaceEdit 'k: a\n  b\nc: 1\n' '.k = 7' 'k: 7\nc: 1\n'
    assertInplaceEdit 'k:\n  a\n  b\n' '.k = 7' 'k: 7\n'
    assertInplaceEdit '? k\n: 1\nc: 1\n' 'del(.k)' 'c: 1\n'
    assertInplaceEdit '? a\n? b\nc:\n' '.b = 7' 'a: null\nb: 7\nc: null\n'
    assertEquals '1
2
3' "$(printf '? a\n? b\nc:\n' | ./ysh '.[] | line')"
    assertInplaceEdit '- |+\n  a\n\n' '. += [7]' '- |+\n  a\n\n- 7\n'
    assertInplaceEdit 'k: |-\n  a\n  \tb\n' '.c = 1' 'k: |-\n  a\n  \tb\nc: 1\n'
    assertInplaceEdit '? k\n: |2\n    a\n  b\nf: >2\n    a\n\n  b\nc: 1\n' '.c = 2' '? k\n: |2\n    a\n  b\nf: >2\n    a\n\n  b\nc: 2\n'
    assertInplaceEdit '? k\n: 1\nt: |2\n    a\n  b\nc: 1\n' 'del(.k)' 't: |2\n    a\n  b\nc: 1\n'
}

testInplaceSavesWholeDocumentResults() {
    whole='# top\na: 1 # one\nb: 2\nm: {x: 1}\n'
    assertInplaceEdit "$whole" '. * {"b": 3, "m": {"y": 2}}' '# top\na: 1 # one\nb: 3\nm: {x: 1, y: 2}\n'
    assertInplaceEdit "$whole" 'pick(["a"])' '# top\na: 1 # one\n'
    assertInplaceEdit "$whole" 'omit(["a"]) | .c = 4' '# top\nb: 2\nm: {x: 1}\nc: 4\n'
    assertInplaceEdit "$whole" '. as $d | $d + {"c": 4}' '# top\na: 1 # one\nb: 2\nm: {x: 1}\nc: 4\n'
    assertInplaceEdit "$whole" '.a = 5 | .m' '# top\na: 5 # one\nb: 2\nm: {x: 1}\n'
    assertInplaceEdit "$whole" 'select(.a == 9)' "$whole"
    assertInplaceEdit "$whole" 'sort_keys(.m) | map_values(. + 1)' "$whole"
    assertInplaceEdit 'a: 1\n---\na: 2\n' '. + {"b": 3}' 'a: 1\nb: 3\n---\na: 2\nb: 3\n'
    before=$(cat "$SHUNIT_TMPDIR/inplace.yml")
    for partial in .a '.a | . + 1' 'keys' 'to_entries | .[0]' '.[]'; do
        ./ysh -i "$partial" "$SHUNIT_TMPDIR/inplace.yml" > "$SHUNIT_TMPDIR/partial" 2>&1
        assertEquals "$partial" 1 $?
        ./ysh --check "$partial" "$SHUNIT_TMPDIR/inplace.yml" > /dev/null 2>&1
        assertEquals "$partial" 2 $?
        assertContains "$partial" "$(cat "$SHUNIT_TMPDIR/partial")" 'returns part of the document'
    done
    assertContains "$(./ysh -i '., {"z": 1}' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'part of the document'
    assertEquals "$before" "$(cat "$SHUNIT_TMPDIR/inplace.yml")"

    printf 'b: 2\nm: {y: 2}\n' > "$SHUNIT_TMPDIR/second.yml"
    printf 'a: 1 # one\nm: {x: 1}\n' > "$SHUNIT_TMPDIR/inplace.yml"
    ./ysh ea -i 'select(fileIndex == 0) * select(fileIndex == 1)' "$SHUNIT_TMPDIR/inplace.yml" "$SHUNIT_TMPDIR/second.yml"
    assertEquals 'a: 1 # one
m: {x: 1, y: 2}
b: 2' "$(cat "$SHUNIT_TMPDIR/inplace.yml")"
    assertEquals 'b: 2
m: {y: 2}' "$(cat "$SHUNIT_TMPDIR/second.yml")"
    printf 'a: 1\n---\nb: 2\n' > "$SHUNIT_TMPDIR/inplace.yml"
    ./ysh ea -i '. as $d ireduce ({}; . * $d)' "$SHUNIT_TMPDIR/inplace.yml"
    assertEquals 'a: 1
b: 2' "$(cat "$SHUNIT_TMPDIR/inplace.yml")"
}

testSortKeysSortsTheDocument() {
    sorted='z: 1 # z\na:\n  # d\n  d: 1\n\n  c: [{y: 1, x: 2}] # c\nm: {k: 1, b: 2}\n'
    assertInplaceEdit "$sorted" 'sort_keys(.a)' 'z: 1 # z\na:\n\n  c: [{y: 1, x: 2}] # c\n  # d\n  d: 1\nm: {k: 1, b: 2}\n'
    assertInplaceEdit "$sorted" 'sort_keys(.m)' 'z: 1 # z\na:\n  # d\n  d: 1\n\n  c: [{y: 1, x: 2}] # c\nm: {b: 2, k: 1}\n'
    assertInplaceEdit "$sorted" 'sort_keys(..) | .z = 9' 'a:\n  c: [{x: 2, y: 1}] # c\n  # d\n  d: 1\nm: {b: 2, k: 1}\nz: 9 # z\n'
    ./ysh --check 'sort_keys(..)' "$SHUNIT_TMPDIR/inplace.yml" > /dev/null
    assertEquals 0 $?
    assertInplaceEdit 'a: &b {y: 1, x: 2}\nm:\n  <<: *b\n  k: 1\n  c: *b\n' 'sort_keys(..)' 'a: &b {x: 2, y: 1}\nm:\n  <<: *b\n  c: *b\n  k: 1\n'
    assertInplaceEdit 'z: &b {y: 1, x: 2}\nm:\n  <<: *b\n  a: *b\n' 'explode(.) | sort_keys(..)' 'm:\n  a: {x: 2, y: 1}\n  x: 2\n  y: 1\nz: {x: 2, y: 1}\n'
    assertEquals '{y: 1}' "$(printf 'z: &b {y: 1}\na: *b\n' | ./ysh '.z | explode(.)')"
    printf 'a: &b 1\nz: *b\nc: &b 2\n' > "$SHUNIT_TMPDIR/inplace.yml"
    assertContains "$(./ysh -i 'sort_keys(.)' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'moves it below *b'
    printf 'z: &b 1\na: *b\n' > "$SHUNIT_TMPDIR/inplace.yml"
    assertContains "$(./ysh -i 'sort_keys(.)' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'moves it below *b'
}

testInplaceEditsKeepAliasesValid() {
    assertInplaceEdit 'base: &A {a: 1}\nuse: *A\n' '.base = 5' 'base: &A 5\nuse: *A\n'
    assertInplaceEdit 'base: &A {a: 1}\nuse: *A\nc: 1\n' 'del(.base, .use)' 'c: 1\n'
    assertInplaceEdit 'l:\n  - &A a\nuse: *A\n' '.l += [7]' 'l:\n  - &A a\n  - 7\nuse: *A\n'
    assertInplaceEdit 'l: [&A a]\nuse: *A\nin: *A\n' '.l += [7]' 'l: [&A a, 7]\nuse: *A\nin: *A\n'
    assertInplaceEdit 'l: [&L {z: 1}, !t [2]]\nuse: *L\n' '.l += [7]' 'l: [&L {z: 1}, !t [2], 7]\nuse: *L\n'
    assertInplaceEdit '&k a: 1\nb: *k\n' '.c = 1' '&k a: 1\nb: *k\nc: 1\n'
    printf 'base: &A {a: 1, b: &I 2}\nuse: *I\nin:\n  <<: *A\n' > "$SHUNIT_TMPDIR/inplace.yml"
    before=$(cat "$SHUNIT_TMPDIR/inplace.yml")
    printf 'a: &k x\n*k : 1\n' > "$SHUNIT_TMPDIR/key.yml"
    assertContains "$(./ysh -i 'del(.a)' "$SHUNIT_TMPDIR/key.yml" 2>&1)" 'while the key *k still uses it'
    assertContains "$(./ysh -i 'del(.base)' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'removes the anchor &I, or moves it below *I'
    assertContains "$(./ysh -i '.base = {"b": 1}' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'removes the anchor &I'
    assertContains "$(./ysh -i 'del(.use) | .base = 5' "$SHUNIT_TMPDIR/inplace.yml" 2>&1)" 'merge source'
    assertEquals "$before" "$(cat "$SHUNIT_TMPDIR/inplace.yml")"
}

testUpdatesReadFromTheWholeInput() {
    update='{a: 1, b: 2, l: [1], m: {k: v, z: deep}, key: k, items: [{a: 1, b: 10}, {a: 2, b: 20}]}'
    assertEquals '[3,2]' "$(echo "$update" | ./ysh --json '.a += .b | [.a, .b]')"
    assertEquals '[2,3]' "$(echo "$update" | ./ysh --json '(.a, .b) += .a | [.a, .b]')"
    assertEquals '[2,1]' "$(echo "$update" | ./ysh --json '(.a, .b) = (.b, .a) | [.a, .b]')"
    assertEquals '[{"a":11,"b":10},{"a":22,"b":20}]' "$(echo "$update" | ./ysh --json '[.items[] | .a += .b]')"
    assertEquals '[{"a":10,"b":10,"c":10},{"a":20,"b":20,"c":20}]' "$(echo "$update" | ./ysh --json '[.items[] | (.a, .c) = .b]')"
    assertEquals '[1,1]' "$(echo "$update" | ./ysh --json '.a = (.l[] | select(. > 9)) | .a += (.l[] | select(. > 9)) | [.a, .l[0]]')"
    assertEquals '"v"' "$(echo "$update" | ./ysh --json '.m[.key]')"
    assertEquals '"v"' "$(echo "$update" | ./ysh --json '. as $r | {"id": "k"} | $r.m[.id]')"
}

testVariablesKeepTheirValue() {
    bound='{a: 1, b: 2, m: {k: v}, s: &s [x], t: *s}'
    assertEquals '[2,1]' "$(echo "$bound" | ./ysh --json '.a as $x | .b as $y | .b = $x | .a = $y | [.a, .b]')"
    assertEquals '{"k":"v"}' "$(echo "$bound" | ./ysh --json '. as $r | del(.m) | $r.m')"
    assertEquals '[{"k":"v"},{"k":"n"}]' "$(echo "$bound" | ./ysh --json '.m as $x | ($x | .k = "n") as $n | [.m, $n]')"
    assertEquals '{"k":"n"}' "$(echo "$bound" | ./ysh --json '.m ref $x | $x.k = "n" | .m')"
    assertEquals '["m","k"]' "$(echo "$bound" | ./ysh --json '.m as $x | .a = 5 | $x.k | path')"
    bound_file=$SHUNIT_TMPDIR/bound.yml
    printf 'a: 1 # one\nm: # map\n  k:   v\nn: 2\n' > "$bound_file"
    ./ysh -i --preserve-only '.m as $x | ($x | .k = "changed") as $y | .n = $x.k | .a = $y.k' "$bound_file"
    assertEquals 'a: changed # one
m: # map
  k:   v
n: changed' "$(cat "$bound_file")"
    rm -f "$bound_file"
}

testWildcardsPaddingAndExplode() {
    assertEquals '[true,true,false,true,false,false]' "$(echo '{s: "a.cat", n: 12}' | ./ysh --json '[.s == "*cat", .s == "a?c*", .s == "?cat", .n == "1*", .nope == "*", .s != "*.*"]')"
    assertEquals '{"l":[1,null,3],"n":[null,{"x":1}]}' "$(echo '{l: [1], n: }' | ./ysh --json '.l[2] = 3 | .n[1].x = 1')"
    assertContains "$(echo '{l: [1]}' | ./ysh '.l[-3] = 3' 2>&1)" 'index -3 is before the start'
    exploded=$(printf 'x: &x {q: 1}\ny: *x\nz: {<<: *x}\n')
    assertEquals 'x: &x {q: 1}
y:
  q: 1
z: {<<: *x}' "$(echo "$exploded" | ./ysh 'explode(.y)')"
    assertContains "$(echo "$exploded" | ./ysh 'explode(.x)' 2>&1)" 'cannot explode the anchor &x'
}

testExpressionReduceAndDeepMerge() {
    assertEquals '20170' "$(./ysh --json 'reduce .services[].port as $port (0; . + $port)' test/expressions.yml)"
    assertEquals '6' "$(./ysh -n --json '[1, 2, 3][] as $item ireduce (0; . + $item)')"
    assertEquals '{"api":8080,"worker":9090,"web":3000}' "$(./ysh --json '.services[] as $service ireduce ({}; . * {($service.name): $service.port})' test/expressions.yml)"
    assertEquals '{"a":{"x":1,"y":3,"z":4},"b":1,"c":2}' "$(./ysh -n --json '{a: {x: 1, y: 2}, b: 1} * {a: {y: 3, z: 4}, c: 2}')"
}

testReducersExtendTheirResultInPlace() {
    reduce_file=$SHUNIT_TMPDIR/reduce.yml
    awk 'BEGIN { while (++i <= 3000) print "- " i }' > "$reduce_file"
    assertEquals '3000' "$(./ysh --json '.[] as $x ireduce ([]; . + [$x]) | length' "$reduce_file")"
    assertEquals '3000' "$(./ysh --json '.[] as $x ireduce ({}; . * {"m": {("k" + ($x | to_string)): $x}}) | .m | length' "$reduce_file")"
    printf 'keep: [a]\nitems: [1, 2, 3]\nm:\n  a: 1 # one\n  b: {c: 2}\n' > "$reduce_file"
    assertEquals '{"out":["a",1,2,3],"keep":["a"]}' "$(./ysh --json '. as $r | {"out": (.items[] as $x ireduce ($r.keep; . + [$x])), "keep": .keep}' "$reduce_file")"
    assertEquals '[[],[[]],[[],[[]]]]' "$(./ysh --json '.items[] as $x ireduce ([]; . + [.])' "$reduce_file")"
    assertEquals '["i","i","i","i","i","i","i","i"]' "$(./ysh --json '.items[] as $x ireduce (["i"]; . + .)' "$reduce_file")"
    ./ysh -i '. as $r | .m = (.items[] as $x ireduce ($r.m; . * {"b": {("k" + ($x | to_string)): $x}}))' "$reduce_file"
    assertEquals '{"a":1,"b":{"c":2,"k1":1,"k2":2,"k3":3}}' "$(./ysh --json '.m' "$reduce_file")"
}

testExpressionMergeModifiers() {
    assertEquals '{"array":[3,4],"value":"right"}' "$(./ysh -n --json '{array: [1, 2], value: "left"} * {array: [3, 4], value: "right"}')"
    assertEquals '{"array":[1,2,3,4],"value":"right"}' "$(./ysh -n --json '{array: [1, 2], value: "left"} *+ {array: [3, 4], value: "right"}')"
    assertEquals '{"thing":"two","cat":"frog"}' "$(./ysh -n --json '{thing: "one", cat: "frog"} *? {missing: "two", thing: "two"}')"
    assertEquals '{"thing":"one","cat":"frog","missing":"two"}' "$(./ysh -n --json '{thing: "one", cat: "frog"} *n {missing: "two", thing: "two"}')"
    assertEquals '{"a":{"x":1,"y":2}}' "$(./ysh -n --json '{a: {x: 1}} *n {a: {y: 2}}')"
    assertEquals '[{"name":"fred","age":34},{"name":"bob","age":32}]' "$(./ysh -n --json '[{name: "fred", age: 12}, {name: "bob", age: 32}] *d [{name: "fred", age: 34}]')"
    assertEquals '[{"x":1,"y":2}]' "$(./ysh -n --json '[{x: 1}] *dn [{y: 2}]')"
    assertEquals '[1,3]' "$(./ysh -n --json '[1] *dn [2, 3]')"
    assertEquals '{"thing":[1,2,3,4]}' "$(./ysh -n --json '{thing: [1, 2]} *?+ {thing: [3, 4], another: [1]}')"
}

testExpressionPathBasedUpdates() {
    assertEquals '{"a":{"b":1,"c":2}}' "$(printf '%s\n' 'a: {b: 1}' | ./ysh --json 'setpath(["a", "c"]; 2)')"
    assertEquals '{"a":{"items":[null,null,{"name":"third"}]}}' "$(printf '%s\n' 'a: {}' | ./ysh --json 'setpath(["a", "items", 2, "name"]; "third")')"
    assertEquals '{"a":{"c":2},"items":["zero","two"]}' "$(printf '%s\n' 'a: {b: 1, c: 2}' 'items: [zero, one, two]' | ./ysh --json 'delpaths([["a", "b"], ["items", 1]])')"

    result=$(printf '%s\n' 'a: 1' | ./ysh 'setpath(["a", "b"]; 2)' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "cannot traverse"
}

testExpressionEnvironmentComposition() {
    assertEquals '{"name":"api","ports":[80,443]}' "$(YSH_TEST_CONFIG='{name: api, ports: [80, 443]}' ./ysh -n --json 'env(YSH_TEST_CONFIG)')"
    assertEquals '"literal: [text]"' "$(YSH_TEST_TEXT='literal: [text]' ./ysh -n --json 'strenv(YSH_TEST_TEXT)')"
    assertEquals '""' "$(env -u YSH_TEST_MISSING ./ysh -n --json 'strenv(YSH_TEST_MISSING)')"
    assertEquals '"hello world / world"' "$(printf '%s\n' 'value: hello $YSH_TEST_NAME / ${YSH_TEST_NAME}' | YSH_TEST_NAME=world ./ysh --json '.value | envsubst')"
    assertEquals '"fallback/default"' "$(printf '%s\n' 'value: ${YSH_TEST_EMPTY:-fallback}/${YSH_TEST_MISSING-default}' | YSH_TEST_EMPTY='' ./ysh --json '.value | envsubst')"

    result=$(YSH_TEST_CONFIG=value ./ysh --security-disable-env-ops -n 'env(YSH_TEST_CONFIG)' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "environment operations are disabled"
    result=$(env -u YSH_TEST_MISSING ./ysh -n 'env(YSH_TEST_MISSING)' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "not provided in env()"
    result=$(printf '%s\n' 'value: ${YSH_TEST_EMPTY}' | YSH_TEST_EMPTY='' ./ysh '.value | envsubst(ne, ff)' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "is empty"
}

testExpressionStructuralContextAndScopedUpdates() {
    input=$(printf '%s\n' 'a:' '  b: [10, 20]' 'c: 3')
    assertEquals '["a","b",1]' "$(printf '%s\n' "$input" | ./ysh --json '.. | select(. == 20) | path')"
    assertEquals '[10,20]' "$(printf '%s\n' "$input" | ./ysh --json '.. | select(. == 20) | parent')"
    assertEquals '[]' "$(printf '%s\n' "$input" | ./ysh --json 'path')"
    assertEquals '' "$(printf '%s\n' "$input" | ./ysh --json 'parent')"
    assertEquals '{"a":{"x":9,"y":2},"b":3}' "$(printf '%s\n' 'a:' '  x: 1' '  y: 2' 'b: 3' | ./ysh --json 'with(.a; .x = 9)')"
}

testExpressionConversionAndKeyOrdering() {
    assertEquals '12' "$(printf '%s\n' 'value: "12"' | ./ysh --json '.value | to_number')"
    assertEquals '1.5' "$(printf '%s\n' 'value: "1.5"' | ./ysh --json '.value | to_number')"
    assertEquals '{"a":2,"m":{"z":3,"a":4},"z":1}' "$(printf '%s\n' 'z: 1' 'a: 2' 'm:' '  z: 3' '  a: 4' | ./ysh --json 'sort_keys(.)')"

    result=$(printf '%s\n' 'value: nope' | ./ysh '.value | to_number' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "cannot convert value to number"
}

testExpressionCapabilityClosure() {
    assertEquals '"cat"' "$(printf '%s\n' 'value: "  cat  "' | ./ysh --json '.value | trim')"
    assertEquals '["1","true","null","~","cat","an: object","- array\n- 2"]' "$(printf '%s\n' '- 1' '- true' '- null' '- ~' '- cat' '- an: object' '- - array' '  - 2' | ./ysh --json 'map(to_string)')"
    assertEquals '{"0":"zero","1":{"name":"one"}}' "$(printf '%s\n' '- zero' '- name: one' | ./ysh --json 'array_to_map')"
    assertEquals '[4,1,0]' "$(printf '%s\n' 'a: cat' 'b: bob' | ./ysh --json '[.b | column, .b | key | column, {"a": "new"} | column]')"
    assertEquals "$(printf '%s\n' 'a: cat' '---' 'b: dog')" "$(printf '%s\n' '- a: cat' '- b: dog' | ./ysh -o=yaml '.[] | split_doc')"
    assertEquals '{"a":{"c":3,"d":4},"b":2}' "$(printf '%s\n' 'b: 2' 'a:' '  d: 4' '  c: 3' | ./ysh --json 'sort_keys(..)')"
}

testExpressionPortableUtilities() {
    load_yaml=$SHUNIT_TMPDIR/load-yaml.yml
    load_text=$SHUNIT_TMPDIR/load-text.txt
    load_base64=$SHUNIT_TMPDIR/load-base64.txt
    load_props=$SHUNIT_TMPDIR/load-props.properties
    printf '%s\n' 'service:' '  name: loaded' '  ports: [80, 443]' > "$load_yaml"
    printf '%s\n' 'plain text' 'with two lines' > "$load_text"
    printf '%s\n' 'bG9hZGVkIHNlY3JldA==' > "$load_base64"
    printf '%s\n' 'service.name=props' 'service.ports.0=80' 'service.ports.1=443' > "$load_props"

    input=$(printf '%s\n' 'a:' '  cool: thing' 'text: a special string' "json: '{\"cool\":\"thing\",\"n\":3}'" 'yaml: |' '  foo: bar' '  list: [one, two]' 'pathExp: .a.cool')
    assertEquals '"{\n  \"cool\": \"thing\"\n}\n"' "$(printf '%s\n' "$input" | ./ysh --json '.a | to_json')"
    assertEquals '"{\"cool\":\"thing\"}"' "$(printf '%s\n' "$input" | ./ysh --json '.a | @json')"
    assertEquals '{"cool":"thing"}' "$(./ysh -n --json '"{\"cool\":\"thing\"}" | @jsond')"
    assertEquals '"cool: thing\n"' "$(printf '%s\n' "$input" | ./ysh --json '.a | to_yaml')"
    assertEquals '{"cool":"thing"}' "$(./ysh -n --json '"cool: thing" | @yamld')"
    assertEquals '"YSBzcGVjaWFsIHN0cmluZw=="' "$(printf '%s\n' "$input" | ./ysh --json '.text | @base64')"
    assertEquals '"a special string"' "$(./ysh -n --json '"YSBzcGVjaWFsIHN0cmluZw==" | @base64d')"
    assertEquals '"caf%C3%A9+%F0%9F%98%8A"' "$(./ysh -n --json '"café 😊" | @uri')"
    assertEquals '"café 😊"' "$(./ysh -n --json '"caf%C3%A9+%F0%9F%98%8A" | @urid')"
    assertEquals "\"with' space'\"" "$(./ysh -n --json '"with space" | @sh')"
    assertEquals '{"cool":"thing","n":3}' "$(printf '%s\n' "$input" | ./ysh --json '.json | from_json')"
    assertEquals '{"foo":"bar","list":["one","two"]}' "$(printf '%s\n' "$input" | ./ysh --json '.yaml | from_yaml')"
    assertEquals '"cool = thing\n"' "$(printf '%s\n' "$input" | ./ysh --json '.a | @props')"
    assertEquals '{"cats":"great","dogs":"cool as well","items":["one","two"]}' "$(printf '%s\n' 'data: |-' '  cats=great' '  dogs=cool as well' '  items.0=one' '  items.1=two' | ./ysh --json '.data | @propsd')"
    assertEquals '"name,type\nBobo,dog\nFifi,cat"' "$(printf '%s\n' '- name: Bobo' '  type: dog' '- name: Fifi' '  type: cat' | ./ysh --json '@csv')"
    assertEquals '[{"name":"alice","age":3,"active":true,"empty":null},{"name":"bob, jr","age":4,"active":false,"empty":null}]' "$(printf '%s\n' 'data: |-' '  name,age,active,empty' '  alice,3,true,' '  "bob, jr",4,false,""' | ./ysh --json '.data | @csvd')"
    assertEquals '"a\t2\nx\t3"' "$(./ysh -n --json '[["a", 2], ["x", 3]] | @tsv')"
    assertEquals '[{"name":"alice","age":3}]' "$(printf 'data: |-\n  name\tage\n  alice\t3\n' | ./ysh --json '.data | @tsvd')"
    assertEquals '"thing"' "$(printf '%s\n' "$input" | ./ysh --json 'eval(.pathExp)')"
    assertContains "$(printf '%s\n' "$input" | ./ysh --json 'eval(".a.cool") = "changed"')" '"cool":"changed"'
    result=$(printf '%s\n' "$input" | ./ysh --security-disable-eval 'eval(.pathExp)' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "dynamic eval is disabled"

    assertEquals '{"service":{"name":"loaded","ports":[80,443]}}' "$(./ysh -n --json "load(\"$load_yaml\")")"
    assertEquals '"plain text\nwith two lines\n"' "$(./ysh -n --json "load_str(\"$load_text\")")"
    assertEquals '"loaded secret"' "$(./ysh -n --json "load_base64(\"$load_base64\")")"
    assertEquals '{"service":{"name":"props","ports":["80","443"]}}' "$(./ysh -n --json "load_props(\"$load_props\")")"
    assertYshFails any "file operations are disabled" -n --security-disable-file-ops "load(\"$load_yaml\")"

    for query in \
        '"%%%" | @base64d' \
        '"%GG" | @urid' \
        '"{\"a\":1,}" | from_json' \
        '"a: [one" | from_yaml' \
        '"a.b=one\na=two" | from_props' \
        '"a,b\n\"unterminated" | from_csv' \
        'eval("mystery")'; do
        assertYshFails any 'Error:' -n "$query"
    done

    assertEquals '[3,5,4,1,2]' "$(./ysh -n --json --shuffle-seed 43 '[1,2,3,4,5] | shuffle')"
    assertEquals '[3,5,4,1,2]' "$(./ysh -n --json --shuffle-seed=43 '[1,2,3,4,5] | shuffle')"
    rm -f "$load_base64" "$load_props" "$load_text" "$load_yaml"
}

testExpressionFocusedCollectionOperators() {
    input=$(printf '%s\n' 'a:' '  - cat' '  - dog' '  - cow')
    assertEquals '"dog"' "$(printf '%s\n' "$input" | ./ysh --json '.a | first(. == "dog")')"
    assertEquals '"cat"' "$(printf '%s\n' "$input" | ./ysh --json '.a | first')"
    assertEquals '["dog","cow"]' "$(printf '%s\n' "$input" | ./ysh --json '.a | filter(. != "cat")')"
    assertEquals '["cow","cat"]' "$(printf '%s\n' "$input" | ./ysh --json '.a | pick([2, 0, 99])')"
    assertEquals '["dog","cow"]' "$(printf '%s\n' "$input" | ./ysh --json '.a | omit([0, 99])')"
    assertEquals '[["a","x"],["b",null]]' "$(./ysh -n --json '[["a", "b"], ["x"]] | pivot')"
    assertEquals '{"a":[1,3],"b":[2,null],"c":[null,4]}' "$(./ysh -n --json '[{"a": 1, "b": 2}, {"a": 3, "c": 4}] | pivot')"
}

testExpressionNodeMetadata() {
    input=$(printf '%s\n' 'a:' '  - cat' '  - dog')
    assertEquals '3' "$(printf '%s\n' "$input" | ./ysh --json '.a[1] | line')"
    assertEquals '1' "$(printf '%s\n' "$input" | ./ysh --json '.a[1] | key')"
    assertEquals '"!!str"' "$(printf '%s\n' "$input" | ./ysh --json '.a[1] | tag')"

    input=$(printf '%s\n' 'root: {' '  alpha: one,' '  beta: [' '    two,' '    {gamma: three}' '  ]' '}')
    assertEquals '[[2,10],[3,9],[4,5],[5,13],[2,3],[5,6]]' "$(printf '%s\n' "$input" | ./ysh --json '[.root.alpha | [line, column], .root.beta | [line, column], .root.beta[0] | [line, column], .root.beta[1].gamma | [line, column], .root.alpha | key | [line, column], .root.beta[1].gamma | key | [line, column]]')"

    input=$(printf '%s\n' '# document' 'root:' '  # alpha head' '  alpha: one # alpha line' '  beta: two' '  # beta foot' '')
    assertEquals '["document","","alpha line","alpha head","beta foot"]' "$(printf '%s\n' "$input" | ./ysh --json '[. | head_comment, .root | foot_comment, .root.alpha | line_comment, .root.alpha | key | head_comment, .root.beta | key | foot_comment]')"

    input=$(printf '%s\n' 'root: [' '  one,' '  # two head' '  two,' '  {alpha: one,' '   # beta head' '   beta: two}' ']')
    assertEquals '["","two head","","beta head"]' "$(printf '%s\n' "$input" | ./ysh --json '[.root[0] | head_comment, .root[1] | head_comment, .root[2].alpha | key | head_comment, .root[2].beta | key | head_comment]')"
}

testMultipleInputEvaluationAndMetadata() {
    first=$(mktemp "${TMPDIR:-/tmp}/ysh-first.XXXXXX")
    second=$(mktemp "${TMPDIR:-/tmp}/ysh-second.XXXXXX")
    printf '%s\n' 'answer: 1' > "$first"
    printf '%s\n' 'answer: 2' > "$second"
    expected=$(printf '["%s",0,0,1]\n["%s",1,0,2]' "$first" "$second")
    assertEquals "$expected" "$(./ysh eval --json '[filename, fileIndex, documentIndex, .answer]' "$first" "$second")"
    assertEquals "$(printf '%s\n' 'answer: 1' '---' 'answer: 2')" "$(./ysh -o yaml '.' "$first" "$second")"
    ./ysh -i '.answer = 3' "$first" "$second" >/dev/null 2>&1
    assertEquals 0 $?
    assertEquals 3 "$(./ysh '.answer' "$first")"
    assertEquals 3 "$(./ysh '.answer' "$second")"
    ./ysh ea -i '.answer = 4' "$first" "$second" >/dev/null 2>&1
    assertEquals 0 $?
    assertEquals 4 "$(./ysh '.answer' "$first")"
    assertEquals 4 "$(./ysh '.answer' "$second")"
    rm -f "$first" "$second"
}

testMultipleInputEvaluationSkipsEmptyFilesWithoutLosingMetadata() {
    empty=$(mktemp "${TMPDIR:-/tmp}/ysh-empty.XXXXXX")
    populated=$(mktemp "${TMPDIR:-/tmp}/ysh-populated.XXXXXX")
    : > "$empty"
    printf '%s\n' 'answer: 2' > "$populated"
    expected=$(printf '["%s",1,0,2]' "$populated")
    assertEquals "$expected" "$(./ysh eval --json '[filename, fileIndex, documentIndex, .answer]' "$empty" "$populated")"
    rm -f "$populated" "$empty"
}

testAllDocumentEvaluation() {
    input=$(printf '%s\n' '---' 'answer: 1' '---' 'answer: 2' '---' 'answer: 3')
    assertEquals "$(printf '%s\n' '[0,1]' '[1,2]' '[2,3]')" "$(printf '%s\n' "$input" | ./ysh --all-documents --json '[documentIndex, .answer]')"
    assertEquals "$(printf '%s\n' 'answer: 1' '---' 'answer: 2' '---' 'answer: 3')" "$(printf '%s\n' "$input" | ./ysh --all-documents -o yaml '.')"
}

testEvalAllAcrossFiles() {
    first=$(mktemp "${TMPDIR:-/tmp}/ysh-eval-all-first.XXXXXX")
    second=$(mktemp "${TMPDIR:-/tmp}/ysh-eval-all-second.XXXXXX")
    printf '%s\n' 'a: 1' > "$first"
    printf '%s\n' '---' 'b: 2' '---' 'c: 3' > "$second"
    expected=$(printf '["%s",0,0,"%s",1,0,"%s",1,1]' "$first" "$second" "$second")
    assertEquals "$expected" "$(./ysh eval-all --json '[filename, fileIndex, documentIndex]' "$first" "$second")"
    assertEquals '[{"a":1},{"b":2},{"c":3}]' "$(./ysh ea --json '[.]' "$first" "$second")"
    assertEquals "$(printf '%s\n' '{"a":1,"b":2}' '{"a":1,"c":3}')" "$(./ysh ea --json 'select(fileIndex == 0) * select(fileIndex == 1)' "$first" "$second")"
    assertEquals '{"a":1,"b":2,"c":3}' "$(./ysh ea --json '. as $document ireduce ({}; . * $document)' "$first" "$second")"
    rm -f "$first" "$second"
}

testWritableEvalAllSharesDataAcrossFiles() {
    source_file=$SHUNIT_TMPDIR/eval-all-source.yml
    target_file=$SHUNIT_TMPDIR/eval-all-target.yml
    report_file=$SHUNIT_TMPDIR/eval-all-report.jsonl
    printf '%s\n' 'release: stable' > "$source_file"
    printf '%s\n' 'channel: edge # managed here' > "$target_file"
    query='select(fileIndex == 0).release as $release | select(fileIndex == 1).channel = $release'

    ./ysh ea --check --explain=json "$query" "$source_file" "$target_file" >/dev/null 2> "$report_file"
    assertEquals 1 $?
    assertEquals 'channel: edge # managed here' "$(cat "$target_file")"
    assertContains "$(sed -n '1p' "$report_file")" '"mutations":0'
    assertContains "$(sed -n '2p' "$report_file")" '"path":".channel"'

    ./ysh ea -i "$query" "$source_file" "$target_file"
    assertEquals 0 $?
    assertEquals 'release: stable' "$(cat "$source_file")"
    assertEquals 'channel: stable # managed here' "$(cat "$target_file")"

    rm -f "$report_file" "$target_file" "$source_file"
}

testExitStatusAndEmptyStreams() {
    printf '%s\n' 'value: true' | ./ysh -e '.value' >/dev/null
    assertEquals 0 $?
    printf '%s\n' 'value: false' | ./ysh --exit-status '.value' >/dev/null
    assertEquals 1 $?
    printf '%s\n' 'value: null' | ./ysh -e '.value' >/dev/null
    assertEquals 1 $?
    printf '%s\n' 'value: true' | ./ysh -e 'empty' >/dev/null
    assertEquals 1 $?
}

testExpandedYamlSyntax() {
    assertEquals '"snowman ☃ rocket 🚀"' "$(printf '%s\n' 'unicode: "snowman \u2603 rocket \U0001F680"' | ./ysh --json '.unicode')"
    assertEquals '["one",{"name":"two","enabled":true},"three"]' "$(printf '%s\n' 'items: [' '  one,' '  {name: two, enabled: true},' '  three' ']' | ./ysh --json '.items')"
    assertEquals '"hello\nworld"' "$(printf '%s\n' 'message: |2-' '  hello' '  world' | ./ysh --json '.message')"
}

testYamlOutputRoundTrips() {
    assertEquals '"core"' "$(./ysh -o=yaml '.metadata.owner = "core"' test/expressions.yml | ./ysh --json '.metadata.owner')"
    assertEquals '"web"' "$(./ysh -o=yaml '.' test/expressions.yml | ./ysh --json '.services[2].name')"
    assertEquals '{"color":"red","size":"large","shape":"square"}' "$(./ysh -o=yaml '.' test/advanced.yml | ./ysh --json '.merged')"
    assertEquals 'tag:example.com,2026:widget' "$(./ysh -o=yaml '.' test/advanced.yml | ./ysh --tag '.types.custom')"
}

testYamlOutputSeparatesStreams() {
    assertEquals "$(printf '%s\n' 'api' '---' 'worker' '---' 'web')" "$(./ysh -o=yaml '.services[].name' test/expressions.yml)"
}

testInplaceUpdate() {
    inplace_file=$SHUNIT_TMPDIR/inplace.yml
    cp test/expressions.yml "$inplace_file"
    chmod 640 "$inplace_file"
    mode_before=$(find "$inplace_file" -prune -exec ls -ld {} \; | cut -c2-10)
    ./ysh -i '.metadata.owner = "core"' "$inplace_file"
    assertEquals 0 $?
    assertEquals '"core"' "$(./ysh --json '.metadata.owner' "$inplace_file")"
    assertEquals "$mode_before" "$(find "$inplace_file" -prune -exec ls -ld {} \; | cut -c2-10)"
    rm -f "$inplace_file"
}

testInplaceFailureIsAtomic() {
    inplace_file=$SHUNIT_TMPDIR/inplace-atomic.yml
    backup_file=$SHUNIT_TMPDIR/inplace-atomic-backup.yml
    link_file=$SHUNIT_TMPDIR/inplace-atomic-link.yml
    printf '%s\n' 'service:' '  name: api' > "$inplace_file"
    cp "$inplace_file" "$backup_file"

    ./ysh -i '.service.name = ' "$inplace_file" >/dev/null 2>&1
    assertNotEquals 0 $?
    cmp -s "$backup_file" "$inplace_file"
    assertEquals 0 $?

    ln -s "$(basename "$inplace_file")" "$link_file"
    assertYshFails 2 'refuses symbolic links' -i '.service.name = "worker"' "$link_file"
    cmp -s "$backup_file" "$inplace_file"
    assertEquals 0 $?

    assertNoStagingLeft "$(dirname "$inplace_file")"
    rm -f "$link_file" "$backup_file" "$inplace_file"
}

assertNoStagingLeft() {
    assertEquals "edit staging directories must be removed" "" "$(find "$1" -name '.ysh-*')"
}

testInplaceTransactionAcrossDirectories() {
    tree=$SHUNIT_TMPDIR/inplace-tree
    mkdir -p "$tree/a" "$tree/b c"
    # The same basename in several directories, a dotfile, and interleaved
    # directory order must each keep their own snapshot and candidate.
    for tree_file in a/app.yml "b c/app.yml" a/.hidden.yml "b c/-dash.yml"; do
        printf 'path: %s # keep\nport: 1\n' "$tree_file" > "$tree/$tree_file"
    done
    chmod 640 "$tree/a/.hidden.yml"

    ./ysh -i '.port = 2' "$tree/a/app.yml" "$tree/b c/app.yml" "$tree/a/.hidden.yml" "$tree/b c/-dash.yml"
    assertEquals 0 $?
    for tree_file in a/app.yml "b c/app.yml" a/.hidden.yml "b c/-dash.yml"; do
        assertEquals "path: $tree_file # keep
port: 2" "$(cat "$tree/$tree_file")"
    done
    assertEquals "$tree/a/.hidden.yml" "$(find "$tree/a/.hidden.yml" -perm 640)"
    assertNoStagingLeft "$tree"

    if [ "$(id -u)" -ne 0 ]; then
        chmod 440 "$tree/a/.hidden.yml"
        assertYshFails 1 'could not stage candidate' -i '.port = 3' "$tree/a/app.yml" "$tree/a/.hidden.yml"
        assertContains "$(cat "$tree/a/app.yml")" 'port: 2'
        assertNoStagingLeft "$tree"
    fi
    rm -rf "$tree"
}

testDeleteManyEntriesInOneQuery() {
    delete_file=$SHUNIT_TMPDIR/delete-many.yml
    printf '%s\n' 'items:' '  - 1 # one' '  # about two' '  - 2' '  - 3' '  - 4' 'map:' '  a: 1' '  b: 2' '  c: 3' > "$delete_file"
    assertEquals '{"items":[1,3],"map":{"b":2}}' "$(./ysh --json 'del(.items[1], .items[3], .map.a, .map.c)' "$delete_file")"
    assertEquals '{"items":[2,4],"map":{"a":1,"b":2,"c":3}}' "$(./ysh --json 'del(.items[2], .items[0])' "$delete_file")"
    ./ysh -i --preserve-only 'del(.items[1], .items[3], .map.a)' "$delete_file"
    assertEquals 0 $?
    assertEquals 'items:
  - 1 # one
  - 3
map:
  b: 2
  c: 3' "$(cat "$delete_file")"
    rm -f "$delete_file"
}

testCommonLinesMatchFullParser() {
    assertEquals '{"name":"café","città":"naïve","crlf":"yes"}' "$(printf 'name: café\ncittà: naïve # ☕\ncrlf: "yes"\r\n' | ./ysh --json .)"
    assertEquals '{"a":[],"b":["-f",1.5,null,"two w","q","s",true],"c":{"x":1,"y":"z z","e":""}}' "$(printf '%s\n' 'a: [ ]' "b: [-f, 1.5, ~, two w , \"q\",'s',true]" 'c: {x: 1, y:  z z, e: ""}' | ./ysh --json .)"
    assertEquals '[[null],-1,[1]]' "$(printf '%s\n' '- -' '- -1' '- - 1' | ./ysh --json .)"
    assertEquals '{"a":"x y","b":"it'"'"'s","u":"http://h:80/p#f","v":"${X}/${{ a == '"'"'b'"'"' }}","l":["a, b","c"],"m":{"k":1},"app.io/n":"q","q r":[]}' \
        "$(printf '%s\n' 'a: x # c' '  y' "b: it's" 'u: http://h:80/p#f' "v: \${X}/\${{ a == 'b' }}" 'l: ["a, b", c]' 'm: {k: 1}' "app.io/n: 'q' # d" '"q r": []' | ./ysh --json .)"
    assertEquals 'line one
  two
three' "$(printf '%s\n' '- k: |-' '    line one' '      two' '    three' '- z' | ./ysh '.[0].k')"
}

testInplaceTransactionAcrossFiles() {
    first_file=$SHUNIT_TMPDIR/inplace-transaction-first.yml
    second_file=$SHUNIT_TMPDIR/inplace-transaction-second.yml
    spaced_file="$SHUNIT_TMPDIR/inplace transaction spaced.yml"
    invalid_file=$SHUNIT_TMPDIR/inplace-transaction-invalid.yml
    explain_file=$SHUNIT_TMPDIR/inplace-transaction-explain.jsonl
    printf '%s\n' 'name: first # keep one' > "$first_file"
    printf '%s\n' 'name: second # keep two' > "$second_file"
    printf '%s\n' 'name: spaced # keep three' > "$spaced_file"

    ./ysh -i --explain=json '.name = "ready"' "$first_file" "$second_file" "$spaced_file" 2> "$explain_file"
    assertEquals 0 $?
    assertEquals 'name: ready # keep one' "$(cat "$first_file")"
    assertEquals 'name: ready # keep two' "$(cat "$second_file")"
    assertEquals 'name: ready # keep three' "$(cat "$spaced_file")"
    assertEquals 3 "$(wc -l < "$explain_file" | tr -d ' ')"
    assertContains "$(sed -n '1p' "$explain_file")" '"presentation":"preserved"'
    assertContains "$(sed -n '1p' "$explain_file")" '"source_edits":1'
    assertContains "$(sed -n '2p' "$explain_file")" '"path":".name"'
    assertNotContains "$(cat "$explain_file")" '"ready"'
    if command -v jq >/dev/null 2>&1; then
        jq -e 'has("input") and has("changes") and (.changes[0].path == ".name")' "$explain_file" >/dev/null
        assertEquals 0 $?
    fi

    printf '%s\n' 'name: unchanged' > "$first_file"
    printf '%s\n' 'broken: [one' > "$invalid_file"
    ./ysh -i --explain=json '.name = "should-not-land"' "$first_file" "$invalid_file" >/dev/null 2> "$explain_file"
    assertNotEquals 0 $?
    assertEquals 'name: unchanged' "$(cat "$first_file")"
    assertNotContains "$(cat "$explain_file")" '"input"'

    ./ysh -i '.name = "duplicate"' "$first_file" "$first_file" >/dev/null 2>&1
    assertEquals 2 $?
    assertEquals 'name: unchanged' "$(cat "$first_file")"

    assertNoStagingLeft "$(dirname "$first_file")"
    rm -f "$explain_file" "$invalid_file" "$spaced_file" "$second_file" "$first_file"
}

testInplaceTransactionHandlesEmptyFilesAndSkipsNoOps() {
    empty_file=$SHUNIT_TMPDIR/inplace-empty.yml
    unchanged_file=$SHUNIT_TMPDIR/inplace-unchanged.yml
    state_file=$SHUNIT_TMPDIR/inplace-noop-state
    : > "$empty_file"
    printf '%s\n' 'name: ready' > "$unchanged_file"
    real_mv=$(command -v mv)
    real_awk=$(command -v awk)

    PATH="$(pwd)/test/fault-bin:$PATH" YSH_REAL_AWK=$real_awk YSH_REAL_MV=$real_mv YSH_FAIL_MV_AT=1 YSH_MV_STATE=$state_file \
        ./ysh -i '.name = "ready"' "$empty_file" "$unchanged_file" >/dev/null 2>&1
    assertEquals 0 $?
    assertFalse "no-op transaction must not replace a file" "[ -e \"$state_file\" ]"
    assertEquals 0 "$(wc -c < "$empty_file" | tr -d ' ')"
    assertEquals 'name: ready' "$(cat "$unchanged_file")"

    rm -f "$state_file" "$unchanged_file" "$empty_file"
}

testCheckPreflightsRepositoryChanges() {
    first_file=$SHUNIT_TMPDIR/check-first.yml
    second_file=$SHUNIT_TMPDIR/check-second.yml
    invalid_file=$SHUNIT_TMPDIR/check-invalid.yml
    report_file=$SHUNIT_TMPDIR/check-report.jsonl
    printf '%s\n' 'name: ready' > "$first_file"
    printf '%s\n' 'name: waiting' > "$second_file"
    printf '%s\n' 'broken: [one' > "$invalid_file"

    result=$(./ysh --check '.name = "ready"' "$first_file" 2>&1)
    assertEquals 0 $?
    assertContains "$result" 'Check: no changes'

    result=$(./ysh --check '.name = "ready"' "$first_file" "$second_file" 2>&1)
    assertEquals 1 $?
    assertContains "$result" "Check: would change $second_file"
    assertContains "$result" '1 file(s) would change; no files written'
    assertEquals 'name: ready' "$(cat "$first_file")"
    assertEquals 'name: waiting' "$(cat "$second_file")"

    ./ysh --check --explain=json '.name = "ready"' "$first_file" "$second_file" >/dev/null 2> "$report_file"
    assertEquals 1 $?
    assertEquals 2 "$(wc -l < "$report_file" | tr -d ' ')"
    assertNotContains "$(cat "$report_file")" 'Check:'
    assertContains "$(sed -n '2p' "$report_file")" '"path":".name"'

    ./ysh --check '.name = "ready"' "$first_file" "$invalid_file" >/dev/null 2> "$report_file"
    assertEquals 2 $?
    assertContains "$(cat "$report_file")" 'transaction aborted before writing any files'
    assertEquals 'name: ready' "$(cat "$first_file")"

    ./ysh --check '.[' "$first_file" >/dev/null 2> "$report_file"
    assertEquals 2 $?

    rm -f "$report_file" "$invalid_file" "$second_file" "$first_file"
}

testDiffPreviewsExactRepositoryTransaction() {
    # Run relative-path diff checks from a temp workdir so a/ b/ diff header
    # prefixes are verified without creating files inside the tracked test/ dir.
    ysh_bin=$(pwd)/ysh
    diff_workdir=$SHUNIT_TMPDIR/diff-relative
    mkdir -p "$diff_workdir/sub"
    first_file=sub/diff-first.yml
    second_file=sub/diff-second.yml
    invalid_file=sub/diff-invalid.yml
    diff_file=$SHUNIT_TMPDIR/diff-output
    report_file=$SHUNIT_TMPDIR/diff-report
    printf '%s\n' 'name: ready # keep one' > "$diff_workdir/$first_file"
    printf '%s\n' 'name: waiting # keep two' 'tail: kept' > "$diff_workdir/$second_file"
    printf '%s\n' 'broken: [one' > "$diff_workdir/$invalid_file"

    (cd "$diff_workdir" && "$ysh_bin" --diff '.name = "ready"' "$first_file") > "$diff_file" 2> "$report_file"
    assertEquals 0 $?
    assertEquals 0 "$(wc -c < "$diff_file" | tr -d ' ')"

    (cd "$diff_workdir" && "$ysh_bin" --diff '.name = "temporary" | .name = "ready"' "$first_file") > "$diff_file" 2> "$report_file"
    assertEquals 0 $?
    assertEquals 0 "$(wc -c < "$diff_file" | tr -d ' ')"

    (cd "$diff_workdir" && "$ysh_bin" --diff --explain=json '.name = "temporary" | .name = "ready"' "$first_file") > "$diff_file" 2> "$report_file"
    assertEquals 0 $?
    assertContains "$(cat "$report_file")" '"changed":false'

    (cd "$diff_workdir" && "$ysh_bin" --diff '.name = "ready"' "$first_file" "$second_file") > "$diff_file" 2> "$report_file"
    assertEquals 1 $?
    result=$(cat "$diff_file")
    assertContains "$result" "a/$second_file"
    assertContains "$result" "b/$second_file"
    printf '%s\n' "$result" | grep -F -- '-name: waiting # keep two' >/dev/null
    assertEquals 0 $?
    printf '%s\n' "$result" | grep -F -- '+name: ready # keep two' >/dev/null
    assertEquals 0 $?
    assertContains "$result" ' tail: kept'
    assertNotContains "$result" "$first_file"
    assertEquals 'name: waiting # keep two' "$(sed -n '1p' "$diff_workdir/$second_file")"

    (cd "$diff_workdir" && "$ysh_bin" --diff --explain=json '.name = "ready"' "$first_file" "$second_file") > "$diff_file" 2> "$report_file"
    assertEquals 1 $?
    assertEquals 2 "$(wc -l < "$report_file" | tr -d ' ')"
    assertContains "$(sed -n '1p' "$report_file")" '"changed":false'
    assertContains "$(sed -n '2p' "$report_file")" '"changed":true'
    assertContains "$(sed -n '2p' "$report_file")" '"presentation":"preserved"'
    assertContains "$(sed -n '2p' "$report_file")" '"path":".name"'

    (cd "$diff_workdir" && "$ysh_bin" --diff '.name = "ready"' "$first_file" "$invalid_file") > "$diff_file" 2> "$report_file"
    assertEquals 2 $?
    assertEquals 0 "$(wc -c < "$diff_file" | tr -d ' ')"
    assertContains "$(cat "$report_file")" 'transaction aborted before writing any files'

    # Absolute inputs print bare "--- /path" headers, without a/ b/ prefixes.
    absolute_file=$SHUNIT_TMPDIR/diff-absolute.yml
    printf '%s\n' 'name: waiting # keep abs' > "$absolute_file"
    ./ysh --diff '.name = "ready"' "$absolute_file" > "$diff_file" 2> "$report_file"
    assertEquals 1 $?
    result=$(cat "$diff_file")
    grep -F -- "--- $absolute_file" "$diff_file" >/dev/null
    assertEquals "absolute diff input must use an unprefixed --- header" 0 $?
    grep -F -- "+++ $absolute_file" "$diff_file" >/dev/null
    assertEquals "absolute diff input must use an unprefixed +++ header" 0 $?
    assertNotContains "$result" "a/$absolute_file"
    assertNotContains "$result" "b/$absolute_file"

    (cd "$diff_workdir" && "$ysh_bin" --diff -i '.name = "ready"' "$first_file") >/dev/null 2>&1
    assertEquals 2 $?
    (cd "$diff_workdir" && "$ysh_bin" --diff -e '.name = "ready"' "$first_file") >/dev/null 2>&1
    assertEquals 2 $?

    rm -rf "$diff_workdir" "$report_file" "$diff_file" "$absolute_file"
}

testDiffReportsMissingFinalNewline() {
    diff_input=$SHUNIT_TMPDIR/diff-newline.yml
    diff_output=$SHUNIT_TMPDIR/diff-newline.out
    printf '%s' 'name: old' > "$diff_input"

    ./ysh --diff '.name = "new"' "$diff_input" > "$diff_output"
    assertEquals 1 $?
    grep -F -- '-name: old' "$diff_output" >/dev/null
    assertEquals 0 $?
    grep -F -- '+name: new' "$diff_output" >/dev/null
    assertEquals 0 $?
    grep -F -- '\ No newline at end of file' "$diff_output" >/dev/null
    assertEquals 0 $?
    assertEquals 9 "$(wc -c < "$diff_input" | tr -d ' ')"

    ./ysh --diff '.name = "temporary" | .name = "old"' "$diff_input" > "$diff_output"
    assertEquals 1 $?
    grep -F -- '-name: old' "$diff_output" >/dev/null
    assertEquals 0 $?
    grep -F -- '+name: old' "$diff_output" >/dev/null
    assertEquals 0 $?
    grep -F -- '\ No newline at end of file' "$diff_output" >/dev/null
    assertEquals 0 $?

    rm -f "$diff_output" "$diff_input"
}

testDiffSeparatesDistantHunks() {
    diff_input=$SHUNIT_TMPDIR/diff-hunks.yml
    diff_output=$SHUNIT_TMPDIR/diff-hunks.out
    printf '%s\n' 'a: old' 'b: keep' 'c: keep' 'd: keep' 'e: keep' 'f: keep' 'g: keep' 'h: keep' 'i: keep' 'j: old' > "$diff_input"

    ./ysh --diff '.a = "new" | .j = "new"' "$diff_input" > "$diff_output"
    assertEquals 1 $?
    assertEquals 2 "$(grep -c '^@@' "$diff_output")"
    grep -F -- '-a: old' "$diff_output" >/dev/null
    assertEquals 0 $?
    grep -F -- '+j: new' "$diff_output" >/dev/null
    assertEquals 0 $?
    assertEquals 'a: old' "$(sed -n '1p' "$diff_input")"
    assertEquals 'j: old' "$(sed -n '10p' "$diff_input")"

    rm -f "$diff_output" "$diff_input"
}

testPreserveOnlyRefusesRegeneration() {
    preserve_file=$SHUNIT_TMPDIR/preserve-only.yml
    preserve_backup=$SHUNIT_TMPDIR/preserve-only-backup.yml
    preserve_output=$SHUNIT_TMPDIR/preserve-only-output
    preserve_error=$SHUNIT_TMPDIR/preserve-only-error
    alias_file=$SHUNIT_TMPDIR/preserve-only-alias.yml
    flow_file=$SHUNIT_TMPDIR/preserve-only-flow.yml
    printf '%s\n' 'service:' '  name: api # keep' '  labels:' '    tier: web' 'items: # keep order' '  - one' 'tail: kept' > "$preserve_file"
    cp "$preserve_file" "$preserve_backup"

    ./ysh --preserve-only -i '.service.labels style = "flow"' "$preserve_file" > "$preserve_output" 2> "$preserve_error"
    assertEquals 2 $?
    assertContains "$(cat "$preserve_error")" 'preserve-only edit would regenerate YAML presentation'
    cmp -s "$preserve_backup" "$preserve_file"
    assertEquals 0 $?

    ./ysh --preserve-only --check '.service.labels style = "flow"' "$preserve_file" >/dev/null 2> "$preserve_error"
    assertEquals 2 $?
    ./ysh --preserve-only --diff '.service.labels style = "flow"' "$preserve_file" > "$preserve_output" 2> "$preserve_error"
    assertEquals 2 $?
    assertEquals 0 "$(wc -c < "$preserve_output" | tr -d ' ')"

    ./ysh --preserve-only -i '.service += {region: "west"} | .items += ["two"]' "$preserve_file"
    assertEquals 0 $?
    result=$(cat "$preserve_file")
    assertContains "$result" 'name: api # keep'
    assertContains "$result" 'region: west'
    assertContains "$result" '  - two'
    assertContains "$result" 'tail: kept'

    printf '%s\n' 'defaults: &defaults' '  retries: 3' 'service:' '  inherited: *defaults' > "$alias_file"
    ./ysh --preserve-only --diff '.service += {region: "west"}' "$alias_file" > "$preserve_output" 2> "$preserve_error"
    assertEquals 2 $?
    assertContains "$(cat "$preserve_error")" 'preserve-only edit would regenerate YAML presentation'
    assertContains "$(cat "$alias_file")" 'inherited: *defaults'

    printf '%s\n' 'meta: {enabled: false}' 'items: [{name: one, score: 4}]' 'tail: kept' > "$flow_file"
    ./ysh --preserve-only --diff '.meta.checked = true | .items |= map(.score += 1)' "$flow_file" > "$preserve_output" 2> "$preserve_error"
    assertEquals 1 $?
    assertEquals 0 "$(wc -c < "$preserve_error" | tr -d ' ')"
    assertContains "$(cat "$preserve_output")" '+meta: {enabled: false, checked: true}'
    assertContains "$(cat "$preserve_output")" '+items: [{name: one, score: 5}]'
    ./ysh --preserve-only -i '.meta.checked = true | .items |= map(.score += 1)' "$flow_file"
    assertEquals 0 $?
    assertEquals '{"enabled":false,"checked":true}' "$(./ysh --json '.meta' "$flow_file")"
    assertEquals '[{"name":"one","score":5}]' "$(./ysh --json '.items' "$flow_file")"
    assertEquals kept "$(./ysh '.tail' "$flow_file")"

    ./ysh --preserve-only '.service.name = "worker"' "$preserve_file" >/dev/null 2>&1
    assertEquals 2 $?

    rm -f "$flow_file" "$alias_file" "$preserve_error" "$preserve_output" "$preserve_backup" "$preserve_file"
}

testInplaceTransactionRollsBackCommitFailure() {
    first_file=$SHUNIT_TMPDIR/inplace-rollback-first.yml
    second_file=$SHUNIT_TMPDIR/inplace-rollback-second.yml
    state_file=$SHUNIT_TMPDIR/inplace-rollback-state
    report_file=$SHUNIT_TMPDIR/inplace-rollback-report
    printf '%s\n' 'name: first' > "$first_file"
    printf '%s\n' 'name: second' > "$second_file"
    real_mv=$(command -v mv)
    real_awk=$(command -v awk)

    PATH="$(pwd)/test/fault-bin:$PATH" YSH_REAL_AWK=$real_awk YSH_REAL_MV=$real_mv YSH_FAIL_MV_AT=2 YSH_MV_STATE=$state_file \
        ./ysh -i --explain=json '.name = "changed"' "$first_file" "$second_file" >/dev/null 2> "$report_file"
    assertNotEquals 0 $?
    assertEquals 'name: first' "$(cat "$first_file")"
    assertEquals 'name: second' "$(cat "$second_file")"
    assertNotContains "$(cat "$report_file")" '"input"'

    rm -f "$report_file" "$state_file" "$second_file" "$first_file"
}

testInplaceTransactionRefusesEvaluationDrift() {
    target_file=$SHUNIT_TMPDIR/inplace-evaluation-drift.yml
    report_file=$SHUNIT_TMPDIR/inplace-evaluation-drift-report
    printf '%s\n' 'name: original' > "$target_file"
    real_awk=$(command -v awk)

    PATH="$(pwd)/test/fault-bin:$PATH" YSH_REAL_AWK=$real_awk \
        YSH_AWK_MUTATE_FILE=$target_file YSH_AWK_MUTATE_CONTENT='name: external' \
        ./ysh -i '.name = "candidate"' "$target_file" >/dev/null 2> "$report_file"
    assertNotEquals 0 $?
    assertEquals 'name: external' "$(cat "$target_file")"
    assertContains "$(cat "$report_file")" 'input changed during evaluation'
    assertContains "$(cat "$report_file")" 'no files written'

    assertNoStagingLeft "$(dirname "$target_file")"
    rm -f "$report_file" "$target_file"
}

testInplaceTransactionRefusesCommitDriftAndRollsBack() {
    first_file=$SHUNIT_TMPDIR/inplace-commit-drift-first.yml
    second_file=$SHUNIT_TMPDIR/inplace-commit-drift-second.yml
    state_file=$SHUNIT_TMPDIR/inplace-commit-drift-state
    report_file=$SHUNIT_TMPDIR/inplace-commit-drift-report
    printf '%s\n' 'name: first' > "$first_file"
    printf '%s\n' 'name: second' > "$second_file"
    real_mv=$(command -v mv)
    real_awk=$(command -v awk)

    PATH="$(pwd)/test/fault-bin:$PATH" YSH_REAL_AWK=$real_awk YSH_REAL_MV=$real_mv YSH_MV_STATE=$state_file \
        YSH_MUTATE_AFTER_MV_AT=1 YSH_MUTATE_FILE=$second_file YSH_MUTATE_CONTENT='name: external' \
        ./ysh -i '.name = "candidate"' "$first_file" "$second_file" >/dev/null 2> "$report_file"
    assertNotEquals 0 $?
    assertEquals 'name: first' "$(cat "$first_file")"
    assertEquals 'name: external' "$(cat "$second_file")"
    assertContains "$(cat "$report_file")" 'changed before replacement'

    rm -f "$report_file" "$state_file" "$second_file" "$first_file"
}

testInplaceTransactionKeepsLogicalFilenamesAndRejectsAliases() {
    target_file=$SHUNIT_TMPDIR/inplace-logical-file.yml
    # SHUNIT_TMPDIR always ends in /tmp, so this dotted path names the same
    # file as $target_file through a different spelling.
    alias_file=$SHUNIT_TMPDIR/../tmp/inplace-logical-file.yml
    printf '%s\n' 'name: original' > "$target_file"

    ./ysh -i '.source = filename' "$target_file"
    assertEquals 0 $?
    assertEquals "$target_file" "$(./ysh '.source' "$target_file")"

    assertYshFails 2 'same input more than once' -i '.name = "duplicate"' "$target_file" "$alias_file"
    assertEquals original "$(./ysh '.name' "$target_file")"

    rm -f "$target_file"
}

testInplaceTransactionRejectsNewlineFilenames() {
    target_file=$(printf '%s/inplace-newline\ncontinued.yml' "$SHUNIT_TMPDIR")
    printf '%s\n' 'name: original' > "$target_file"

    assertYshFails 2 'does not support newlines in filenames' -i '.name = "candidate"' "$target_file"
    assertEquals 'name: original' "$(cat "$target_file")"

    rm -f "$target_file"
}

testInplaceTransformsAllDocuments() {
    inplace_file=$SHUNIT_TMPDIR/inplace-multi.yml
    cp test/test.yml "$inplace_file"
    ./ysh -i '.key = "changed"' "$inplace_file"
    assertEquals 0 $?
    assertEquals 'changed' "$(./ysh -d 0 '.key' "$inplace_file")"
    assertEquals 'changed' "$(./ysh -d 1 '.key' "$inplace_file")"
    assertEquals 'changed' "$(./ysh -d 2 '.key' "$inplace_file")"
    rm -f "$inplace_file"
}

testInplacePreservesScalarPresentation() {
    inplace_file=$SHUNIT_TMPDIR/inplace-presentation.yml
    printf '%s\n' '# deployment settings' 'service:' '  name: api      # public name' '  label: "API service"' '  owner: '\''platform team'\''' '  enabled: true' > "$inplace_file"
    ./ysh -i '.service.name = "worker" | .service.label = "Worker service" | .service.owner = "core team" | .service.enabled = false' "$inplace_file"
    assertEquals 0 $?
    result=$(cat "$inplace_file")
    assertContains "$result" '# deployment settings'
    assertContains "$result" 'name: worker      # public name'
    assertContains "$result" 'label: "Worker service"'
    assertContains "$result" "owner: 'core team'"
    assertContains "$result" 'enabled: false'
    rm -f "$inplace_file"
}

testInplaceEditsPresentationMetadata() {
    inplace_file=$SHUNIT_TMPDIR/inplace-metadata.yml
    printf '%s\n' 'service:' '  name: api # old comment' '  labels:' '    tier: web' > "$inplace_file"
    ./ysh -i '.service.name line_comment = "release managed" | .service.name style = "double"' "$inplace_file"
    assertEquals 0 $?
    assertContains "$(cat "$inplace_file")" 'name: "api" # release managed'

    ./ysh -i '.service.labels style = "flow"' "$inplace_file"
    assertEquals 0 $?
    assertContains "$(cat "$inplace_file")" 'labels: {tier: web}'

    printf '%s\n' 'before: x' 'a: value' 'items:' '  - one' '  - two' 'after: z' > "$inplace_file"
    ./ysh --preserve-only -i \
        '.a head_comment = "value head" | (.a | key) head_comment = "key head" | .a foot_comment = "value foot" | .items[0] head_comment = "item head"' \
        "$inplace_file"
    assertEquals 0 $?
    result=$(cat "$inplace_file")
    assertContains "$result" '# key head'
    assertContains "$result" '# value head'
    assertContains "$result" '# value foot'
    assertContains "$result" '  # item head'

    printf '%s\n' 'before: x' '# old key' 'a: value' '# old key foot' '' 'items:' '  # old item head' '  - one' '  # old item foot' '' '  - two' > "$inplace_file"
    ./ysh --preserve-only -i \
        '(.a | key) head_comment = "changed key" | (.a | key) foot_comment = "" | .items[0] head_comment = "changed item" | .items[0] foot_comment = ""' \
        "$inplace_file"
    assertEquals 0 $?
    result=$(cat "$inplace_file")
    assertContains "$result" '# changed key'
    assertContains "$result" '  # changed item'
    assertNotContains "$result" '# old key'
    assertNotContains "$result" '# old item'
    rm -f "$inplace_file"
}

testInplacePreservesStructuralPresentation() {
    inplace_file=$SHUNIT_TMPDIR/inplace-structure.yml
    printf '%s\n' '# deployment settings' 'service:' '  name: api      # public name' '  port: 8080     # remove this' '' '# worker stays documented' 'workers:' '  - first' '  - second' 'footer: kept    # untouched' > "$inplace_file"
    ./ysh -i 'del(.service.port) | del(.workers[0]) | .service.protocol = "http" | .region = "west"' "$inplace_file"
    assertEquals 0 $?
    result=$(cat "$inplace_file")
    assertContains "$result" '# deployment settings'
    assertContains "$result" 'name: api      # public name'
    assertNotContains "$result" 'port: 8080'
    assertContains "$result" '# worker stays documented'
    assertNotContains "$result" '  - first'
    assertContains "$result" '  - second'
    assertContains "$result" '  protocol: http'
    assertContains "$result" 'footer: kept    # untouched'
    assertContains "$result" 'region: west'
    rm -f "$inplace_file"
}

testInplacePreservesReorderedSequenceComments() {
    inplace_file=$SHUNIT_TMPDIR/inplace-reorder.yml
    printf '%s\n' '# queue order' 'workers: # keep the header' '  # first worker' '  - first' '  # second worker' '  - second' 'footer: kept' > "$inplace_file"
    ./ysh -i '.workers |= reverse' "$inplace_file"
    assertEquals 0 $?
    expected=$(printf '%s\n' '# queue order' 'workers: # keep the header' '  # second worker' '  - second' '  # first worker' '  - first' 'footer: kept')
    assertEquals "$expected" "$(cat "$inplace_file")"
    rm -f "$inplace_file"
}

testInplacePreservesSortedSequenceBlocks() {
    inplace_file=$SHUNIT_TMPDIR/inplace-sort.yml
    printf '%s\n' 'services:' '  # slow path' '  - name: worker' '    port: 9000' '  # fast path' '  - name: api' '    port: 80' 'tail: kept' > "$inplace_file"
    ./ysh -i '.services |= sort_by(.port)' "$inplace_file"
    assertEquals 0 $?
    expected=$(printf '%s\n' 'services:' '  # fast path' '  - name: api' '    port: 80' '  # slow path' '  - name: worker' '    port: 9000' 'tail: kept')
    assertEquals "$expected" "$(cat "$inplace_file")"
    rm -f "$inplace_file"
}

testInplacePreservesIndentlessSequenceMaps() {
    inplace_file=$SHUNIT_TMPDIR/inplace-indentless.yml
    printf '%s\n' 'meta:' '  enabled: false' 'items:' '- name: first' '  score: 4' '- name: second' '  score: 8' 'tail: kept' > "$inplace_file"

    ./ysh --preserve-only -i '.meta.checked = true | .items |= map(.score += 1)' "$inplace_file"
    assertEquals 0 $?
    expected=$(printf '%s\n' 'meta:' '  enabled: false' '  checked: true' 'items:' '- name: first' '  score: 5' '- name: second' '  score: 9' 'tail: kept')
    assertEquals "$expected" "$(cat "$inplace_file")"

    ./ysh --preserve-only -i '.items += [{name: "third", score: 12}]' "$inplace_file"
    assertEquals 0 $?
    assertEquals 1 "$(grep -c 'name: first' "$inplace_file")"
    assertEquals 1 "$(grep -c 'name: second' "$inplace_file")"
    assertEquals 3 "$(./ysh '.items | length' "$inplace_file")"
    assertEquals third "$(./ysh '.items[2].name' "$inplace_file")"
    assertEquals 'tail: kept' "$(tail -1 "$inplace_file")"

    rm -f "$inplace_file"
}

testInplacePreservesRichYamlPresentation() {
    inplace_file=$SHUNIT_TMPDIR/inplace-rich.yml
    cp test/presentation.yml "$inplace_file"
    ./ysh -i 'del(.service.obsolete) | .items[0] = "uno" | .items |= reverse | .service.name = "worker" | .service.region = "west"' "$inplace_file"

    expected=$(printf '%s\n' '%YAML 1.2' '%TAG !e! tag:example.com,2026:' '---' '# deployment' 'defaults: &defaults {retries: 3, mode: safe} # flow stays' 'service: !e!app' '  name: "worker"       # public name' "  owner: 'platform team'" '  notes: |-' '    keep this' '    exactly' '  inherited: *defaults' '  region: west' 'items: # order' '  # second item' "  - !e!item 'two'" '  # first item' '  - &first "uno"' 'footer: kept # tail')
    assertEquals "$expected" "$(cat "$inplace_file")"
    rm -f "$inplace_file"
}

testInplaceCompilesOwnedMultilineSourceEdits() {
    inplace_file=$SHUNIT_TMPDIR/inplace-owned-spans.yml
    expected_file=$SHUNIT_TMPDIR/inplace-owned-spans-expected.yml
    diff_file=$SHUNIT_TMPDIR/inplace-owned-spans-diff
    printf '%s\n' \
        'meta: {' \
        '  enabled: false,' \
        '  labels: [one, two]' \
        '} # flow tail' \
        'title: "old' \
        '  value" # quoted tail' \
        'note: |- # block tail' \
        '  old line' \
        '  second' \
        'after: kept' > "$inplace_file"
    printf '%s\n' \
        'meta: {enabled: true, labels: [one, two, three]} # flow tail' \
        'title: "new value" # quoted tail' \
        'note: |- # block tail' \
        '  new line' \
        '  second new' \
        'after: kept' > "$expected_file"

    ./ysh --preserve-only --diff \
        '.meta.enabled = true | .meta.labels += ["three"] | .note = "new line\nsecond new" | .title = "new value"' \
        "$inplace_file" > "$diff_file"
    assertEquals 1 $?
    assertContains "$(cat "$diff_file")" '+meta: {enabled: true, labels: [one, two, three]} # flow tail'
    assertContains "$(cat "$diff_file")" '+  new line'
    assertContains "$(cat "$diff_file")" '+title: "new value" # quoted tail'
    assertContains "$(cat "$inplace_file")" 'enabled: false'

    ./ysh --preserve-only -i \
        '.meta.enabled = true | .meta.labels += ["three"] | .note = "new line\nsecond new" | .title = "new value"' \
        "$inplace_file"
    assertEquals 0 $?
    assertEquals "$(cat "$expected_file")" "$(cat "$inplace_file")"
    assertEquals kept "$(./ysh '.after' "$inplace_file")"

    commented_flow=$SHUNIT_TMPDIR/inplace-commented-flow.yml
    commented_backup=$SHUNIT_TMPDIR/inplace-commented-flow-backup.yml
    printf '%s\n' 'meta: {' '  # attached inside flow' '  enabled: false' '}' 'after: kept' > "$commented_flow"
    cp "$commented_flow" "$commented_backup"
    ./ysh --preserve-only --diff '.meta.enabled = true' "$commented_flow" > "$diff_file" 2>/dev/null
    assertEquals 2 $?
    assertEquals 0 "$(wc -c < "$diff_file" | tr -d ' ')"
    cmp -s "$commented_backup" "$commented_flow"
    assertEquals 0 $?

    rm -f "$commented_backup" "$commented_flow" "$diff_file" "$expected_file" "$inplace_file"
}

testInplaceMovesAndDeletesOwnedRecordSpans() {
    inplace_file=$SHUNIT_TMPDIR/inplace-record-spans.yml
    expected_file=$SHUNIT_TMPDIR/inplace-record-spans-expected.yml
    printf '%s\n' \
        'settings: # header' \
        '  # zed setting' \
        '  z: 1' \
        '  # alpha setting' \
        '  a:' \
        '    nested: yes' \
        'items:' \
        '  # first record' \
        '  - name: one' \
        '    score: 1' \
        '  # second record' \
        '  - name: two' \
        '    score: 2' \
        'tail: kept' > "$inplace_file"
    printf '%s\n' \
        'settings: # header' \
        '  # alpha setting' \
        '  a:' \
        '    nested: yes' \
        '  # zed setting' \
        '  z: 1' \
        'items:' \
        '  # second record' \
        '  - name: two' \
        '    score: 2' \
        'tail: kept' > "$expected_file"

    ./ysh --preserve-only -i '.settings = sort_keys(.settings) | del(.items[0])' "$inplace_file"
    assertEquals 0 $?
    assertEquals "$(cat "$expected_file")" "$(cat "$inplace_file")"

    rm -f "$expected_file" "$inplace_file"
}

testInplacePreservesAliasAndMergeSourceOwnership() {
    inplace_file=$SHUNIT_TMPDIR/inplace-shared-source.yml
    printf '%s\n' \
        'defaults: &defaults {retries: 3, mode: safe} # source owner' \
        'service:' \
        '  <<: *defaults # merge stays' \
        '  inherited: *defaults # alias stays' \
        'tail: kept' > "$inplace_file"

    ./ysh --preserve-only -i '.service.inherited.retries = 5 | .service.mode = "strict"' "$inplace_file"
    assertEquals 0 $?
    result=$(cat "$inplace_file")
    assertContains "$result" 'defaults: &defaults {retries: 5, mode: strict} # source owner'
    assertContains "$result" '<<: *defaults # merge stays'
    assertContains "$result" 'inherited: *defaults # alias stays'
    assertContains "$result" 'tail: kept'
    assertEquals '{"retries":5,"mode":"strict"}' "$(./ysh --json '.service.inherited' "$inplace_file")"

    rm -f "$inplace_file"
}

testExpressionErrors() {
    assertYshFails any "expected expression" '.services[] | select(' test/expressions.yml
    assertYshFails any "cannot iterate over string" '.metadata.owner[]' test/expressions.yml
    assertYshFails any "unknown expression operator" '.services | mystery' test/expressions.yml
    assertYshFails any "division by zero" -n '1 / 0'
    assertYshFails any "unterminated interpolation" -n '"unterminated \(."'
    assertYshFails any "slice start requires an integer" -n '[1, 2]["x":]'

    for query in now 'load_xml("neighbor.xml")'; do
        assertYshFails any "unknown expression operator" -n "$query"
    done
    for query in from_xml @xmld; do
        assertYshFails any 'expected XML element' -n "$query"
    done
}

testScalarAndCollectionTypes() {
    assertEquals "string" "$(./ysh ".types.quoted_number" test/advanced.yml --type)"
    assertEquals "null" "$(./ysh ".types.null" test/advanced.yml --type)"
    assertEquals "bool" "$(./ysh ".types.boolean" test/advanced.yml --type)"
    assertEquals "int" "$(./ysh ".types.integer" test/advanced.yml --type)"
    assertEquals "float" "$(./ysh ".types.exponent" test/advanced.yml --type)"
    assertEquals "timestamp" "$(./ysh ".types.timestamp" test/advanced.yml --type)"
    assertEquals "tagged" "$(./ysh ".types.custom" test/advanced.yml --type)"
    assertEquals "mapping" "$(./ysh ".tagged_mapping" test/advanced.yml --type)"
}

testExpandedTags() {
    assertEquals "tag:yaml.org,2002:str" "$(./ysh ".types.forced_string" test/advanced.yml --tag)"
    assertEquals "tag:example.com,2026:widget" "$(./ysh ".types.custom" test/advanced.yml --tag)"
    assertEquals "tag:example.com,2026:box" "$(./ysh ".tagged_mapping" test/advanced.yml --tag)"
}

testSourceLines() {
    assertEquals "2" "$(./ysh ".complex.details.type" test/issues.yml --line)"
    assertEquals "10" "$(./ysh ".literal" test/issues.yml --line)"
}

testExpressionYamlGraphOperators() {
    assertEquals "defaults" "$(./ysh '.defaults | anchor' test/workflows/deployment.yml)"
    assertEquals "defaults" "$(./ysh '.shared | alias' test/workflows/deployment.yml)"
    assertEquals "" "$(./ysh '.shared | anchor' test/workflows/deployment.yml)"
    assertEquals "" "$(./ysh '.defaults | alias' test/workflows/deployment.yml)"
    assertEquals '["us-west-2","us-west-2"]' "$(./ysh --json 'explode(.) | [.shared.region, .production.region]' test/workflows/deployment.yml)"
    assertEquals "" "$(./ysh 'explode(.) | .shared | alias' test/workflows/deployment.yml)"
}

testExpressionWritableYamlGraphMetadata() {
    graph_file=$SHUNIT_TMPDIR/graph-metadata.yml
    printf '%s\n' 'source: &old one' 'copy: *old' 'target: two' > "$graph_file"

    result=$(./ysh -o=yaml '.source anchor = "current" | .source tag = "!!str" | .target alias = "current"' "$graph_file")
    assertEquals 0 $?
    assertEquals 'current' "$(printf '%s\n' "$result" | ./ysh '.source | anchor')"
    assertEquals 'current' "$(printf '%s\n' "$result" | ./ysh '.copy | alias')"
    assertEquals 'current' "$(printf '%s\n' "$result" | ./ysh '.target | alias')"
    assertEquals '!!str' "$(printf '%s\n' "$result" | ./ysh '.source | tag')"
    assertEquals '{"source":"one","copy":"one","target":"one"}' "$(printf '%s\n' "$result" | ./ysh --json '.')"

    ./ysh -i '.source anchor = "current" | .source tag = "!!str" | .target alias = "current"' "$graph_file"
    assertEquals 0 $?
    assertEquals '{"source":"one","copy":"one","target":"one"}' "$(./ysh --json '.' "$graph_file")"
    assertEquals 'current' "$(./ysh '.copy | alias' "$graph_file")"

    assertYshFails any 'aliases still reference it' -o=yaml '.source anchor = ""' "$graph_file"

    result=$(printf '%s\n' 'first: one' 'later: &later two' | ./ysh -o=yaml '.first alias = "later"' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'forward alias'
    rm -f "$graph_file"
}

testExpressionPresentationMetadata() {
    assertEquals "promoted by CI" "$(./ysh '.spec.template.spec.containers[0].image | line_comment' test/workflows/kubernetes.yml)"
    assertEquals "double" "$(./ysh '.metadata.annotations["deployment.kubernetes.io/revision"] | style' test/workflows/kubernetes.yml)"
    assertEquals "flow" "$(./ysh '.on.push.branches | style' test/workflows/github-actions.yml)"
    assertEquals "" "$(./ysh '.spec.replicas | style' test/workflows/kubernetes.yml)"
    styles=$(printf '%s\n' "single: 'one'" 'double: "two"' 'literal: |-' '  three' 'folded: >' '  four' | \
        ./ysh '.single | style, .double | style, .literal | style, .folded | style')
    assertEquals "$(printf '%s\n' single double literal folded)" "$styles"
    assertEquals '"new note"' "$(printf '%s\n' 'name: api # old' | ./ysh --json '.name line_comment = "new note" | .name | line_comment')"
    assertEquals '"single"' "$(printf '%s\n' 'name: api' | ./ysh --json '.name style = "single" | .name | style')"
    assertEquals 'items: [one, two]' "$(printf '%s\n' 'items: [one, two]' | ./ysh -o yaml '.items style = "flow"')"
}

testExpressionBlockStylesAndOutputControls() {
    literal=$(printf '%s\n' 'value: one' | ./ysh -o=yaml '.value = "hello\nworld" | .value style = "literal"')
    folded=$(printf '%s\n' 'value: one' | ./ysh -o=yaml '.value = "hello\nworld" | .value style = "folded"')
    assertContains "$literal" '|-'
    assertContains "$folded" '>-'
    assertEquals '"hello\nworld"' "$(printf '%s\n' "$literal" | ./ysh --json '.value')"
    assertEquals '"hello\nworld"' "$(printf '%s\n' "$folded" | ./ysh --json '.value')"

    result=$(printf '%s\n' 'root:' '  child: value' | ./ysh -I4 -o=yaml '.')
    assertContains "$result" '    child: value'
    assertEquals '"Things" # note' "$(printf '%s\n' 'value: "Things" # note' | ./ysh --unwrap-scalar=false '.value')"

    style_file=$SHUNIT_TMPDIR/block-style.yml
    printf '%s\n' 'value: one # note' > "$style_file"
    ./ysh -i '.value = "hello\nworld" | .value style = "folded"' "$style_file"
    assertEquals 0 $?
    assertEquals '"hello\nworld"' "$(./ysh --json '.value' "$style_file")"
    assertEquals 'folded' "$(./ysh '.value | style' "$style_file")"
    rm -f "$style_file"
}

testExplainSelectionsAndMutations() {
    explain_out=$SHUNIT_TMPDIR/explain-out
    explain_err=$SHUNIT_TMPDIR/explain-err

    ./ysh --explain '.metadata.name' test/workflows/kubernetes.yml > "$explain_out" 2> "$explain_err"
    assertEquals 0 $?
    assertEquals "storefront" "$(cat "$explain_out")"
    result=$(cat "$explain_err")
    assertContains "$result" 'documents=1 parsed_nodes='
    assertContains "$result" 'results=1 mutations=0 replacements=0 insertions=0 deletions=0 presentation=not-requested'

    ./ysh --explain '.metadata.channel = "stable" | del(.metadata.annotations["deployment.kubernetes.io/revision"])' \
        test/workflows/kubernetes.yml > "$explain_out" 2> "$explain_err"
    assertEquals 0 $?
    result=$(cat "$explain_err")
    assertContains "$result" 'mutations=2 replacements=0 insertions=1 deletions=1'
    assertContains "$result" 'Explain: insert .metadata.channel'
    assertContains "$result" 'Explain: delete .metadata.annotations["deployment.kubernetes.io/revision"]'
    assertNotContains "$result" 'stable'

    ./ysh --explain '.metadata.name style = ""' test/workflows/kubernetes.yml > "$explain_out" 2> "$explain_err"
    assertEquals 0 $?
    assertContains "$(cat "$explain_err")" 'mutations=0 replacements=0 insertions=0 deletions=0'

    rm -f "$explain_out" "$explain_err"
}

testExplainPresentationDecision() {
    explain_file=$SHUNIT_TMPDIR/explain-inplace.yml
    explain_err=$SHUNIT_TMPDIR/explain-inplace.err
    cp test/workflows/kubernetes.yml "$explain_file"

    ./ysh -i --explain '(.spec.template.spec.containers[] | select(.name == "api") | .image) = "ghcr.io/example/api:1.5.0"' \
        "$explain_file" 2> "$explain_err"
    assertEquals 0 $?
    result=$(cat "$explain_err")
    assertContains "$result" 'presentation=preserved'
    assertContains "$result" 'Explain: replace .spec.template.spec.containers[0].image'
    assertContains "$(cat "$explain_file")" '# promoted by CI'

    ./ysh -i --explain '(.spec.template.spec.containers[] | select(.name == "metrics") | .env) += [{"name":"FEATURE_FLAG","value":"true"}]' \
        "$explain_file" 2> "$explain_err"
    assertEquals 0 $?
    result=$(cat "$explain_err")
    assertContains "$result" 'presentation=preserved'
    assertContains "$result" 'source_edits=1'
    assertContains "$result" 'Explain: replace .spec.template.spec.containers[1].env'

    rm -f "$explain_file" "$explain_err"
}

testMultipleDocuments() {
    assertEquals "value" "$(./ysh ".key" test/test.yml)"
    assertEquals "block_2_value" "$(./ysh -d 1 ".key" test/test.yml)"
    assertEquals "block_3_value" "$(./ysh --document 2 ".key" test/test.yml)"
    assertEquals "second" "$(./ysh -d 1 ".fresh_alias" test/advanced.yml)"
    assertEquals '"inline"' "$(printf '%s\n' '%YAML 1.2' '--- inline' | ./ysh --json '.')"
}

testExplicitScalarKeys() {
    assertEquals "explicit value" "$(./ysh '.["explicit key"]' test/advanced.yml)"
}

testRootScalarsAndCollections() {
    assertEquals "https://yaml.sh" "$(printf "%s\n" "https://yaml.sh" | ./ysh ".")"
    assertEquals '["one","two"]' "$(printf "%s\n" "[one, two]" | ./ysh --json ".")"
    result=$(printf "%s\n" "{one: 1, two: 2}" | ./ysh ".")
    assertEquals '{one: 1, two: 2}' "$result"
}

testEmptyStreamsAndDocuments() {
    assertEquals "" "$(printf "" | ./ysh "." --json)"
    assertEquals "" "$(printf '%s\n' '...' | ./ysh "." --json)"
    assertEquals "null" "$(printf "%s\n" "---" "..." | ./ysh "." --json)"
    assertEquals "null" "$(printf "%s\n" "---" "---" "key: value" | ./ysh -d 0 "." --json)"
    assertEquals "value" "$(printf "%s\n" "---" "---" "key: value" | ./ysh -d 1 ".key")"
    assertEquals "value" "$(printf '%s\n' 'first' '...' 'key: value' | ./ysh -d 1 '.key')"
}

testPrimaryTagHandleExpansion() {
    result=$(printf "%s\n" "%TAG ! tag:example.com,2026:" "---" "value: !widget payload" | ./ysh ".value" --tag)
    assertEquals "tag:example.com,2026:widget" "$result"
}

testAstInspection() {
    result=$(./ysh --ast test/advanced.yml)
    assertContains "$result" "node"
    assertContains "$result" 'anchor="defaults"'
    assertContains "$result" 'key="merged"'
    assertContains "$result" "merge=1"
}

testEventInspection() {
    result=$(./ysh --events test/advanced.yml)
    assertContains "$result" "STREAM_START"
    assertContains "$result" 'ALIAS name="greeting"'
    assertContains "$result" 'KEY value="<<" merge=1'
    assertContains "$result" "STREAM_END"
}

testCommentsQuotesAndCrLf() {
    assertEquals "value" "$(./ysh ".comment" test/issues.yml)"
    assertEquals 'say "hello"' "$(./ysh ".quotes.double" test/issues.yml)"
    assertEquals "it is fine" "$(printf "%s\n" "message: it is fine" | ./ysh ".message")"
    assertEquals "value" "$(printf "key: value\r\n" | ./ysh ".key")"
    assertEquals "https://yaml.sh" "$(./ysh ".urls[0]" test/issues.yml)"
}

testMultilinePlainScalars() {
    assertEquals '"a b\nc"' "$(printf '%s\n' 'plain: a' ' b' '' ' c' | ./ysh --json '.plain')"
    assertEquals '"not yaml another root"' "$(printf '%s\n' 'not yaml' 'another root' | ./ysh --json '.')"
    assertEquals '"flow in block"' "$(printf '%s\n' '-' '  "flow in block"' | ./ysh --json '.[0]')"
    assertEquals '"value"' "$(printf '%s\n' 'key: # comment' '  value' | ./ysh --json '.key')"
}

testInplacePreservesRootSequenceAppend() {
    root_file=$SHUNIT_TMPDIR/inplace-root-sequence.yml
    printf '%s\n' '# fleet manifest' '- name: web  # primary' '  port: 80' '- name: api' '  port: 8080' > "$root_file"
    ./ysh --preserve-only -i '. += [{"name": "cache", "port": 6379}]' "$root_file" >/dev/null 2>&1
    assertEquals 0 $?
    assertContains "$(cat "$root_file")" '# fleet manifest'
    assertTrue "original entry must keep its comment and spacing" "grep -Fq -- '- name: web  # primary' '$root_file'"
    assertContains "$(cat "$root_file")" 'name: cache'
    assertEquals '3' "$(./ysh --json '. | length' "$root_file")"
    rm -f "$root_file"
}

testMultilineQuotedScalarsBehindNestedIndicators() {
    assertEquals '[{"key":"abc def"}]' "$(printf '%s\n' '- key: "abc' '    def"' | ./ysh --json '.')"
    assertEquals '[["abc def"]]' "$(printf '%s\n' '- - "abc' '    def"' | ./ysh --json '.')"
    assertEquals "[{\"key\":\"abc def\"}]" "$(printf '%s\n' "- key: 'abc" "    def'" | ./ysh --json '.')"
}

testDuplicateKeysAreRejected() {
    result=$(printf "%s\n" "key: first" "key: second" | ./ysh ".key" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "duplicate mapping key key"
}

testUndefinedAndForwardAliasesAreRejected() {
    result=$(printf "%s\n" "value: *later" "later: &later yes" | ./ysh ".value" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "undefined or forward alias *later"
}

testRecursiveAliasesAreRejected() {
    result=$(printf "%s\n" "root: &root" "  child: *root" | ./ysh ".root.child" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "recursive alias *root"
}

testInvalidMergeSourcesAreRejected() {
    result=$(printf "%s\n" "scalar: &scalar value" "target:" "  <<: *scalar" | ./ysh ".target" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "merge source is not a mapping"
}

testUnsupportedComplexKeysAreRejected() {
    result=$(printf "%s\n" "? [one, two]" ": value" | ./ysh "." 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "collection-valued complex keys are not supported"
}

testMalformedYamlIsRejected() {
    result=$(printf "%s\n" "items: [one," "  two" | ./ysh ".items" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "unclosed multiline flow collection"
}

testStrictGrammarAndEdgeSyntax() {
    assertEquals '{"key":"value","foo":"key"}' "$(printf '%s\n' '&a: key: &a value' 'foo:' '  *a:' | ./ysh --json '.')"
    assertEquals '{"block key\n":["one","two"]}' "$(printf '%s\n' '? |' '  block key' ': - one' '  - two' | ./ysh --json '.')"
    assertEquals '"trailing\t tab"' "$(printf '"trailing\\\t\n  tab"\n' | ./ysh --json '.')"
    assertEquals '"content\n"' "$(printf '%s\n' '|' 'content' | ./ysh --json '.')"

    printf '%s\n' 'key:' ' ok: 1' '  wrong: 2' | ./ysh --json '.' >/dev/null 2>&1
    assertNotEquals 0 $?
    printf '%s\n' 'flow: [one,' 'two]' | ./ysh --json '.' >/dev/null 2>&1
    assertNotEquals 0 $?
    printf 'key:\n\tchild: value\n' | ./ysh --json '.' >/dev/null 2>&1
    assertNotEquals 0 $?
}

testResourceLimits() {
    result=$(printf '%s\n' 'key: value' | ./ysh --max-input-bytes 4 --json '.' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "input size limit exceeded"

    result=$(printf '%s\n' 'key: value' | ./ysh --max-nodes 1 --json '.' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "node limit exceeded"

    result=$(printf '%s\n' 'one:' '  two:' '    three: value' | ./ysh --max-depth 1 --json '.' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "depth limit exceeded"

    ./ysh --max-nodes nope '.' test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
}

testQueryErrors() {
    assertYshFails any "unknown expression operator" "missing" test/test.yml
}

testConfigurationPointersAndPatches() {
    input=$(printf '%s\n' 'a/b: tilde' 'items: [one, two]' 'object:' '  keep: 1' '  remove: true')

    assertEquals '"tilde"' "$(printf '%s\n' "$input" | ./ysh --json 'pointer("/a~1b")')"
    assertEquals '"two"' "$(printf '%s\n' "$input" | ./ysh --json '.items[1] | root | pointer("/items/1")')"
    assertEquals '"aml.s"' "$(printf '%s\n' 'name: yaml.sh' | ./ysh --json '.name[1:-1]')"

    patch='[{op:"test",path:"/object/keep",value:1},{op:"replace",path:"/object/keep",value:2},{op:"copy",from:"/object/keep",path:"/object/copied"},{op:"move",from:"/items/0",path:"/items/1"},{op:"remove",path:"/object/remove"},{op:"add",path:"/items/-",value:"three"}]'
    assertEquals '{"a/b":"tilde","items":["two","one","three"],"object":{"keep":2,"copied":2}}' \
        "$(printf '%s\n' "$input" | ./ysh --json "apply_patch($patch)")"

    assertEquals '{"items":["one","two"],"object":{"keep":3,"added":true}}' \
        "$(printf '%s\n' "$input" | ./ysh --json 'merge_patch({"a/b":null,object:{keep:3,remove:null,added:true}})')"

    target='{items:["one","two"],object:{keep:4},added:true}'
    generated=$(printf '%s\n' "$input" | ./ysh --json "diff_patch($target)")
    assertEquals '[{"op":"remove","path":"/a~1b"},{"op":"remove","path":"/object/remove"},{"op":"replace","path":"/object/keep","value":4},{"op":"add","path":"/added","value":true}]' "$generated"
    assertEquals '{"items":["one","two"],"object":{"keep":4},"added":true}' \
        "$(printf '%s\n' "$input" | ./ysh --json "diff_patch($target) as \$patch | apply_patch(\$patch)")"

    result=$(printf '%s\n' "$input" | ./ysh 'apply_patch([{op:"test",path:"/object/keep",value:9}])' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "JSON Patch test failed"
    result=$(printf '%s\n' "$input" | ./ysh 'pointer("missing")' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "must be empty or start with /"
}

testConfigurationPatchSourceEdits() {
    patch_file=$SHUNIT_TMPDIR/config-patch.yml
    printf '%s\n' 'service:' '  name: api # keep this' '  obsolete: true' > "$patch_file"

    ./ysh --preserve-only -i \
        'apply_patch([{op:"replace",path:"/service/name",value:"worker"},{op:"remove",path:"/service/obsolete"},{op:"add",path:"/service/enabled",value:true}])' \
        "$patch_file"
    assertEquals "service:
  name: worker # keep this
  enabled: true" "$(cat "$patch_file")"

    rm -f "$patch_file"
}

testConfigurationSchemaContracts() {
    schema='{"$defs":{port:{type:"integer",minimum:1,maximum:65535}},type:"object",required:["name","port"],properties:{name:{type:"string",minLength:3,pattern:"^[a-z]+$"},port:{"$ref":"#/$defs/port"},tags:{type:"array",items:{type:"string"},uniqueItems:true,minItems:1},mode:{oneOf:[{const:"api"},{const:"worker"}]}},dependentRequired:{mode:["tags"]},additionalProperties:false}'
    valid=$(printf '%s\n' 'name: service' 'port: 8080' 'tags: [web, stable]' 'mode: api')
    invalid=$(printf '%s\n' 'name: X' 'port: 70000' 'tags: [web, web]' 'mode: other' 'extra: true')

    assertEquals 'true' "$(printf '%s\n' "$valid" | ./ysh --json "schema_valid($schema)")"
    assertEquals '{"name":"service","port":8080,"tags":["web","stable"],"mode":"api"}' \
        "$(printf '%s\n' "$valid" | ./ysh --json "validate($schema)")"
    errors=$(printf '%s\n' "$invalid" | ./ysh --json "schema_errors($schema)")
    assertContains "$errors" '"instancePath":"/name"'
    assertContains "$errors" '"schemaPath":"#/$defs/port/maximum"'
    assertContains "$errors" '"keyword":"uniqueItems"'
    assertContains "$errors" '"keyword":"oneOf"'
    assertContains "$errors" '"keyword":"additionalProperties"'
    assertEquals 'false' "$(printf '%s\n' "$invalid" | ./ysh --json "schema_valid($schema)")"

    collection_schema='{type:"object",patternProperties:{"^x-":{type:"string"}},additionalProperties:false,properties:{values:{type:"array",contains:{type:"integer",minimum:10},minContains:2,maxContains:3}}}'
    errors=$(printf '%s\n' 'x-name: 3' 'values: [10, 2]' | ./ysh --json "schema_errors($collection_schema)")
    assertContains "$errors" '"schemaPath":"#/patternProperties/^x-/type"'
    assertContains "$errors" '"keyword":"contains"'

    assertEquals 'true' "$(printf '%s\n' 'value: {kind: service, port: 8080}' 'schema: {if: {properties: {kind: {const: service}}}, then: {required: [port]}, else: {required: [path]}}' | ./ysh --json '.value | schema_valid(root.schema)')"
    assertEquals 'false' "$(printf '%s\n' 'value: {bad-key: 1}' 'schema: {propertyNames: {pattern: "^[a-z]+$"}}' | ./ysh --json '.value | schema_valid(root.schema)')"
    assertEquals 'false' "$(printf '%s\n' 'value: {card: true}' 'schema: {dependentSchemas: {card: {required: [billing]}}}' | ./ysh --json '.value | schema_valid(root.schema)')"

    result=$(printf '%s\n' "$invalid" | ./ysh "validate($schema)" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'schema validation failed at /name'
    result=$(printf '%s\n' 'value: 1' | ./ysh 'schema_valid({"$ref":"https://example.com/schema"})' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'local $ref values only'
    result=$(printf '%s\n' 'value: 1' | ./ysh 'schema_valid({unevaluatedProperties:false})' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'outside the focused profile'
}

testConfigurationFormatCodecs() {
    toml='title = "yaml.sh"
enabled = true
ports = [80, 443]
"key=part" = "safe"
multiline = """hash # stays
second line""" # comment
[owner]
name = "Justin"
[database.settings]
retries = 3
[[servers]]
name = "alpha"
[[servers]]
name = "beta"'
    decoded=$(printf '%s\n' 'document: |' "$(printf '%s\n' "$toml" | sed 's/^/  /')" | ./ysh --json '.document | from_toml')
    assertEquals '{"title":"yaml.sh","enabled":true,"ports":[80,443],"key=part":"safe","multiline":"hash # stays\nsecond line","owner":{"name":"Justin"},"database":{"settings":{"retries":3}},"servers":[{"name":"alpha"},{"name":"beta"}]}' "$decoded"
    encoded=$(printf '%s\n' "$decoded" | ./ysh -r 'to_toml')
    assertEquals "$decoded" "$(printf '%s\n' 'document: |' "$(printf '%s' "$encoded" | sed 's/^/  /')" | ./ysh --json '.document | from_toml')"

    ini='name = yaml.sh
[database]
host = "localhost"
[database.pool]
size = 4'
    assertEquals '{"name":"yaml.sh","database":{"host":"localhost","pool":{"size":"4"}}}' \
        "$(printf '%s\n' 'document: |' "$(printf '%s\n' "$ini" | sed 's/^/  /')" | ./ysh --json '.document | from_ini')"
    assertContains "$(printf '%s\n' 'name: yaml.sh' 'database:' '  host: localhost' | ./ysh -r 'to_ini')" '[database]'

    xml='<root id="7"><name>yaml.sh</name><item>a</item><item>b</item><![CDATA[tail]]></root>'
    assertEquals '{"root":{"+@id":"7","name":"yaml.sh","item":["a","b"],"+content":"tail"}}' \
        "$(printf '%s\n' "xml: '$xml'" | ./ysh --json '.xml | from_xml')"
    assertEquals '<root id="7">tail<name>yaml.sh</name><item>a</item><item>b</item></root>' \
        "$(printf '%s\n' "xml: '$xml'" | ./ysh -r '.xml | from_xml | to_xml')"
    assertEquals '<root><empty/></root>' \
        "$(printf '%s\n' "xml: '<root><empty/></root>'" | ./ysh -r '.xml | from_xml | to_xml')"

    result=$(printf '%s\n' "xml: '<!DOCTYPE root [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><root>&x;</root>'" | ./ysh '.xml | from_xml' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'DTDs and entity declarations are disabled'

    result=$(printf '%s\n' "xml: '<root>&#1;</root>'" | ./ysh '.xml | from_xml' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'invalid XML character reference'

    result=$(printf '%s\n' '"bad<name": value' | ./ysh 'to_xml' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'invalid XML element name'
}

testConfigurationCliContracts() {
    prefix=$SHUNIT_TMPDIR/config-cli
    toml_file=$prefix.toml
    schema_file=$prefix.schema.json
    patch_file=$prefix.patch.json
    merge_file=$prefix.merge.json
    target_file=$prefix.target.yml
    yaml_file=$prefix.yml
    printf '%s\n' 'title = "yaml.sh"' '[service]' 'port = 8080' > "$toml_file"
    printf '%s\n' '{"type":"object","required":["service"],"properties":{"service":{"type":"object","required":["port"],"properties":{"port":{"type":"integer","minimum":1,"maximum":65535}}}}}' > "$schema_file"
    printf '%s\n' '[{"op":"replace","path":"/service/port","value":9090},{"op":"add","path":"/service/enabled","value":true}]' > "$patch_file"
    printf '%s\n' '{"service":{"port":7070,"enabled":true}}' > "$merge_file"
    printf '%s\n' 'service:' '  port: 6060' '  enabled: true' > "$target_file"
    printf '%s\n' 'service:' '  port: 8080 # keep' > "$yaml_file"

    assertEquals '8080' "$(./ysh --json '.service.port' "$toml_file")"
    assertContains "$(./ysh -p toml -o toml '.' "$toml_file")" '[service]'
    assertEquals '{"service":{"port":8080}}' "$(./ysh --json --schema "$schema_file" '.' "$yaml_file")"
    assertEquals '{"service":{"port":8080}}' "$(./ysh --security-disable-file-ops --json --schema "$schema_file" '.' "$yaml_file")"
    assertEquals '{"service":{"port":9090,"enabled":true}}' "$(./ysh --json --apply-patch "$patch_file" '.' "$yaml_file")"
    assertEquals '{"service":{"port":7070,"enabled":true}}' "$(./ysh --json --merge-patch "$merge_file" '.' "$yaml_file")"
    assertEquals '[{"op":"replace","path":"/service/port","value":6060},{"op":"add","path":"/service/enabled","value":true}]' \
        "$(./ysh --json --generate-patch "$target_file" '.' "$yaml_file")"

    ./ysh --preserve-only -i --apply-patch "$patch_file" '.' "$yaml_file"
    assertEquals "service:
  port: 9090 # keep
  enabled: true" "$(cat "$yaml_file")"

    printf '%s\n' 'service:' '  port: 70000' > "$yaml_file"
    assertYshFails any 'schema validation failed at /service/port' --schema "$schema_file" '.' "$yaml_file"

    rm -f "$toml_file" "$schema_file" "$patch_file" "$merge_file" "$target_file" "$yaml_file"
}

testCliErrors() {
    ./ysh ".key" does-not-exist.yml >/dev/null 2>&1
    assertEquals 1 $?
    ./ysh --document nope ".key" test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
    ./ysh --output bogus ".key" test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
    ./ysh --unknown ".key" test/test.yml >/dev/null 2>&1
    assertEquals 2 $?
    ./ysh -i '.key = "value"' </dev/null >/dev/null 2>&1
    assertEquals 2 $?
    inplace_n_copy=$SHUNIT_TMPDIR/cli-inplace-n.yml
    cp test/test.yml "$inplace_n_copy"
    ./ysh -i -n '.key = "value"' "$inplace_n_copy" >/dev/null 2>&1
    assertEquals 2 $?
    rm -f "$inplace_n_copy"
    result=$(PATH=/nonexistent ./ysh --check '.key = "value"' test/test.yml 2>&1)
    assertEquals 2 $?
    assertContains "$result" "edit transactions require command: mktemp"
}

testAwkVariableInjectionAndEqualsFilenames() {
    ysh_bin=$(pwd)/ysh
    eq_dir=$SHUNIT_TMPDIR/equals-names
    mkdir -p "$eq_dir"
    eq_file="$eq_dir/disable_env_ops=0"
    other_file="$eq_dir/other.yml"
    printf '%s\n' 'a: 1' > "$eq_file"
    printf '%s\n' 'a: 2' > "$other_file"

    assertYshFails 1 'input file does not exist' --security-disable-env-ops 'env(HOME)' 'disable_env_ops=0'

    result=$(cd "$eq_dir" && "$ysh_bin" --security-disable-env-ops 'env(HOME)' 'disable_env_ops=0' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'environment operations are disabled'

    result=$(cd "$eq_dir" && "$ysh_bin" --security-disable-env-ops 'env(HOME)' 'disable_env_ops=0' 'other.yml' 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'environment operations are disabled'

    assertEquals '["disable_env_ops=0",1]' "$(cd "$eq_dir" && "$ysh_bin" --json '[filename, .a]' 'disable_env_ops=0')"
    expected=$(printf '%s\n' '["disable_env_ops=0",1]' '["other.yml",2]')
    assertEquals "$expected" "$(cd "$eq_dir" && "$ysh_bin" --json '[filename, .a]' 'disable_env_ops=0' 'other.yml')"

    rm -rf "$eq_dir"
}

testStdinDashMultiFileAndDevNull() {
    other_file=$SHUNIT_TMPDIR/stdin-dash-other.yml
    printf '%s\n' 'a: 2' > "$other_file"

    assertEquals '1' "$(printf 'a: 1\n' | ./ysh '.a' -)"
    expected=$(printf '%s\n' '["-",1]' "[\"$other_file\",2]")
    assertEquals "$expected" "$(printf 'a: 1\n' | ./ysh --json '[filename, .a]' - "$other_file")"
    assertEquals "[\"-\",1,\"$other_file\",2]" "$(printf 'a: 1\n' | ./ysh eval-all --json '[filename, .a]' - "$other_file")"
    result=$(./ysh --json '.' /dev/null 2>&1)
    assertEquals 0 $?
    assertEquals '' "$result"

    rm -f "$other_file"
}

testCheckAndDiffErrorContractsAndReadOnlyDir() {
    real_file=$SHUNIT_TMPDIR/edit-contract-real.yml
    missing_file=$SHUNIT_TMPDIR/edit-contract-missing.yml
    missing_schema=$SHUNIT_TMPDIR/edit-contract-missing-schema.json
    link_file=$SHUNIT_TMPDIR/edit-contract-link.yml
    ro_dir=$SHUNIT_TMPDIR/edit-contract-ro
    ro_file=$ro_dir/config.yml
    printf '%s\n' 'name: old' > "$real_file"
    ln -s "$real_file" "$link_file"

    for mode in --check --diff; do
        assertYshFails 2 'input file does not exist' "$mode" '.name = "new"' "$missing_file"
        assertYshFails 2 'input file does not exist' "$mode" '.name = "new"' "$real_file" "$missing_file"
        assertYshFails 2 'contract file does not exist' "$mode" --schema "$missing_schema" '.name = "new"' "$real_file"

        result=$(./ysh "$mode" -n '.name = "new"' "$real_file" 2>&1)
        assertEquals 2 $?
        assertContains "$result" "Error: $mode"
        assertNotContains "$result" 'Error: --inplace'

        result=$(./ysh "$mode" '.name = "new"' - </dev/null 2>&1)
        assertEquals 2 $?
        assertContains "$result" "Error: $mode"
        assertNotContains "$result" 'Error: --inplace'

        result=$(./ysh "$mode" '.name = "new"' "$link_file" 2>&1)
        assertEquals 2 $?
        assertContains "$result" "Error: $mode"
        assertNotContains "$result" 'Error: --inplace'

        result=$(./ysh "$mode" '.name = "new"' "$real_file" "$real_file" 2>&1)
        assertEquals 2 $?
        assertContains "$result" "Error: $mode"
        assertNotContains "$result" 'Error: --inplace'
    done

    mkdir -p "$ro_dir"
    printf '%s\n' 'name: old' > "$ro_file"
    chmod 555 "$ro_dir"

    result=$(./ysh --check '.name = "new"' "$ro_file" 2>&1)
    assertEquals 1 $?
    assertContains "$result" "Check: would change $ro_file"
    assertEquals 'config.yml' "$(ls -A "$ro_dir")"

    result=$(./ysh --diff '.name = "new"' "$ro_file" 2>&1)
    assertEquals 1 $?
    assertContains "$result" '+name: new'
    assertEquals 'config.yml' "$(ls -A "$ro_dir")"

    chmod 755 "$ro_dir"

    nl_dir=$SHUNIT_TMPDIR/edit-contract-nl
    mkdir -p "$nl_dir"
    nl_file="$nl_dir/$(printf 'line1\nline2.yml')"
    printf '%s\n' 'name: old' > "$nl_file"
    assertYshFails 2 'Error: --check does not support newlines in filenames' --check '.name = "new"' "$nl_file"
    assertYshFails 2 'Error: --diff does not support newlines in filenames' --diff '.name = "new"' "$nl_file"
    assertYshFails 2 'multiple inputs do not support newlines in filenames' '.name' "$real_file" "$nl_file"

    rm -rf "$nl_dir" "$ro_dir" "$link_file" "$real_file"
}

testCliHardeningAndLibraryCleanup() {
    assertYshFails 2 'requires a positive integer' --max-input-bytes 00 '.' test/test.yml
    assertYshFails 2 'requires a positive integer' --max-nodes 00 '.' test/test.yml
    assertYshFails 2 'requires a positive integer' --max-depth 00 '.' test/test.yml
    assertYshFails 2 'requires a positive integer' --max-nodes=00 '.' test/test.yml

    multi_doc=$SHUNIT_TMPDIR/cli-hardening-docs.yml
    schema_file=$SHUNIT_TMPDIR/cli-hardening-schema.json
    printf '%s\n' 'v: "first"' '---' 'v: second' > "$multi_doc"
    printf '%s\n' '{"type":"object","required":["v"],"properties":{"v":{"type":"string"}}}' > "$schema_file"

    assertEquals 'second' "$(./ysh --document=1 '.v' "$multi_doc")"
    assertEquals 'first' "$(./ysh --max-nodes=200000 '.v' "$multi_doc")"
    assertEquals '{"v":"first"}' "$(./ysh --json "--schema=$schema_file" '.' "$multi_doc")"
    assertEquals '"first"' "$(./ysh --unwrap-scalar false '.v' "$multi_doc")"

    missing_second=$SHUNIT_TMPDIR/cli-hardening-missing.yml
    result=$(./ysh '.v' "$multi_doc" "$missing_second" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" "Error: input file does not exist: $missing_second"
    assertNotContains "$result" 'source line number'

    lib_dir=$SHUNIT_TMPDIR/cli-hardening-lib
    lib_tmp=$lib_dir/tmp
    mkdir -p "$lib_tmp"
    lib_input=$lib_dir/input.yml
    printf '%s\n' 'name: ok' > "$lib_input"
    lib_leftovers=$(
        TMPDIR=$lib_tmp
        YSH_LIB=1
        export TMPDIR YSH_LIB
        # shellcheck source=/dev/null
        . ./ysh
        ysh_main -i '.name = ' "$lib_input" >/dev/null 2>&1 || true
        ysh_main --check '.name = ' "$lib_input" >/dev/null 2>&1 || true
        find "$lib_dir" -name '*ysh-*'
    )
    assertEquals '' "$lib_leftovers"

    rm -rf "$lib_dir" "$schema_file" "$multi_doc"
}

testInstallerEndToEnd() {
    inst_root=$SHUNIT_TMPDIR/installer-e2e
    mock_bin=$inst_root/mock-bin
    install_dir=$inst_root/bin
    mkdir -p "$mock_bin" "$install_dir"
    payload_file=$inst_root/payload-ysh
    cp ./ysh "$payload_file"
    if command -v sha256sum >/dev/null 2>&1; then
        payload_sha=$(sha256sum "$payload_file" | cut -d' ' -f1)
    else
        payload_sha=$(shasum -a 256 "$payload_file" | cut -d' ' -f1)
    fi

    cat > "$mock_bin/curl" <<'EOF'
#!/bin/sh
set -eu
out=
while [ "$#" -gt 0 ]; do
    case "$1" in
    -o) out=$2; shift 2 ;;
    *) shift ;;
    esac
done
[ -n "$out" ] || exit 1
cp "$MOCK_CURL_PAYLOAD" "$out"
EOF
    chmod 755 "$mock_bin/curl"

    # Unstamped source installer must refuse to run.
    result=$(PATH="$mock_bin:$PATH" MOCK_CURL_PAYLOAD="$payload_file" YSH_INSTALL_DIR="$install_dir" sh _static/_www/install 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'not stamped'

    # Stamped installer with valid checksum installs atomically, replaces a symlink
    # without mutating its target, and handles trailing / in YSH_INSTALL_DIR.
    stamped_ok=$inst_root/install-ok.sh
    awk -v version=9.9.9 -v sha256="$payload_sha" -f build/docbuilder.awk _static/_www/install > "$stamped_ok"
    symlink_target=$inst_root/preserved-target
    printf '%s\n' 'original-target-content' > "$symlink_target"
    ln -s "$symlink_target" "$install_dir/ysh"

    result=$(PATH="$mock_bin:$install_dir:$PATH" MOCK_CURL_PAYLOAD="$payload_file" YSH_INSTALL_DIR="$install_dir/" sh "$stamped_ok" 2>&1)
    assertEquals 0 $?
    assertContains "$result" "Installed ysh v9.9.9 to $install_dir"
    assertNotContains "$result" 'is not on your PATH'
    assertFalse "installed ysh must replace symlink, not follow it" "[ -L \"$install_dir/ysh\" ]"
    assertEquals 'original-target-content' "$(cat "$symlink_target")"
    cmp -s "$payload_file" "$install_dir/ysh"
    assertEquals 0 $?

    # Stamped installer with wrong checksum refuses to install and preserves existing binary.
    bad_sha=0000000000000000000000000000000000000000000000000000000000000000
    if [ "$payload_sha" = "$bad_sha" ]; then
        bad_sha=1111111111111111111111111111111111111111111111111111111111111111
    fi
    stamped_bad=$inst_root/install-bad.sh
    awk -v version=9.9.9 -v sha256="$bad_sha" -f build/docbuilder.awk _static/_www/install > "$stamped_bad"
    printf '%s\n' 'sentinel-binary' > "$install_dir/ysh"

    result=$(PATH="$mock_bin:$PATH" MOCK_CURL_PAYLOAD="$payload_file" YSH_INSTALL_DIR="$install_dir" sh "$stamped_bad" 2>&1)
    assertNotEquals 0 $?
    assertContains "$result" 'checksum verification failed'
    assertEquals 'sentinel-binary' "$(cat "$install_dir/ysh")"

    rm -rf "$inst_root"
}

testEngineMetadataQuotingAndEnvRegressions() {
    # Aliased document and root replacement keep path, root, parent, and key intact.
    assertEquals '[["b"],"b",["a","b"],["a","b"]]' \
        "$(printf 'a: &x 1\nb: *x\n' | ./ysh --json '[.b | path, .b | key, .b | parent | keys, .b | root | keys]')"
    assertEquals '[["b"],"b",{"b":2},{"b":2}]' \
        "$(printf 'a: 1\n' | ./ysh --json '(. = {b: 2}) | [.b | path, .b | key, .b | parent, .b | root]')"

    # presentation_plain_safe quotes multiline and document-marker scalars so YAML round-trips cleanly.
    assertEquals '{"a":"line1\nline2","b":"---","c":"..."}' \
        "$(./ysh -n -o=yaml '{a: "line1\nline2", b: "---", c: "..."}' | ./ysh --json '.')"

    # to_json(0) and @json normalize YAML 1.1/1.2 scalars identically to --json.
    scalar_doc=$(printf '%s\n' 'a: True' 'b: 0x10' 'c: 1_000' 'd: +5' 'e: .5' 'f: .inf' 'g: .nan')
    expected_json='{"a":true,"b":16,"c":1000,"d":5,"e":0.5,"f":".inf","g":".nan"}'
    assertEquals "$expected_json" "$(printf '%s\n' "$scalar_doc" | ./ysh --json '.')"
    assertEquals "$expected_json" "$(printf '%s\n' "$scalar_doc" | ./ysh -r 'to_json(0)')"
    assertEquals "$expected_json" "$(printf '%s\n' "$scalar_doc" | ./ysh -r '@json')"

    # envsubst and strenv must not auto-vivify unset ENVIRON keys.
    assertEquals '["","fallback"]' \
        "$(env -u YSH_UNSET_TEST ./ysh -n --json '["$YSH_UNSET_TEST", "${YSH_UNSET_TEST-fallback}"] | map(envsubst)')"
    assertEquals '["","fallback"]' \
        "$(env -u YSH_UNSET_TEST ./ysh -n --json '[strenv(YSH_UNSET_TEST), ("${YSH_UNSET_TEST-fallback}" | envsubst)]')"

    # sub handles start anchors and keeps replacement text literal.
    assertEquals '["Xabc","Xbc","&\\1bc"]' \
        "$(./ysh -n --json '["abc" | sub("^"; "X"), "abc" | sub("^a"; "X"), "abc" | sub("a"; "&\\1")]')"

    # Double-quoted multiline scalar ending in \\ decodes literal backslash + folded space.
    assertEquals '"foo\\ bar"' "$(printf 'a: "foo\\\\\n  bar"\n' | ./ysh --json '.a')"

    # Single-quoted key containing escaped quotes and ": " parses cleanly.
    assertEquals '{"a'\''b: c":"val"}' "$(printf "'a''b: c': val\n" | ./ysh --json '.')"

    # from_yaml must not leak trailing comments across consecutive decodes.
    assertEquals '["",""]' \
        "$(printf '["a: 1\\n# trailing\\n", "b: 2\\n"]\n' | ./ysh --json 'map(from_yaml | head_comment)')"
}

testEngineNumericSortCodecsAndEditRegressions() {
    # JSON Schema minimum & slices/dynamic index handle underscore/hex integers.
    assertEquals '[true,false]' \
        "$(printf 'a: 1_000\nb: 0x10\n' | ./ysh --json '[schema_valid({type: "object", properties: {a: {type: "integer", minimum: 1000}, b: {type: "integer", minimum: 16}}}), schema_valid({type: "object", properties: {a: {type: "integer", minimum: 1001}}})]')"
    assertEquals '[16,[15,16],[0,1,2]]' \
        "$(printf 'items: [0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17]\nshort: [0,1,2]\nidx: 0x10\nstart: 0x0f\nend: 0x11\nlimit: 1_000\n' | ./ysh --json '[.items[root.idx], .items[root.start:root.end], .short[0:root.limit]]')"

    # (.a, .b) | sort_keys(..) preserves every item in the stream.
    assertEquals "$(printf '%s\n' '{"a":2,"z":1}' '{"b":4,"y":3}')" \
        "$(printf 'a: {z: 1, a: 2}\nb: {y: 3, b: 4}\n' | ./ysh --json '(.a, .b) | sort_keys(..)')"

    # Multi-file -i / --diff edit on last node of file 1 must not bleed into file 2.
    bleed_f1=$SHUNIT_TMPDIR/bleed-f1.yml
    bleed_f2=$SHUNIT_TMPDIR/bleed-f2.yml
    printf 'keep: 1\na:\n  k: 1\n' > "$bleed_f1"
    printf '  b: 2\n' > "$bleed_f2"
    diff_out=$(./ysh --diff 'del(.a)' "$bleed_f1" "$bleed_f2")
    assertEquals 1 $?
    assertContains "$diff_out" "$bleed_f1"
    assertNotContains "$diff_out" "$bleed_f2"
    ./ysh -i 'del(.a)' "$bleed_f1" "$bleed_f2"
    assertEquals 0 $?
    assertEquals 'keep: 1' "$(cat "$bleed_f1")"
    assertEquals '  b: 2' "$(cat "$bleed_f2")"

    # --preserve-only --diff succeeds when braces/brackets only live in quotes or comments.
    preserve_file=$SHUNIT_TMPDIR/preserve-quotes-comments.yml
    printf 'url: "https://example.com/{id}"\nport: 8080 # [default]\n' > "$preserve_file"
    diff_out=$(./ysh --preserve-only --diff '.port = 9090' "$preserve_file")
    assertEquals 1 $?
    assertContains "$diff_out" '+port: 9090 # [default]'

    # diff.awk reports trailing-newline add and remove even when a distant line (>3 away) changed.
    eol_add_in=$SHUNIT_TMPDIR/diff-eol-add.yml
    printf 'l1: old\nl2: k\nl3: k\nl4: k\nl5: k\nl6: k\nl7: k\nl8: k\nl9: k\nl10: tail' > "$eol_add_in"
    diff_out=$(./ysh --diff '.l1 = "new"' "$eol_add_in")
    assertEquals 1 $?
    assertContains "$diff_out" '+l1: new'
    assertContains "$diff_out" '\ No newline at end of file'
    assertContains "$diff_out" '+l10: tail'

    eol_rm_old=$SHUNIT_TMPDIR/diff-eol-rm-old.yml
    eol_rm_new=$SHUNIT_TMPDIR/diff-eol-rm-new.yml
    printf 'l1: old\nl2: k\nl3: k\nl4: k\nl5: k\nl6: k\nl7: k\nl8: k\nl9: k\nl10: tail\n' > "$eol_rm_old"
    printf 'l1: new\nl2: k\nl3: k\nl4: k\nl5: k\nl6: k\nl7: k\nl8: k\nl9: k\nl10: tail' > "$eol_rm_new"
    diff_out=$(awk -v path=test.yml -v old_newlines=10 -v new_newlines=9 -f src/diff.awk "$eol_rm_old" "$eol_rm_new")
    assertContains "$diff_out" '+l1: new'
    assertContains "$diff_out" '\ No newline at end of file'
    assertContains "$diff_out" '+l10: tail'

    # ASCII sort order.
    assertEquals '["A","B","a","b"]' "$(./ysh -n --json '["b","A","a","B"] | sort')"

    # to_yaml preserves <<: merge key; to_toml normalizes True/.inf and resolves merges;
    # from_xml skips processing instructions inside elements; unique deduplicates equivalent keys/scalars.
    yaml_merge=$(printf 'base: &b\n  x: 1\nchild:\n  <<: *b\n  y: 2\n' | ./ysh -r 'to_yaml')
    assertContains "$yaml_merge" '<<: *b'
    toml_out=$(printf 'base: &b\n  flag: True\n  lim: .inf\nchild:\n  <<: *b\n  name: app\n' | ./ysh -r '.child | to_toml')
    assertContains "$toml_out" 'flag = true'
    assertContains "$toml_out" 'lim = inf'
    assertContains "$toml_out" 'name = "app"'
    assertEquals '{"root":{"item":"ok"}}' \
        "$(printf "xml: '<root><?pi data?><item>ok</item></root>'\n" | ./ysh --json '.xml | from_xml')"
    assertEquals '[{"a":1,"b":2}]' "$(./ysh -n --json '[{a:1,b:2},{b:2,a:1}] | unique')"
    assertEquals '[1,true]' "$(printf '[1, 1.0, true, True]\n' | ./ysh --json 'unique')"

    rm -f "$bleed_f1" "$bleed_f2" "$preserve_file" "$eol_add_in" "$eol_rm_old" "$eol_rm_new"
}

testFastPathAndChunkBoundaryRegressions() {
    # Fast-path lines transitioning into slow-path constructs: multiline plain continuation,
    # double-quoted values containing colons/hashes, duplicate key rejection, and bad indentation.
    assertEquals 'hello world' \
        "$(printf 'items:\n  - name: hello\n      world\n' | ./ysh '.items[0].name')"
    assertEquals 'a: b # not comment' \
        "$(printf 'items:\n  - note: "a: b # not comment"\n    count: 2\n' | ./ysh '.items[0].note')"
    assertEquals 'double' \
        "$(printf 'items:\n  - note: "a: b # not comment"\n' | ./ysh '.items[0].note | style')"
    assertEquals '"a: b # not comment"' \
        "$(printf 'items:\n  - note: "a: b # not comment"\n' | ./ysh --unwrap-scalar=false '.items[0].note')"
    assertNotEquals 0 "$(printf 'items:\n  - name: one\n    name: two\n' | ./ysh '.items' >/dev/null 2>&1; printf '%s' $?)"
    assertNotEquals 0 "$(printf 'items:\n  - name: one\n   bad: two\n' | ./ysh '.items' >/dev/null 2>&1; printf '%s' $?)"

    # Chunk-boundary (>512 bytes) escapes, surrogates, entities, comments, quotes, and CSV fields.
    pad509=$(awk 'BEGIN { s = ""; for (i = 0; i < 509; i++) s = s "a"; printf "%s", s }')
    json_boundary_file=$SHUNIT_TMPDIR/chunk-boundary.json
    printf '{"s":"%s\\uD83D\\uDE00\\n%s\\t\\"ok\\"","a":"%s\\u0041%s","n":1234567890}\n' "$pad509" "$pad509" "$pad509" "$pad509" > "$json_boundary_file"
    assertContains "$(./ysh -p json '.s' "$json_boundary_file")" "$(printf '\360\237\230\200')"
    assertContains "$(./ysh -p json '.s' "$json_boundary_file")" '"ok"'
    assertEquals '1019' "$(./ysh -p json '.a | length' "$json_boundary_file")"
    assertEquals '1234567890' "$(./ysh -p json '.n' "$json_boundary_file")"

    # Chunk-boundary XML entity (&amp;) and comment (-->) straddling 512 bytes.
    xml_boundary_file=$SHUNIT_TMPDIR/chunk-boundary.xml
    printf '<root><!-- %s--><a>%s&amp;%s</a></root>\n' "$pad509" "$pad509" "$pad509" > "$xml_boundary_file"
    assertEquals '1019' "$(./ysh -p xml '.root.a | length' "$xml_boundary_file")"
    assertContains "$(./ysh -p xml '.root.a' "$xml_boundary_file")" 'a&a'

    # Chunk-boundary CSV doubled quote and CRLF straddling 512 bytes.
    csv_boundary_file=$SHUNIT_TMPDIR/chunk-boundary.csv
    printf 'k,v\r\n1,"%s""%s"\r\n2,tail\r\n' "$pad509" "$pad509" > "$csv_boundary_file"
    assertEquals '1019' "$(./ysh -n "load_str(\"$csv_boundary_file\") | @csvd | .[0].v | length")"
    assertEquals 'tail' "$(./ysh -n "load_str(\"$csv_boundary_file\") | @csvd | .[1].v")"

    # Chunk-boundary multiline flow (>1 KB) with comments and exact line/column preservation.
    mflow_file=$SHUNIT_TMPDIR/chunk-boundary-flow.yml
    {
        printf 'items: [\n'
        printf '  "%s",\n' "$pad509"
        printf '  # second comment\n'
        printf '  "%s",\n' "$pad509"
        printf '  {key: "last"}\n'
        printf ']\n'
    } > "$mflow_file"
    assertEquals '3' "$(./ysh '.items | length' "$mflow_file")"
    assertEquals '5' "$(./ysh '.items[2].key | line' "$mflow_file")"
    assertEquals 'second comment' "$(./ysh '.items[1] | head_comment' "$mflow_file")"

    # Chunk-boundary double-quoted YAML escape and base64/URI round-trip >1 KB.
    dq_file=$SHUNIT_TMPDIR/chunk-boundary-dq.yml
    printf 'text: "%s\\n%s\\u0041"\n' "$pad509" "$pad509" > "$dq_file"
    assertEquals '1020' "$(./ysh '.text | length' "$dq_file")"
    assertEquals '1020' "$(./ysh '.text | @base64 | @base64d | length' "$dq_file")"
    assertEquals '1020' "$(./ysh '.text | @uri | @urid | length' "$dq_file")"

    rm -f "$json_boundary_file" "$xml_boundary_file" "$csv_boundary_file" "$mflow_file" "$dq_file"
}

testRunsWithPosixShell() {
    assertEquals "value" "$(/bin/sh ./ysh ".key_value.key" test/test.yml)"
}

testStandaloneExecutable() {
    standalone_dir=$(mktemp -d)
    cp ./ysh "$standalone_dir/ysh"
    result=$(cd "$standalone_dir" && printf 'key: value\n' | /bin/sh ./ysh '.key')
    assertEquals "value" "$result"
    rm -rf "$standalone_dir"
}

# shellcheck source=/dev/null
. ./test/shunit2
