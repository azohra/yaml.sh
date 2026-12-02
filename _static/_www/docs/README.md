# YAML in shell. No, really.

YAML.sh queries, transforms, validates, and edits YAML in one readable POSIX shell file with portable AWK inside. Common edits keep the comments and formatting around them.

```sh
ysh '.books[] | select(.read) | .title' reading.yml
ysh --preserve-only --diff '.theme = "midnight"' settings.yml
ysh --schema settings.schema.json '.' settings.yml
```

## Documentation map

- [Install & quick start](getting-started.md) — install the single file and run your first queries and edits.
- [Recipes](recipes.md) — copyable commands for common configuration tasks.
- [Query language](queries.md) — paths, streams, filters, construction, updates, codecs, and context.
- [Operator reference](operators.md) — signatures, accepted inputs, and boundaries for every operator.
- [Editing files & documents](documents.md) — document streams, previewing changes, preservation rules, and multi-file writes.
- [Output formats](output.md) — value, JSON, YAML, TOML, INI, XML, metadata, AST, events, and `--explain`.
- [Validate, patch & convert](contracts.md) — JSON Schema, RFC 6902 JSON Patch, RFC 7396 Merge Patch, and non-YAML formats.
- [YAML support](yaml-support.md) — accepted YAML syntax, type resolution, and parser boundaries.
- [yq compatibility](yq-compatibility.md) — what carries over from yq and where the two tools diverge.
- [Security & limits](security.md) — resource ceilings, ambient environment variables, disable switches, and write behaviour.
- [How it works](internals.md) — architecture from the shell launcher through the AWK graph and source-edit compiler.
- [Development](development.md) — source layout, checks, and portability rules.
- [Migration](migration.md) — moving scripts from the pre-v1 interface.

## Capabilities at a glance

- **Query and transform.** Navigate paths, pipes, filters, reducers, construction, and updates across files and YAML documents.
- **Edit carefully.** Preview changes with `--check` or `--diff`; add `--preserve-only` when comments and formatting must stay intact.
- **Validate, patch, and convert.** Apply JSON Schema, JSON Patch, and Merge Patch, or convert between YAML, JSON, TOML, INI, and XML; expression codecs also cover properties, CSV, TSV, Base64, URI, and shell quoting.
- **Inspect input.** Print node types, expanded tags, source lines, parser events, the AST, or a value-free explanation of an edit.

Unsupported syntax fails with an error rather than returning a plausible guess.

## Open the hood

```sh
ysh --events config.yml
ysh --ast config.yml
ysh --explain=json --diff '.image.tag = "stable"' services/*.yml 2>changes.jsonl
```

Start with [how it works](internals.md) to trace a document through parsing, evaluation, output, and source edits.
