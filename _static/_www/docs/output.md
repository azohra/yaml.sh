# Output formats & inspection

The same query can return a value, JSON, YAML, TOML, INI, XML, a node type, its expanded tag, or its source line.

## Default output

Scalars print as plain text:

```sh
ysh '.server.host' config.yml
# localhost
```

Mappings and sequences print as YAML, keeping their comments and flow or block style:

```sh
ysh '.services[0]' config.yml
# name: api
# port: 8080 # public
```

An alias whose anchor is outside the selection is printed as the value it refers to, so what you see is always complete on its own. JSON input (`-p json` or a `.json` file) prints mappings and sequences as compact JSON instead.

Expressions may return more than one node. Scalars are written one per line, and `---` separates a mapping or sequence from the results around it:

```sh
ysh '.services[] | select(.enabled) | .name' config.yml
# api
# web
```

## JSON

Use `--json`, `-o json`, `-o=json`, or `--output-format=json`:

```sh
ysh -o json '.service' config.yml
```

Recognized nulls, booleans, integers, and finite floats become native JSON values. Strings, timestamps, and application-tagged scalars become JSON strings. Non-finite YAML floats are quoted because JSON has no equivalent value.

## YAML

Mappings and sequences are already YAML by default. Use `-y`, `-o yaml`, `-o=yaml`, or `--output-format=yaml` to write every result as YAML, including quoted scalars and results from JSON input:

```sh
ysh -o yaml '.release' config.json
```

Every result is separated with `---`, producing a valid YAML stream. Anchors, aliases, tags, and merge edges are emitted when they still exist in the selected graph.

Set YAML indentation from 1 through 9 spaces with `-I N` or `--indent=N`. Use `--unwrap-scalar=false` when default output should retain a scalar's YAML quoting, tag, and line comment.

The emitter is semantic. It uses a stable layout while retaining recorded head, line, and foot comments plus supported scalar and collection styles. Blank lines, spacing, directive spelling, and exact scalar formatting are not reconstructed unless a source edit owns that presentation.

In-place edits use the original source when a change has a safe, non-overlapping edit plan. See [editing files & documents](documents.md) for the preservation matrix, strict mode, and multi-file write behaviour.

## TOML, INI, and XML

Use `-o toml`, `-o ini`, or `-o xml` for semantic conversion:

```sh
ysh -o toml '.service' config.yml
ysh -p toml -o yaml '.' config.toml
ysh -p xml -o json '.' catalog.xml
```

TOML and INI require a mapping root. XML requires one root-element mapping and uses the `+@attribute` / `+content` shape. These emitters do not reconstruct comments or original layout. See [validate, patch & convert](contracts.md) for exact boundaries.

## Type

```sh
ysh --type '.release.date' config.yml
# timestamp
```

Possible reports are:

| Node | Types |
| --- | --- |
| Collections | `mapping`, `sequence` |
| Scalars | `string`, `null`, `bool`, `int`, `float`, `timestamp`, `tagged` |

Type recognition never changes the default text returned for a scalar.

## Tag

```sh
ysh --tag '.widget' config.yml
# tag:example.com,2026:widget
```

Standard `!!` tags and handles declared with `%TAG` are expanded. Application constructors are not executed.

## Source line

```sh
ysh --line '.server.host' config.yml
# 3
```

For an alias selection, the reported line is the alias occurrence. Type, tag, and value output resolve through the alias target.

Computed expression values such as comparison results, `length`, `keys`, `kind`, and literals have source line `0` because they do not occur in the YAML stream.

## AST

`--ast` prints the node table and its edges:

```sh
ysh --ast config.yml
```

The output includes node IDs, kinds, scalar values and types, tags, anchors, alias targets, source lines, mapping keys, indexes, and merge markers.

## Events

`--events` prints a parser-style view:

```sh
ysh --events config.yml
```

This is useful while extending the parser or reducing an unexpected input to a minimal test case.

## Explain an edit

`--explain` leaves normal output on stdout and reports evaluation behaviour on stderr:

```sh
ysh --explain -i '.image.tag = "stable"' deploy.yml
```

The report includes parsed and generated node counts, result and mutation counts, mutation paths (up to 20 in plain text), `presentation` (`preserved` or `regenerated` in `-i`, `--check`, and `--diff`, or `not-requested` outside edit modes), and the compiled `source_edits` count. Values are omitted.

Use `--explain=json` for JSON Lines, with one value-free audit record per input:

```sh
ysh --explain=json -i '.image.tag = "stable"' services/*.yml 2>changes.jsonl
```

During `-i`, `--check`, and `--diff` transactions, `--explain=json` also appends `"changed": true` or `"changed": false` to each record. A mutate-then-revert expression may record mutations while `"changed"` stays `false`.

For `eval-all`, `parsed_nodes`, results, and mutations belong to each input; `generated_nodes` covers the complete batch because the query runs once across the combined stream.

In `-i` mode, reports are emitted only after every file is written. An aborted or rolled-back batch emits an error and no audit records.

Add `--check` to run the same transformation without writing or printing diffs. Under `--explain=json`, `--check` suppresses its text summary so stderr stays pure JSON Lines; exit status reports `0` when clean, `1` when files would change, or `2` on error.

Use `--diff` to put the unified diff on stdout while keeping the value-free explanation on stderr:

```sh
ysh --diff --explain=json '.image.tag = "stable"' services/*.yml 2>changes.jsonl
```

Unlike the explain record, a diff contains the changed values.
