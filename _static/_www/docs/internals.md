# How it works

YAML.sh ships as one shell script, combining a semantic node graph, a source-preservation compiler, and a batch file coordinator.

```text
/bin/sh CLI
    ↓
AWK scanner + indentation parser
    ↓
YAML node graph
    ↓
alias + merge resolver
    ↓
expression parser
    ↓
node-stream evaluator
    ↓
source-edit compiler or value / JSON / YAML / metadata / AST / events
```

## The shell layer

The `/bin/sh` launcher handles arguments, input, output mode, and batch edits. It snapshots every source beside the original, copying each directory's inputs together, evaluates those stable bytes, and prepares each transformed candidate once. `--check`, `--diff`, and `-i` inspect or commit that same plan. Net-zero candidates are removed before reporting or replacement.

Live inputs are compared with their snapshots after evaluation and again before commit; each changed target is checked immediately before replacement. A mismatch aborts without overwriting the external change. The snapshots are also the rollback material, so a failed batch restores what the query actually read. Each sibling rename is atomic, but the complete multi-file sequence is not one globally atomic filesystem operation.

A bounded embedded AWK renderer produces unified diffs without adding a runtime dependency.

Embedded AWK programs arrive through here-documents, avoiding small `ARG_MAX` limits in minimal systems. Query text travels through the POSIX environment so AWK never rewrites backslashes before lexing interpolation or regex syntax.

The development sources are split into three parts:

```text
src/ysh.sh       portable CLI launcher and batch edit coordinator
src/awk/*.awk    ordered parser, graph, query, validation, and source modules
src/diff.awk     bounded unified-diff renderer
```

The build concatenates the ordered AWK modules into the released `ysh` file. The module boundaries are for development; the released script starts one AWK process with one shared graph.

## The parser and fast path

Block YAML lines that need no lookahead go through one fast path, `parse_common_line` in `src/awk/22-yaml-parser.awk`: mapping headers, sequence entries, block scalar bodies, and plain, quoted, or single-line flow values, with or without a trailing comment. It must build the same graph as `process_line`, which handles everything it declines. An explicit indentation stack tracks active container and list contexts in `O(1)` amortized steps rather than scanning open indentation levels. Plain mapping keys stay strings directly instead of allocating temporary key nodes.

Anchors, aliases, tags, directives, explicit keys, nested or multiline flow collections, and multiline scalars take the general path.

## The node graph

AWK arrays store node properties by numeric ID:

```text
node_kind[12]  = mapping
node_kind[13]  = scalar
node_value[13] = true
node_type[13]  = bool
node_line[13]  = 8
```

Mapping and sequence edges are separate arrays. Alias nodes point to an anchored target instead of copying paths. Tags, styles, source positions, and scalar types stay attached to nodes.

The graph arrays are sparse by default. `BEGIN` inspects the query and CLI flags before reading input to determine whether source positions, styles, parent edges, or writable parent pointers on scalar leaves are needed. Empty `node_tag`, `node_anchor`, and `node_style` fields are omitted altogether, and document-wide flags (`has_any_alias`, `has_any_merge`, `has_any_tag`, `has_any_anchor`, `has_any_style`, `has_any_comment`) let the resolver, evaluator, and emitters skip unused lookups. Duplicate-key detection checks `mapping_direct` directly (and `mapping_merge_seen` only when `<<:` is present).

This representation supports empty collections and removes ambiguity between a literal key named `a.b` and the query `.a.b`.

## Merge resolution

Merge entries stay marked edges in the graph. Lookup checks explicit entries first, then merge sources in declaration order. A collection pass produces the effective mapping keys for JSON output while preserving the same precedence.

## Expression streams

The expression parser builds an operator tree with explicit precedence for streams, lexical binding and `ref`, pipes, assignment, alternatives, booleans, comparisons, arithmetic, and traversal. Evaluation passes numbered streams of node references between operators. `ref` variables hold node identity, while `as` variables hold a copy whenever the rest of the query can change the document; dynamic indexes evaluate computed keys; reducers repeatedly bind an item while feeding an accumulator through the update expression. Utility dispatch isolates codecs, guarded loads, dynamic evaluation, and shuffle from the core traversal and update path.

Because streams contain node IDs rather than copied values, type, tag, source line, alias identity, parentage, and merge behaviour survive a pipeline. Assignments replace the selected graph nodes; missing mapping paths use attachable placeholders. Computed booleans, strings, numbers, constructed collections, and key lists are represented as temporary graph nodes and use the same output path as parsed YAML.

Hot traversal operators (`pipe`, identity, key lookup, and single-key `select`) execute inline in the evaluator. When a `map(...)` body distributes across items, the evaluator runs the whole item stream in one pass rather than allocating a fresh stream per item, and read-only queries share existing nodes directly instead of cloning them when the query cannot mutate them. Predicates and key projections (`sort_by`, `min_by`, `max_by`, `group_by`, `unique_by`) evaluate directly against a single node without intermediate streams.

The JSON and YAML string decoders create nodes through the same graph limits as file input; properties and delimited codecs have strict, bounded parsers of their own. `eval` compiles a string with the normal expression-node ceiling and a 32-level recursion guard. `load*` routes every local read through one byte-limited, policy-controlled function.

## Bounded scanning across AWK engines

On macOS BSD AWK (`one-true-awk`), `substr(s, i, 1)` scans from byte one in `O(i)` even under `LC_ALL=C`. A character-by-character loop over a long string therefore degrades to `O(N²)`, and re-scanning a growing multiline buffer degrades to `O(N³)`.

To keep performance linear across every supported AWK without leaving POSIX AWK, long inputs in the JSON, XML, CSV/TSV, flow-YAML, quoted-scalar, Base64, URI, and emitter paths are binary-split into chunks of at most 512 bytes (`codec_slice_chunks_into`), scanned through bounded sliding windows, and reassembled pairwise (`codec_join_chunks`). Multiline flow collections and quoted scalars update their delimiter state incrementally one line at a time, and multiline flow source positions are stored as line spans searched by binary search rather than per-character maps.

The semantic emitter walks the graph and produces stable block YAML. The source layer separately records node ownership and spans. After the query finishes, it compiles replacements, insertions, deletions, and moves into a non-overlapping plan. This covers scalar tokens, single- and multiline flow collections, block scalars, block records, full-line comments, and mapping or sequence reorders while retaining properties and attached comments. Other mutations use the semantic emitter, or fail before candidate output when `--preserve-only` is active.

The compiler runs late on purpose. A query can touch the same node several times; only the final graph and the final source plan determine candidate bytes. `--diff`, `--check`, and `-i` then consume that same candidate.

## Diagnostics

Use the two structural outputs while developing:

```sh
ysh --ast input.yml
ysh --events input.yml
```

`--ast` is the storage view. `--events` is the parser-style structural view. Neither is a public serialization format intended for feeding back into YAML.sh.

## Why AWK

AWK provides portable text processing, associative arrays, recursion, and a small enough runtime model to ship the complete implementation as readable source. The constraint stays visible in the implementation instead of hiding behind another runtime.
