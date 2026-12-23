# Operator reference

This page lists every YAML.sh expression operator with its signature and accepted inputs. The [query guide](queries.md) explains each family with examples.

## Select and combine

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| Paths | `.`, `.name`, `.["name"]`, `.[INDEX]`, `.[EXPR]` | Mapping keys (string) or sequence indexes (positive or negative integer); missing keys and out-of-range indexes evaluate to `null` |
| Slices | `.[START:END]`, `.[START:]`, `.[:END]` | Sequences or strings; zero-based, end-exclusive integer bounds (negative counts from end) |
| Traversal | `.[]`, `?`, `..` | `.[]` iterates sequences or mapping values; `?` suppresses errors and `null` on incompatible node kinds; `..` walks any node and its descendants |
| Streams | `LEFT \| RIGHT`, `A, B`, `[EXPR]`, `empty` | Any stream; `empty` produces zero results |
| Filter | `select(COND)`, `filter(COND)`, `first`, `first(COND)` | `select` filters any stream; `filter` and `first` accept sequences or mappings (`filter` returns a sequence; `first` returns the first item or first match) |
| Defaults | `LEFT // RIGHT` | Any stream; evaluates `RIGHT` lazily when `LEFT` is absent, `null`, or `false` |
| Logic | `and`, `or`, `not`, `any`, `all`, `any_c(COND)`, `all_c(COND)` | `and`/`or`/`not` take any value (`null` and `false` are falsey); `any`/`all`/`any_c`/`all_c` require a sequence |
| Compare | `==`, `!=`, `>`, `>=`, `<`, `<=` | Equality compares scalars (collections are not structurally equal); `*` and `?` in a string on the right of `==` or `!=` are wildcards; ordering compares two numbers or two strings |
| Variables | `as $name`, `ref $name`, `reduce EXPR as $v (INIT; UPDATE)`, `EXPR as $v ireduce (INIT; UPDATE)` | Any stream; `as` keeps the value it was given, `ref` binds a writable path reference |
| Context | `path`, `parent`, `root`, `key`, `line`, `column`, `tag` | Any node (`key` and `parent` emit nothing at the root; generated nodes report line and column `0`) |
| Input context | `filename`, `fileIndex`, `documentIndex` | Any node in single-file, multi-file, or `eval-all` streams |

## Build and update

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| Construct | `[EXPR]`, `{k: v}`, `{(EXPR): v}` | Any input; computed object keys require a scalar |
| Assign | `=`, `\|=`, `+=`, `-=`, `*=`, `/=`, `%=` | Selectable paths, variables bound with `ref`, or writable properties |
| Delete | `del(PATH)`, `delpaths(PATHS)` | Mapping keys or sequence indexes; `delpaths` takes a sequence of path arrays |
| Paths | `setpath(PATH; VALUE)` | Mapping or sequence root; `PATH` is a sequence of string keys and non-negative integer indexes |
| Scoped update | `with(PATH; UPDATE)` | Applies `UPDATE` to selected targets and returns the outer node |
| Arithmetic | `+`, `-`, `*`, `/`, `%` | Numbers; `+` also concatenates two strings or sequences, shallow-merges mappings, and treats `null` as identity; `/` and `%` reject zero |
| Merge mappings | `*`, `*+`, `*d`, `*?`, `*n` | Two mappings (or two sequences with `*+` / `*d`); modifiers combine (e.g., `*?+`) |
| YAML properties | `tag`, `anchor`, `alias`, `style`, `head_comment`, `line_comment`, `foot_comment` | Read or assign (`PATH prop = VALUE`); scalar styles: `""`, `plain`, `single`, `double`, `literal`, `folded`; collection styles: `""`, `flow` |
| Alias materialization | `explode(PATH)` | Any node; expands aliases and merge keys under `PATH` and returns the input |

Updating through an alias or inherited merge value follows the shared YAML node. Anchor renames keep referring aliases valid. Invalid or recursive alias construction fails.

## Collections

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| Size and keys | `length`, `keys`, `has(KEY)`, `kind`, `type` | `length`: mappings, sequences, scalars, `null` (`0`); `keys`: mappings or sequences; `has`: mapping keys or non-negative integer sequence indexes; `kind`/`type`: any node |
| Transform | `map(EXPR)`, `map_values(EXPR)` | Sequences or mappings (`map` always returns a sequence; `map_values` preserves the collection kind) |
| Entries | `to_entries`, `from_entries`, `with_entries(EXPR)` | `to_entries`/`with_entries`: mappings or sequences; `from_entries`: sequence of `{key, value}` mappings |
| Order | `sort`, `sort_by(EXPR)`, `sort_keys(EXPR)`, `reverse`, `shuffle` | `sort`/`sort_by`/`reverse`/`shuffle`: sequences; `sort_keys`: targeted mapping or recursive `sort_keys(..)` |
| Group and deduplicate | `group_by(EXPR)`, `unique`, `unique_by(EXPR)` | Sequences; grouping and deduplication match structural fingerprints |
| Extrema | `min`, `max`, `min_by(EXPR)`, `max_by(EXPR)` | Sequences; empty sequences emit no result |
| Subset | `pick([KEYS])`, `omit([KEYS])` | Mappings (sequence of string keys) or sequences (sequence of integer indexes) |
| Reshape | `flatten`, `pivot`, `array_to_map`, `add` | `flatten`: recursive over sequences; `pivot`: sequence of sequences or mappings; `array_to_map`: sequence to zero-based string-keyed mapping; `add`: sequence of numbers, strings, sequences, or mappings (skips `null`; empty returns `null`) |
| Documents | `split_doc` | Any stream; explicit and idempotent (YAML streams are already separated with `---`) |

`sort`, `sort_by`, `min`, `max`, `min_by`, and `max_by` rank values as `null` < booleans < numbers (numeric order) < strings (ASCII byte order) < sequences < mappings. `sort_keys` orders mapping keys in ASCII byte order. It sorts the document itself, so `ysh -i 'sort_keys(..)'` sorts a file, and it returns the values it sorted. Supply `--shuffle-seed N` (or `YSH_SHUFFLE_SEED`) for reproducible `shuffle` runs.

## Strings and regular expressions

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| Case and whitespace | `upcase`, `downcase`, `trim` | Strings |
| Convert | `to_string`, `to_number` | `to_string`: any node (scalars to text, collections to YAML); `to_number`: decimal integer or float string |
| Split and join | `split(DELIM)`, `join(DELIM)` | `split`: string with scalar delimiter; `join`: sequence of scalars with scalar delimiter |
| Match and replace | `contains(SUBSTR)`, `startswith(PREFIX)`, `endswith(SUFFIX)`, `test(PATTERN)`, `sub(PATTERN; REPLACEMENT)` | Strings; `test` and global `sub` use the host AWK's POSIX extended regular expressions |
| Compose | `"value: \(EXPR)"` | Interpolates the first scalar result of `EXPR` |

Regex flags, capture objects, and replacement backreferences are not supported. Strings also support `.[START:END]` slices.

## Environment, files, and dynamic expressions

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| Environment | `env(NAME)`, `strenv(NAME)`, `envsubst`, `envsubst(OPTS)` | `env` parses YAML from an existing variable; `strenv` returns a string (`""` if unset); `envsubst` expands strings with optional `nu`, `ne`, `ff` (`ff` accepted for `yq` compatibility) |
| Local files | `load(PATH)`, `load_str(PATH)`, `load_base64(PATH)`, `load_props(PATH)` | Scalar file path; shares `--max-input-bytes` |
| Dynamic expression | `eval(EXPR)` | String containing a YAML.sh expression; recursion depth limit `32` |
| Abort | `error(MESSAGE)` | Scalar message; aborts evaluation immediately |

Environment access, query-selected file reads, and dynamic evaluation can be disabled independently. See [security & limits](security.md).

## Encode and decode

| Format | Decode (string → node) | Encode (node → string) | Notes |
| --- | --- | --- | --- |
| YAML | `from_yaml`, `@yamld` | `to_yaml`, `to_yaml(INDENT)`, `@yaml` | `INDENT` is `1` through `9` (default `2`) |
| JSON | `from_json`, `@jsond` | `to_json`, `to_json(INDENT)`, `@json` | `@json` is compact (`indent=0`); `to_json` defaults to 2-space pretty JSON with trailing newline (`INDENT` `0` through `9`) |
| TOML | `from_toml`, `@tomld` | `to_toml`, `@toml` | Mapping root; TOML 1.0 data profile |
| INI | `from_ini`, `@inid` | `to_ini`, `@ini` | Mapping root; scalar string values |
| XML data | `from_xml`, `@xmld` | `to_xml`, `@xml` | Single root-element mapping; `+@attr` / `+content` shape |
| Properties | `from_props`, `@propsd` | `to_props`, `@props` | Dotted keys; decoded values are strings |
| CSV | `from_csv`, `@csvd` | `to_csv`, `@csv` | Header row on decode; sequences of mappings or scalars |
| TSV | `from_tsv`, `@tsvd` | `to_tsv`, `@tsv` | Tab-delimited equivalent of CSV |
| Base64 | `@base64d` | `@base64` | String input; RFC 4648 |
| URI | `@urid` | `@uri` | String input; percent-encoding |
| Shell text | — | `@sh` | String input; POSIX single-quoted token |

TOML, INI, and XML follow documented data profiles. See [validate, patch & convert](contracts.md).

## Configuration operations

| Job | Forms | Accepted inputs |
| --- | --- | --- |
| JSON Pointer | `pointer(PTR)` | Any node and an RFC 6901 pointer string |
| JSON Patch | `apply_patch(OPS)`, `diff_patch(TARGET)` | RFC 6902 patch array (`apply_patch`) or target node (`diff_patch`) |
| Merge Patch | `merge_patch(OVERLAY)` | Any node and an RFC 7396 merge patch value |
| JSON Schema | `validate(SCHEMA)`, `schema_valid(SCHEMA)`, `schema_errors(SCHEMA)` | Any node and a local schema node; `validate` returns the node or aborts with the first error |

## Boundaries

Expressions never execute commands, open network connections, or load plugins; those are permanent security boundaries. Date/time operators, regex capture objects and flags, replacement backreferences, and application-specific YAML tag constructors are not implemented. XML is available with DTDs and custom entities disabled; it is not an XPath or XML application runtime. See [yq compatibility](yq-compatibility.md) when translating an existing yq program.
