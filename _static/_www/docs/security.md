# Security & limits

YAML.sh parses data and runs an explicit query program. YAML input is never evaluated as shell.

## Trust the query separately from the document

- Expressions never execute shell commands, open network connections, or load plugins.
- YAML tags never invoke application-specific object constructors.
- Environment access is limited to explicit `env`, `strenv`, and `envsubst` operators.
- File access is limited to explicit `load`, `load_str`, `load_base64`, and `load_props`; every read shares the input-byte ceiling.
- Dynamic `eval` compiles only YAML.sh expressions, shares the node ceiling, enforces a `32`-level recursion limit, and can be disabled independently.
- Check, diff, and in-place writes reject symlinks and duplicate inputs, evaluate source snapshots, and refuse detected live-file drift.
- Input bytes, graph nodes, and collection nesting depth have configurable ceilings.

Documents are data; queries are programs. A fixed query can inspect an untrusted document within configured resource limits. Do not assume an untrusted query is safe because it cannot launch a command: it can still inspect its inputs, use enabled ambient reads, and consume CPU and memory. YAML.sh is not a sandbox.

## Bound input

```sh
ysh \
  --max-input-bytes 1048576 \
  --max-nodes 20000 \
  --max-depth 80 \
  '.metadata.name' untrusted.yml
```

| Limit | Environment variable | Default | Protects against |
| --- | --- | --- | --- |
| `--max-input-bytes` | `YSH_MAX_INPUT_BYTES` | `16777216` (16 MiB) | Oversized files, streams, and `load*` reads |
| `--max-nodes` | `YSH_MAX_NODES` | `100000` | Documents, embedded codecs, or expressions creating too many graph and expression nodes |
| `--max-depth` | `YSH_MAX_DEPTH` | `256` | Excessively nested collections and parser recursion |

Ambient environment variables set these defaults unless overridden by the matching CLI flags. `YSH_SHUFFLE_SEED` likewise supplies the default integer seed for `shuffle` (defaulting to the launcher PID `$$`) unless overridden by `--shuffle-seed N`.

`eval()` enforces a separate fixed recursion depth limit of `32` nested calls, independent of `--max-depth`.

Set lower ceilings when the expected documents are small.

## Disable environment access

Expressions read environment variables only when they call an environment operator. Disable those operators when the query does not need them:

```sh
ysh --security-disable-env-ops '.services | length' config.yml
```

The flag makes `env`, `strenv`, and `envsubst` fail instead of returning an empty value.

## Treat queries as programs

Do not splice untrusted strings into a query. Pass data through YAML files or controlled environment variables instead:

```sh
# Avoid constructing syntax from data.
ysh ".users.$UNTRUSTED_NAME" config.yml

# Prefer a controlled variable value and a fixed expression.
USER_NAME="$UNTRUSTED_NAME" ysh '.users[strenv(USER_NAME)]' config.yml
```

Use `--security-disable-env-ops` when even that environment read is inappropriate.

## Disable file access and dynamic evaluation

Loads follow paths supplied by the query. Disable the entire class when local-file access is unnecessary:

```sh
ysh --security-disable-file-ops '.services | length' config.yml
```

The flag makes every `load*` operator fail without affecting the input files named on the command line. `load` parses YAML, `load_props` parses properties, `load_str` returns text, and `load_base64` decodes RFC 4648 text. Loaded content counts against `--max-input-bytes`.

`eval(EXPR)` treats its string as code in YAML.sh's expression language and caps nested `eval()` calls at depth `32`. Disable it unless dynamic expressions are required:

```sh
ysh --security-disable-eval "$QUERY" config.yml
```

For a query that needs no ambient reads or dynamic code, combine all three switches:

```sh
ysh \
  --security-disable-env-ops \
  --security-disable-file-ops \
  --security-disable-eval \
  "$QUERY" config.yml
```

This removes explicit ambient-read and dynamic-code capabilities, but it does not make an untrusted query safe.

## In-place writes

`--check`, `--diff`, and `-i` require one or more real files. YAML.sh snapshots and transforms the complete set before replacing anything, and replaces only files that actually change. `-i` stages its copies in private `.ysh-old.*` and `.ysh-new.*` directories beside the inputs and removes them when it finishes. It preserves permissions and refuses symlinks, duplicate paths, and newline-containing names. If a live input changes during the run, the operation aborts rather than overwriting it. A write failure or interrupt restores files already changed from the evaluated snapshots.

`--diff` prints changed values; treat its output like file contents. Use `--explain=json` when logs need paths and decisions without values. Add `--preserve-only` when regenerated presentation would be unsafe or too noisy to review.

Each file replacement is an atomic same-directory rename. A multi-file batch is not globally atomic or power-loss durable, and another process can still race after the final comparison. Keep normal backups and version control; write guards do not make a logically wrong query correct.

## Reporting a vulnerability

Do not open a public issue for an undisclosed vulnerability. Follow the repository [security policy](https://github.com/azohra/yaml.sh/security/policy).
