# Validate, patch & convert

Validate a document, apply a standard patch, generate a reviewable change set, or convert configuration formats with `ysh`.

## Validate before a script continues

```sh
ysh --schema service.schema.json '.' service.yml
```

A valid result continues to normal output. An invalid result exits non-zero with the first instance path and message:

```text
Error: schema validation failed at /service/port: number is above the maximum
```

Use expression operators when a pipeline needs inline validation or structured diagnostics:

```sh
ysh 'validate(load("service.schema.json"))' service.yml
ysh --json 'schema_errors(load("service.schema.json"))' service.yml
ysh -e 'schema_valid(load("service.schema.json"))' service.yml
```

`validate(SCHEMA)` passes valid nodes through unchanged or aborts with the first error. Each `schema_errors` entry contains `instancePath`, `schemaPath`, `keyword`, and `message`. Values are never copied into diagnostics.

The JSON Schema 2020-12 profile covers the core validation vocabulary: boolean schemas, `type`/`const`/`enum`, local `$ref` and `$defs`, composition and `if`/`then`/`else`, object and array shape keywords, string lengths and POSIX patterns, and numeric bounds and multiples. Remote and dynamic references are rejected, as are annotation-driven `unevaluated*` vocabularies.

## Apply JSON Patch

```sh
ysh --apply-patch deploy.patch.json --diff deploy.yml
ysh --apply-patch deploy.patch.json -i deploy.yml
```

All six RFC 6902 operations are supported: `add`, `remove`, `replace`, `move`, `copy`, and `test`. Paths use RFC 6901 JSON Pointer, including `~0`, `~1`, array indexes, and `-` append.

On YAML input, patches use the same comment-preserving edit path as expressions. Add `--preserve-only` to refuse changes that would require regeneration:

```sh
ysh --preserve-only --apply-patch deploy.patch.json -i deploy.yml
```

Apply RFC 7396 Merge Patch when an object-shaped overlay is clearer:

```sh
ysh --merge-patch production.merge.json --diff deploy.yml
```

## Generate a patch

```sh
ysh --json --generate-patch desired.yml '.' current.yml > change.json
```

Generation is deterministic. Mapping changes become ordered remove, replace, and add operations; changed sequences and unlike node kinds use a replace operation. Applying the generated patch reproduces the target graph.

The same operations are available inside expressions:

```sh
ysh --json 'pointer("/services/0/name")' config.yml
ysh --json 'apply_patch([{op:"replace",path:"/replicas",value:3}])' deploy.yml
ysh --json 'merge_patch({debug:null,release:{channel:"stable"}})' config.yml
ysh --json 'diff_patch({name:"desired"})' current.yml
```

## Combining contract flags

When contract flags are combined on one command line, YAML.sh runs them in a fixed order on each query result:

1. Evaluate the query expression.
2. Apply `--apply-patch` (RFC 6902).
3. Apply `--merge-patch` (RFC 7396).
4. Validate the resulting document with `--schema`.
5. Diff the resulting document against the target with `--generate-patch`.

This lets one command patch a document, validate the patched result, and write or diff it only if the schema passes.

## Read and write other configuration formats

Input format is inferred from a filename or selected explicitly:

```sh
ysh '.database.port' config.toml
ysh -p ini -o yaml '.' app.conf
ysh -p xml -o json '.catalog.item' catalog.xml
ysh -o toml '.service' config.yml
```

| Format | Supported profile |
| --- | --- |
| TOML 1.0 | Tables, dotted keys, arrays, inline tables, array tables, strings, integers, floats, booleans, and date/time values. |
| INI | Global scalar keys and nested dotted sections. Values stay strings; duplicate keys fail. |
| XML | One data root; attributes become `+@name`, text becomes `+content` beside children, and repeated elements become arrays. Names and XML 1.0 characters are checked; DTDs and custom entities are disabled. |

The TOML parser rejects invalid syntax. Its portable byte-level boundary excludes bare CR, NUL, invalid UTF-8, and UTF-16 cases that some AWK hosts cannot expose reliably after record decoding.

Non-YAML formats are semantic codecs, not presentation-preserving editors. Mixed XML text/child ordering is not retained. Convert or query one document at a time; use YAML input for in-place editing, comments, and source preservation.
