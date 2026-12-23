# Coming from yq

YAML.sh uses familiar yq-style paths, pipes, filters, construction, and assignment. Many everyday expressions transfer directly; YAML.sh is not a drop-in replacement for every yq program or CLI flag.

## Expressions that usually transfer

```sh
ysh '.services[].name' config.yml
ysh '.services[] | select(.enabled) | .name' config.yml
ysh '.image.tag = "stable"' config.yml
ysh '.metadata | with_entries(.value |= upcase)' config.yml
```

The closest overlap covers:

- paths, indexes, optional and recursive traversal, pipes, unions, and sequence and string slices;
- filters, scalar comparisons, boolean operators, defaults, and error guards;
- arrays, objects, variables, reducers, assignment, deletion, scoped updates, and deep merges;
- mapping and sequence helpers for entries, sorting, grouping, uniqueness, selection, and reshaping;
- environment values, file and document context, aliases, anchors, tags, styles, and comments;
- multi-document and multi-file evaluation, including writable `eval-all`.

Check the [operator reference](operators.md) before moving a large expression. A familiar operator name may accept a deliberately smaller set of inputs.

## Important differences

| Area | YAML.sh behaviour |
| --- | --- |
| Reads during an update | The right side of `=` and `+=` is read once, before anything changes. `(.a, .b) = (.b, .a)` swaps the two values, and each result of `.items[] \| .a += .b` uses its own `b`. |
| Lookups inside a pipe | In `. as $r \| .m \| $r.n[.key]`, `.key` is read from the current value, `.m`. |
| Missing values | A missing scalar prints an empty line, where yq prints `null`. |
| Paths that cannot exist | Assigning below a scalar, or before the start of a sequence, is an error. |
| Anchors | `-i` refuses an edit that would leave an alias without its anchor. `explode(PATH)` refuses to expand an anchor that an alias elsewhere uses. |
| Saving part of a document | `-i` refuses a query such as `.image` or `.items \| sort`, where yq replaces the whole file with that part. |
| Multiple results | `---` separates mappings and sequences, so that several results are still valid YAML. |
| Aliases in output | An alias whose anchor is outside the selection prints as its value rather than as `*name`. |
| Input formats | TOML, INI, and XML input print as YAML unless `-o` asks for another format. |
| Sorting | `sort` and `sort_by` order numbers numerically and strings in ASCII byte order; `sort_keys` orders mapping keys in ASCII byte order. `sort_keys(PATH)` returns the sorted value, where yq returns the whole input. |
| Regular expressions | `test` and global `sub` use the host AWK's POSIX ERE engine. Flags, capture objects, and replacement backreferences are not supported. |
| Date and time | Date/time query operators are not implemented. TOML date/time values can still be decoded and encoded. |
| XML | XML is a data codec with DTDs and custom entities disabled and a documented `+@attribute` / `+content` shape, not XPath or yq's full XML flag surface. |
| Other formats | TOML, INI, and XML are semantic one-document codecs. Presentation-preserving in-place edits are YAML-only. |
| System execution | Expressions never launch commands or open network connections. |
| CLI surface | YAML.sh does not reproduce yq's colour, shell-completion, XML-tuning, or complete format-specific flag surface. |

If a form is absent from the [query guide](queries.md) and [operator reference](operators.md), treat it as unsupported even when a nearby yq form works.

## What is specifically YAML.sh

YAML.sh ships as one readable POSIX shell file with portable AWK inside.

For in-place YAML edits, `--diff`, `--check`, and `-i` use the same prepared candidate. Common changes preserve comments and unrelated formatting, while `--preserve-only` turns preservation into a hard error when regeneration would be needed. Multi-file edits are prepared from snapshots before writing and refuse files that change during the run. See [editing files & documents](documents.md) for the exact behaviour.

`--ast` and `--events` expose how YAML was parsed. Input size, graph size, and nesting have configurable limits, and environment access, query-selected file reads, and dynamic evaluation can be disabled separately.

Use yq when a script needs its complete language, flags, packaging, or ecosystem. Use YAML.sh when a single portable shell file, YAML-preserving edits, or an inspectable parser is what you want.
