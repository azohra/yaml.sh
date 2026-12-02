# Recipes

Start from the task. Every example uses the released `ysh` file and ordinary YAML input.

## Read one value

```sh
ysh '.server.port' config.yml
```

Scalar output is unquoted by default; `-r` states that intent explicitly:

```sh
host=$(ysh -r '.server.host' config.yml)
```

## Select matching entries

```sh
ysh '.services[] | select(.enabled) | .name' config.yml
ysh '.services | filter(.port >= 8000) | map(.name)' config.yml
```

Add `-e` when an empty, null, or false result should fail a shell script:

```sh
ysh -e '.services[] | select(.name == "api")' config.yml >/dev/null
```

## Change a file safely

Preview the exact write first:

```sh
ysh --diff '.image.tag = "stable"' deploy.yml
```

Exit status is `0` when clean, `1` when files would change, and `2` on invalid input or an invalid query. Use `--check` when you do not need a diff: it writes nothing, omits diffs, prints a short change summary to stderr (suppressed under `--explain=json`), and uses the same `0`/`1`/`2` exit codes. Then write the update:

```sh
ysh -i '.image.tag = "stable"' deploy.yml
```

`-i` refuses symlinks and replaces files only after every document succeeds.

Fail instead of reformatting when comments and layout must stay intact:

```sh
ysh --preserve-only --diff '.image.tag = "stable"' deploy.yml
ysh --preserve-only -i '.image.tag = "stable"' deploy.yml
```

The command fails rather than falling back to regenerated YAML. See [editing files & documents](documents.md) for the preservation matrix and multi-file write behaviour.

Apply the same checked edit to several files:

```sh
ysh --check '.image.tag = "stable"' services/*.yml
ysh --diff '.image.tag = "stable"' services/*.yml
ysh --explain=json -i '.image.tag = "stable"' services/*.yml 2>changes.jsonl
```

Every candidate is prepared before the first replacement. The JSON Lines report records paths and decisions without changed values.

Require an invariant before changing anything:

```sh
query='with(.kind; select(. == "Deployment") or error("expected Deployment")) | .spec.replicas = 3'
ysh --diff "$query" deploy.yml
ysh -i "$query" deploy.yml
```

`error(MESSAGE)` aborts the entire command. Boolean `and` and `or` short-circuit, so the error runs only when its guard fails.

## Set values from the environment

`strenv` always creates a string. `env` parses the variable as YAML.

```sh
IMAGE_TAG=stable ysh -i '.image.tag = strenv(IMAGE_TAG)' deploy.yml
LIMITS='{cpu: 2, memory: 512Mi}' ysh '.resources = env(LIMITS)' deploy.yml
```

Disable environment operators when expressions should not read ambient variables:

```sh
ysh --security-disable-env-ops '.services | length' config.yml
```

## Decode embedded configuration

```sh
ysh '.payload | from_json | .services[] | select(.enabled)' config.yml
ysh '.embedded | from_yaml | .image.tag' config.yml
ysh '.rows | @csv' config.yml
```

The expression surface covers JSON, YAML, TOML, INI, XML, properties, CSV, TSV, Base64, URI, and shell text. See the [query guide](queries.md#encode-decode-evaluate-and-load) for the exact forms.

## Validate and patch configuration

Gate a document with a local schema:

```sh
ysh --schema service.schema.json '.' service.yml
```

Preview and apply an RFC 6902 patch while keeping comments and layout intact:

```sh
ysh --apply-patch change.json --preserve-only --diff service.yml
ysh --apply-patch change.json --preserve-only -i service.yml
```

Generate a patch from two documents:

```sh
ysh --json --generate-patch desired.yml '.' current.yml > change.json
```

See [validate, patch & convert](contracts.md) for Merge Patch, `validate`, structured schema errors, combined-flag order, and direct TOML/INI/XML conversion.

## Load local configuration

```sh
ysh -n 'load("defaults.yml") * load("production.yml")'
ysh -n 'load_props("application.properties")'
```

Use `--security-disable-file-ops` when the query must not choose local paths. Loaded content shares `--max-input-bytes`.

## Merge defaults with an override

```sh
ysh eval-all 'select(fileIndex == 0) * select(fileIndex == 1)' defaults.yml production.yml
```

The right mapping wins at scalar leaves. Control array and key policies with merge modifiers:

```sh
ysh -n --json '{ports: [80]} *+ {ports: [443]}'       # append arrays
ysh -n --json '{api: {port: 80}} *? {api: {port: 81}, web: {port: 80}}' # existing keys only
ysh -n --json '{api: {port: 80}} *n {api: {port: 81}, web: {port: 80}}' # new keys only
```

Use `*d` to merge array entries by index.

## Share data across files

Writable `eval-all` evaluates once across every input so one file can supply values to update the others:

```sh
query='select(fileIndex == 0).version as $version | select(fileIndex > 0).release.version = $version'
ysh eval-all --check "$query" release.yml services/*.yml
ysh eval-all -i "$query" release.yml services/*.yml
```

All changed candidates are prepared before writing, and unchanged files are not touched.

## Work across every document

```sh
ysh --all-documents '[documentIndex, .metadata.name]' stream.yml
ysh --document 2 '.spec' stream.yml
```

## Build new YAML

```sh
ysh -n -o yaml '{name: "api", enabled: true, ports: [8080, 8443]}'
```

## Inspect a strange document

```sh
ysh --type '.release.created' config.yml
ysh --tag '.widget' config.yml
ysh --line '.services[0].port' config.yml
ysh --events config.yml
ysh --ast config.yml
```

Use `--events` to see what the parser recognized, then `--ast` to inspect resolved node identity, tags, anchors, aliases, and merges.

## Bound hostile input

To bound an untrusted document with a fixed query, set explicit resource ceilings:

```sh
ysh \
  --max-input-bytes 1048576 \
  --max-nodes 20000 \
  --max-depth 80 \
  '.metadata.name' untrusted.yml
```

When a query itself is not fully trusted, also disable environment reads, query-selected file loads, and dynamic `eval`:

```sh
ysh \
  --max-input-bytes 1048576 \
  --max-nodes 20000 \
  --max-depth 80 \
  --security-disable-env-ops \
  --security-disable-file-ops \
  --security-disable-eval \
  "$QUERY" untrusted.yml
```

These are rejection ceilings and capability switches, not a sandbox. See [security & limits](security.md) for defaults, environment variables, and trust boundaries.
