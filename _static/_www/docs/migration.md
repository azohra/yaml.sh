# Upgrade between major versions

## From v1 to v2

Version 2 makes everyday queries behave as they do in yq. Check scripts for these changes:

| Query | v1 | v2 |
| --- | --- | --- |
| `ysh '.server' config.yml` | Compact JSON | YAML. Use `--json` for the v1 output. |
| `.price += .tax` | Looked for `tax` inside `price` | Adds the top-level `tax`. To read from the selected node, use `.price \|= . + .tax`. |
| `.a as $x \| .a = 9 \| $x` | 9 | The original value. Use `ref` to follow later changes. |
| `.m as $x \| $x.k = "new"` | Changed the document | Changes only `$x`. Use `.m ref $x` to change the document. |
| `.names[.author]` | Looked for `author` inside `names` | Uses the top-level `author`. |
| `.name == "go*"` | Compared a literal `*` | `*` and `?` match as wildcards. Use `test("^go[*]$")` for a literal match. |
| `.list[5] = "x"` past the end | Did nothing | Fills the gap with `null`. |
| `.a = (.list[] \| select(false))` | Set `a` to `null` | Changes nothing. |
| `explode(.section)` | Returned only `section` | Expands it and returns the whole document. It fails if an alias elsewhere needs an anchor inside. |

Output also changes in these cases:

- TOML, INI, and XML input prints mappings and sequences as YAML. JSON input still prints them as JSON.
- `---` separates a mapping or sequence from the results around it. Scalars still print one per line.
- An alias whose anchor is outside the printed value prints as the value it refers to.
- `--generate-patch` prints its JSON Patch as JSON, with or without `--json`.

Regenerated YAML now writes a mapping inside a sequence as `- name: api`, not with a line break after the `-`.

## From v0.x to v1

Version 1 breaks the old CLI on purpose. v0.x transpiled YAML into a flat text representation, which prevented real structure, types, and comment-preserving edits.

### File queries

```sh
# v0.x
ysh -f config.yml -Q 'server.host'

# v1
ysh '.server.host' config.yml
```

### Standard input

```sh
# v0.x and v1 both accept standard input,
# but v1 uses the query as the positional argument.
generate-config | ysh '.server.host'
```

### Collections

```sh
# v0.x
ysh -f config.yml -l 'services'

# v1
ysh '.services' config.yml
```

Version 2 emits a selected collection as YAML. Use `--json` for JSON.

### Source lines and types

```sh
# v0.x
ysh -f config.yml --line 'server.host'

# v1
ysh --line '.server.host' config.yml
```

```sh
ysh --type '.server.port' config.yml
```

### Multiple documents

The chainable `--next` operation is replaced with direct indexing:

```sh
# v0.x
data=$(ysh -f stream.yml)
ysh -T "$data" --next -Q 'name'

# v1
ysh --document 1 '.name' stream.yml
```

### Removed interface

The following v0.x flags are not accepted in v1:

- `-f`, because the input file is positional.
- `-T`, because the transpiled representation is gone.
- `-q` and `-Q`, because the positional query replaces them.
- `-s`, `-l`, `-L`, and `-c`, because node selection uses one query grammar. The old `-I` meaning is gone; `-I N` now controls YAML indentation.
- The v0.x meaning of `-i`. YAML.sh now uses `-i` for in-place updates, with atomic same-directory replacement and comment-preserving edits.
- `--next`, because `--document N` addresses a document directly.

If a script depends on v0.x behaviour, pin `v0.4.0` while migrating.
