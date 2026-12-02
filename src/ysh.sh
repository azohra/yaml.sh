#!/bin/sh

YSH_VERSION=dev

# Replaced by the build with the embedded AWK engine.
# YSH_AWK_PROGRAM

# Replaced by the build with the embedded unified-diff renderer.
# YSH_DIFF_PROGRAM

ysh_error() {
    printf "Error: %s\n" "$*" >&2
}

ysh_usage() {
    while IFS= read -r YSH_USAGE_LINE; do
        printf '%s\n' "$YSH_USAGE_LINE"
    done <<EOF
YAML.sh v${YSH_VERSION}
One readable shell file for querying, transforming, and carefully editing YAML.

Usage:
  ysh [options] QUERY [FILE...]
  ysh eval-all [options] QUERY FILE...
  ysh [options] FILE
  command | ysh [options] QUERY

Examples:
  ysh '.server.host' config.yml
  ysh '.services[] | select(.enabled) | .name' config.yml
  ysh -i '.image.tag = "stable"' service.yml
  ysh --preserve-only --diff '.image.tag = "stable"' services/*.yml
  ysh -p toml -o yaml '.database' config.toml
  ysh --schema service.schema.json service.yml

Output:
  -p, --input-format FMT  yaml, json, toml, ini, xml, or auto
  -o, --output FORMAT     value, raw, json, yaml, toml, ini, or xml
  -r, --raw-output        print scalar values without JSON quoting
      --json              emit JSON
  -y, --yaml-output       emit YAML
  -I, --indent N          set YAML indentation from 1 through 9 (default: 2)
      --unwrap-scalar=BOOL
                          unwrap scalar values (default: true)
      --type              print the selected node type
      --tag               print the selected node tag
      --line              print the selected node source line
      --ast               print the parsed node graph
      --events            print parser-style node events

Documents:
  -d, --document INDEX    select a zero-based YAML document
      --all-documents     evaluate every document in a stream
  -n, --null-input        build output without reading input
  -i, --inplace           update YAML files, rolling back a failed write
      --check             report whether an edit would change files (0 clean, 1 changed, 2 error)
      --diff              preview edits as unified diffs without writing
      --preserve-only     refuse changes that cannot keep comments and formatting

Evaluation:
  -e, --exit-status       fail on no result, null, or false
      --explain           summarize selections, changes, and formatting behavior
      --explain=json      emit one JSON Lines summary per input without YAML values
      --security-disable-env-ops
                          disable env(), strenv(), and envsubst
      --security-disable-file-ops
                          disable load(), load_str(), load_base64(), and load_props()
      --security-disable-eval
                          disable eval() of dynamically supplied expressions
      --shuffle-seed N    make shuffle reproducible with an integer seed
      --schema FILE       validate query results against a local JSON/YAML schema
      --apply-patch FILE  apply a local RFC 6902 JSON Patch after the query
      --merge-patch FILE  apply a local RFC 7396 Merge Patch after the query
      --generate-patch FILE
                          emit RFC 6902 operations from results to a target file

Safety:
      --max-input-bytes N reject larger inputs (default: 16777216)
      --max-nodes N       cap parser and query nodes (default: 100000)
      --max-depth N       cap collection depth (default: 256)

Other:
  -V, --version           print the version
  -h, --help              print this help

The query language supports paths, streams, variables, slices, interpolation,
portable regexes, maps, reducers, sorting, arithmetic, construction, assignment,
deletion, deep merge, codecs, dynamic eval, and guarded file loads. Many paths
and operators will be familiar to yq users.
Collections emit JSON by default.
YAML edits keep comments and formatting when possible; --preserve-only refuses
the change when they cannot be kept.
EOF
}

ysh_set_output_mode() {
    case "$1" in
    value|raw) YSH_OUTPUT_MODE="value" ;;
    json) YSH_OUTPUT_MODE="json" ;;
    yaml|yml) YSH_OUTPUT_MODE="yaml" ;;
    toml) YSH_OUTPUT_MODE="toml" ;;
    ini) YSH_OUTPUT_MODE="ini" ;;
    xml) YSH_OUTPUT_MODE="xml" ;;
    *)
        ysh_error "unsupported output format: $1"
        return 2
        ;;
    esac
}

ysh_set_input_format() {
    case "$1" in
    yaml|yml) YSH_INPUT_FORMAT=yaml ;;
    json|toml|ini|xml|auto) YSH_INPUT_FORMAT=$1 ;;
    *)
        ysh_error "unsupported input format: $1"
        return 2
        ;;
    esac
}

ysh_edit_mode_flag() {
    if [ "$YSH_CHECK" -eq 1 ]; then
        printf '%s' '--check'
    elif [ "$YSH_DIFF" -eq 1 ]; then
        printf '%s' '--diff'
    else
        printf '%s' '--inplace'
    fi
}

ysh_error_exit_code() {
    if [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; then
        return 2
    fi
    return 1
}

ysh_is_positive_int() {
    case "$1" in
    ""|*[!0-9]*) return 1 ;;
    *[1-9]*) return 0 ;;
    *) return 1 ;;
    esac
}

ysh_is_readable_path() {
    [ -e "$1" ] && [ ! -d "$1" ]
}

ysh_validate_readable_file() {
    if [ ! -e "$2" ] || [ -d "$2" ]; then
        ysh_error "$1 does not exist: $2"
        return 1
    fi
    if [ ! -r "$2" ]; then
        ysh_error "$1 is not readable: $2"
        return 1
    fi
    return 0
}

ysh_normalize_awk_operand() {
    case "$1" in
    */*) YSH_AWK_OPERAND=$1 ;;
    *=*|-?*) YSH_AWK_OPERAND=./$1 ;;
    *) YSH_AWK_OPERAND=$1 ;;
    esac
}

ysh_invoke_awk() {
    ysh_awk_program \
        -v output_mode="$YSH_OUTPUT_MODE" \
        -v input_format="$YSH_INPUT_FORMAT" \
        -v selected_document="$YSH_DOCUMENT" \
        -v all_documents_mode="$YSH_ALL_DOCUMENTS" \
        -v eval_all_mode="$YSH_EVAL_ALL" \
        -v batch_files_mode="$YSH_BATCH_FILES" \
        -v transaction_batch_mode="$YSH_TRANSACTION_BATCH" \
        -v combined_files_mode="$YSH_COMBINED_FILES" \
        -v logical_input_list="$YSH_LOGICAL_INPUT_LIST" \
        -v null_input_mode="$YSH_NULL_INPUT" \
        -v inplace_mode="$YSH_INPLACE" \
        -v preserve_only_mode="$YSH_PRESERVE_ONLY" \
        -v exit_status_mode="$YSH_EXIT_STATUS" \
        -v explain_mode="$YSH_EXPLAIN" \
        -v yaml_indent="$YSH_INDENT" \
        -v unwrap_scalar_mode="$YSH_UNWRAP_SCALAR" \
        -v disable_env_ops="$YSH_DISABLE_ENV_OPS" \
        -v disable_file_ops="$YSH_DISABLE_FILE_OPS" \
        -v disable_eval="$YSH_DISABLE_EVAL" \
        -v shuffle_seed="$YSH_SHUFFLE_SEED" \
        -v input_filename="$YSH_INPUT_FILENAME" \
        -v input_file_index="$YSH_FILE_INDEX" \
        -v max_input_bytes="$YSH_MAX_INPUT_BYTES" \
        -v max_nodes="$YSH_MAX_NODES" \
        -v max_depth="$YSH_MAX_DEPTH" \
        -v schema_file="$YSH_SCHEMA_FILE" \
        -v patch_file="$YSH_PATCH_FILE" \
        -v merge_patch_file="$YSH_MERGE_PATCH_FILE" \
        -v patch_target_file="$YSH_PATCH_TARGET_FILE" \
        "$@"
}

ysh_run_awk() {
    YSH_QUERY_TEXT=$YSH_QUERY
    YSH_LOGICAL_FILENAMES=
    export YSH_QUERY_TEXT YSH_LOGICAL_FILENAMES
    YSH_COMBINED_FILES=0
    if { [ "$YSH_EVAL_ALL" -eq 1 ] || [ "$YSH_BATCH_FILES" -eq 1 ]; } && [ "$#" -gt 0 ]; then
        YSH_COMBINED_FILES=1
        YSH_COMBINED_USES_STDIN=0
        YSH_COMBINED_ARG_COUNT=$#
        while [ "$YSH_COMBINED_ARG_COUNT" -gt 0 ]; do
            YSH_COMBINED_ARG=$1
            shift
            if [ -z "$YSH_LOGICAL_INPUT_LIST" ]; then
                if [ -z "$YSH_LOGICAL_FILENAMES" ]; then
                    YSH_LOGICAL_FILENAMES=$YSH_COMBINED_ARG
                else
                    YSH_LOGICAL_FILENAMES="${YSH_LOGICAL_FILENAMES}
${YSH_COMBINED_ARG}"
                fi
            fi
            if [ "$YSH_COMBINED_ARG" = "-" ]; then
                YSH_COMBINED_USES_STDIN=1
                set -- "$@" /dev/fd/3
            else
                ysh_normalize_awk_operand "$YSH_COMBINED_ARG"
                set -- "$@" "$YSH_AWK_OPERAND"
            fi
            YSH_COMBINED_ARG_COUNT=$((YSH_COMBINED_ARG_COUNT - 1))
        done
        if [ "$YSH_COMBINED_USES_STDIN" -eq 1 ]; then
            ysh_invoke_awk "$@" 3<&0
        else
            ysh_invoke_awk "$@"
        fi
    elif [ "$YSH_NULL_INPUT" -eq 1 ]; then
        ysh_invoke_awk /dev/null
    elif [ -z "$YSH_INPUT_FILE" ] || [ "$YSH_INPUT_FILE" = "-" ]; then
        ysh_invoke_awk /dev/fd/3 3<&0
    else
        ysh_normalize_awk_operand "$YSH_INPUT_FILE"
        ysh_invoke_awk "$YSH_AWK_OPERAND"
    fi
}

ysh_run_files() {
    YSH_FILES_STATUS=0
    YSH_FILE_INDEX=0
    YSH_FILES_EMITTED=0
    YSH_SAVED_IFS=$IFS
    IFS='
'
    set -f
    # Intentional newline-only splitting turns the stored file list back into argv.
    # shellcheck disable=SC2086
    set -- $YSH_INPUT_FILES
    set +f
    IFS=$YSH_SAVED_IFS
    if [ "$YSH_EVAL_ALL" -eq 1 ] || [ "$YSH_EXPLAIN" -eq 0 ]; then
        for YSH_INPUT_FILE do
            if [ "$YSH_INPUT_FILE" != "-" ] && ! ysh_validate_readable_file "input file" "$YSH_INPUT_FILE"; then
                return 1
            fi
        done
        if [ "$YSH_EVAL_ALL" -eq 0 ]; then
            YSH_BATCH_FILES=1
        fi
        ysh_run_awk "$@"
        return $?
    fi
    for YSH_INPUT_FILE do
        if [ "$YSH_INPUT_FILE" != "-" ] && ! ysh_validate_readable_file "input file" "$YSH_INPUT_FILE"; then
            YSH_FILES_STATUS=1
            YSH_FILE_INDEX=$((YSH_FILE_INDEX + 1))
            continue
        fi
        YSH_INPUT_FILENAME=$YSH_INPUT_FILE
        if [ "$YSH_OUTPUT_MODE" = yaml ] && [ "$YSH_FILES_EMITTED" -gt 0 ]; then
            printf '%s\n' '---'
        fi
        if ! ysh_run_awk; then
            YSH_FILES_STATUS=1
        fi
        YSH_FILES_EMITTED=$((YSH_FILES_EMITTED + 1))
        YSH_FILE_INDEX=$((YSH_FILE_INDEX + 1))
    done
    return "$YSH_FILES_STATUS"
}

ysh_cleanup_transaction() {
    for YSH_CLEANUP_LIST in "$YSH_TRANSACTION_NEW_LIST" "$YSH_TRANSACTION_OLD_LIST" "$YSH_TRANSACTION_SNAPSHOT_LIST"; do
        if [ -n "$YSH_CLEANUP_LIST" ] && [ -f "$YSH_CLEANUP_LIST" ]; then
            while IFS= read -r YSH_CLEANUP_FILE; do
                [ -z "$YSH_CLEANUP_FILE" ] || rm -f "$YSH_CLEANUP_FILE"
            done < "$YSH_CLEANUP_LIST"
        fi
    done
    for YSH_CLEANUP_LIST in "$YSH_TRANSACTION_INPUT_LIST" "$YSH_TRANSACTION_NEW_LIST" "$YSH_TRANSACTION_OLD_LIST" \
        "$YSH_TRANSACTION_SNAPSHOT_LIST" "$YSH_TRANSACTION_IDENTITY_LIST" \
        "$YSH_TRANSACTION_REPORT" "$YSH_TRANSACTION_CALL_LOG" "$YSH_TRANSACTION_OUTPUT" "$YSH_TRANSACTION_CHANGE_LIST" \
        "$YSH_TRANSACTION_FINAL_CHANGE_LIST" "$YSH_TRANSACTION_COMMITTED_INPUT_LIST" "$YSH_TRANSACTION_COMMITTED_OLD_LIST"; do
        [ -z "$YSH_CLEANUP_LIST" ] || rm -f "$YSH_CLEANUP_LIST"
    done
}

ysh_append_transaction_log() {
    if [ "$YSH_EXPLAIN" -eq 2 ]; then
        while IFS= read -r YSH_LOG_LINE && IFS= read -r YSH_LOG_CHANGED <&4; do
            case "$YSH_LOG_LINE" in
            \{*\})
                if [ "$YSH_LOG_CHANGED" -eq 1 ]; then
                    YSH_LOG_CHANGED_JSON=true
                else
                    YSH_LOG_CHANGED_JSON=false
                fi
                printf '%s,"changed":%s}\n' "${YSH_LOG_LINE%?}" "$YSH_LOG_CHANGED_JSON" >> "$YSH_TRANSACTION_REPORT"
                ;;
            *) printf '%s\n' "$YSH_LOG_LINE" >> "$YSH_TRANSACTION_REPORT" ;;
            esac
        done < "$YSH_TRANSACTION_CALL_LOG" 4< "$YSH_TRANSACTION_CHANGE_LIST"
        return
    fi
    while IFS= read -r YSH_LOG_LINE; do
        printf '%s\n' "$YSH_LOG_LINE" >> "$YSH_TRANSACTION_REPORT"
    done < "$YSH_TRANSACTION_CALL_LOG"
}

ysh_emit_transaction_log() {
    while IFS= read -r YSH_LOG_LINE; do
        printf '%s\n' "$YSH_LOG_LINE" >&2
    done < "$1"
}

ysh_emit_transaction_errors() {
    while IFS= read -r YSH_LOG_LINE; do
        case "$YSH_LOG_LINE" in
        Explain:*|'{'*) ;;
        *) printf '%s\n' "$YSH_LOG_LINE" >&2 ;;
        esac
    done < "$1"
}

ysh_split_transaction_output() {
    YSH_FRAME_PREFIX="$(printf '\036')YSHFILE "
    YSH_FRAME_COUNT=0
    YSH_FRAME_TARGET=
    YSH_FRAME_WRITE=0
    YSH_FRAME_SEEN=0
    while IFS= read -r YSH_FRAME_LINE; do
        case "$YSH_FRAME_LINE" in
        "$YSH_FRAME_PREFIX"*)
            YSH_FRAME_DATA=${YSH_FRAME_LINE#"$YSH_FRAME_PREFIX"}
            YSH_FRAME_INDEX=${YSH_FRAME_DATA%% *}
            YSH_FRAME_CHANGED=${YSH_FRAME_DATA#* }
            if [ "$YSH_FRAME_INDEX" -ne "$YSH_FRAME_COUNT" ] 2>/dev/null ||
                { [ "$YSH_FRAME_CHANGED" != 0 ] && [ "$YSH_FRAME_CHANGED" != 1 ]; }; then
                ysh_error "invalid transaction output frame"
                return 1
            fi
            if ! IFS= read -r YSH_FRAME_INPUT <&4; then
                ysh_error "transaction output has too many inputs"
                return 1
            fi
            if ! IFS= read -r YSH_FRAME_SNAPSHOT <&5; then
                ysh_error "transaction output has too many snapshots"
                return 1
            fi
            YSH_FRAME_WRITE=$YSH_FRAME_CHANGED
            YSH_FRAME_SEEN=1
            if [ "$YSH_FRAME_WRITE" -eq 1 ]; then
                if [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; then
                    if ! YSH_FRAME_TARGET=$(umask 077 && mktemp "${TMPDIR:-/tmp}/ysh-new.XXXXXX") 2>/dev/null; then
                        ysh_error "could not create candidate for: $YSH_FRAME_INPUT"
                        return 1
                    fi
                    printf '%s\n' "$YSH_FRAME_TARGET" >> "$YSH_TRANSACTION_NEW_LIST"
                    printf '%s\n' "$YSH_FRAME_SNAPSHOT" >> "$YSH_TRANSACTION_OLD_LIST"
                else
                    case "$YSH_FRAME_INPUT" in
                    */*)
                        YSH_FRAME_DIR=${YSH_FRAME_INPUT%/*}
                        YSH_FRAME_NAME=${YSH_FRAME_INPUT##*/}
                        ;;
                    *)
                        YSH_FRAME_DIR=.
                        YSH_FRAME_NAME=$YSH_FRAME_INPUT
                        ;;
                    esac
                    if ! YSH_FRAME_TARGET=$(umask 077 && mktemp "${YSH_FRAME_DIR}/.${YSH_FRAME_NAME}.ysh-new.XXXXXX") 2>/dev/null; then
                        ysh_error "could not create candidate beside: $YSH_FRAME_INPUT"
                        return 1
                    fi
                    printf '%s\n' "$YSH_FRAME_TARGET" >> "$YSH_TRANSACTION_NEW_LIST"
                    printf '%s\n' "$YSH_FRAME_SNAPSHOT" >> "$YSH_TRANSACTION_OLD_LIST"
                    if ! cp -p "$YSH_FRAME_SNAPSHOT" "$YSH_FRAME_TARGET"; then
                        ysh_error "could not preserve input metadata: $YSH_FRAME_INPUT"
                        return 1
                    fi
                    : > "$YSH_FRAME_TARGET"
                fi
            else
                YSH_FRAME_TARGET=
                printf '\n' >> "$YSH_TRANSACTION_NEW_LIST"
                printf '\n' >> "$YSH_TRANSACTION_OLD_LIST"
            fi
            printf '%s\n' "$YSH_FRAME_CHANGED" >> "$YSH_TRANSACTION_CHANGE_LIST"
            YSH_FRAME_COUNT=$((YSH_FRAME_COUNT + 1))
            ;;
        *)
            if [ "$YSH_FRAME_SEEN" -eq 0 ]; then
                ysh_error "transaction output is missing a file frame"
                return 1
            fi
            if [ "$YSH_FRAME_WRITE" -eq 1 ]; then
                printf '%s\n' "$YSH_FRAME_LINE" >> "$YSH_FRAME_TARGET"
            fi
            ;;
        esac
    done < "$YSH_TRANSACTION_OUTPUT" 4< "$YSH_TRANSACTION_INPUT_LIST" 5< "$YSH_TRANSACTION_SNAPSHOT_LIST"
    if [ "$YSH_FRAME_COUNT" -ne "$YSH_TRANSACTION_FILE_COUNT" ]; then
        ysh_error "transaction output is missing files"
        return 1
    fi
}

ysh_validate_transaction_inputs() {
    YSH_VALIDATE_INPUT_COUNT=$(wc -l < "$YSH_TRANSACTION_INPUT_LIST")
    YSH_VALIDATE_SNAPSHOT_COUNT=$(wc -l < "$YSH_TRANSACTION_SNAPSHOT_LIST")
    if [ "$YSH_VALIDATE_INPUT_COUNT" -ne "$YSH_TRANSACTION_FILE_COUNT" ] ||
        [ "$YSH_VALIDATE_SNAPSHOT_COUNT" -ne "$YSH_TRANSACTION_FILE_COUNT" ]; then
        ysh_error "transaction snapshot set is incomplete"
        return 1
    fi
    while IFS= read -r YSH_VALIDATE_INPUT && IFS= read -r YSH_VALIDATE_SNAPSHOT <&4; do
        if [ -L "$YSH_VALIDATE_INPUT" ]; then
            ysh_error "transaction target became a symbolic link: $YSH_VALIDATE_INPUT"
            return 1
        fi
        if [ ! -f "$YSH_VALIDATE_INPUT" ]; then
            ysh_error "transaction target is no longer a regular file: $YSH_VALIDATE_INPUT"
            return 1
        fi
        if ! cmp -s "$YSH_VALIDATE_SNAPSHOT" "$YSH_VALIDATE_INPUT"; then
            ysh_error "transaction input changed during evaluation: $YSH_VALIDATE_INPUT"
            return 1
        fi
    done < "$YSH_TRANSACTION_INPUT_LIST" 4< "$YSH_TRANSACTION_SNAPSHOT_LIST"
}

ysh_rollback_transaction() {
    YSH_ROLLBACK_STATUS=0
    while IFS= read -r YSH_ROLLBACK_INPUT && IFS= read -r YSH_ROLLBACK_OLD <&4; do
        if [ -n "$YSH_ROLLBACK_OLD" ] && [ -f "$YSH_ROLLBACK_OLD" ]; then
            if ! mv -f "$YSH_ROLLBACK_OLD" "$YSH_ROLLBACK_INPUT"; then
                ysh_error "could not roll back input file: $YSH_ROLLBACK_INPUT"
                YSH_ROLLBACK_STATUS=1
            fi
        fi
    done < "$YSH_TRANSACTION_COMMITTED_INPUT_LIST" 4< "$YSH_TRANSACTION_COMMITTED_OLD_LIST"
    return "$YSH_ROLLBACK_STATUS"
}

ysh_interrupt_transaction() {
    if [ "${YSH_TRANSACTION_COMMITTING:-0}" -eq 1 ]; then
        ysh_rollback_transaction || :
    fi
    exit 1
}

ysh_reset_transaction_vars() {
    YSH_TRANSACTION_INPUT_LIST=
    YSH_TRANSACTION_NEW_LIST=
    YSH_TRANSACTION_OLD_LIST=
    YSH_TRANSACTION_SNAPSHOT_LIST=
    YSH_TRANSACTION_IDENTITY_LIST=
    YSH_TRANSACTION_REPORT=
    YSH_TRANSACTION_CALL_LOG=
    YSH_TRANSACTION_OUTPUT=
    YSH_TRANSACTION_CHANGE_LIST=
    YSH_TRANSACTION_FINAL_CHANGE_LIST=
    YSH_TRANSACTION_COMMITTED_INPUT_LIST=
    YSH_TRANSACTION_COMMITTED_OLD_LIST=
}

ysh_close_transaction() {
    ysh_cleanup_transaction
    ysh_reset_transaction_vars
    trap - 0 1 2 3 15
}

ysh_abort_transaction() {
    YSH_ABORT_STATUS=$1
    ysh_close_transaction
    if [ "$YSH_ABORT_STATUS" -eq 1 ] && { [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; }; then
        return 2
    fi
    return "$YSH_ABORT_STATUS"
}

ysh_report_check() {
    YSH_CHECK_CHANGED_COUNT=0
    while IFS= read -r YSH_CHECK_INPUT && IFS= read -r YSH_CHECK_CHANGED <&4; do
        if [ "$YSH_CHECK_CHANGED" -eq 1 ]; then
            YSH_CHECK_CHANGED_COUNT=$((YSH_CHECK_CHANGED_COUNT + 1))
            if [ "$YSH_EXPLAIN" -ne 2 ]; then
                printf 'Check: would change %s\n' "$YSH_CHECK_INPUT" >&2
            fi
        fi
    done < "$YSH_TRANSACTION_INPUT_LIST" 4< "$YSH_TRANSACTION_CHANGE_LIST"
    if [ "$YSH_EXPLAIN" -ne 2 ]; then
        if [ "$YSH_CHECK_CHANGED_COUNT" -eq 0 ]; then
            printf '%s\n' 'Check: no changes' >&2
        else
            printf 'Check: %d file(s) would change; no files written\n' "$YSH_CHECK_CHANGED_COUNT" >&2
        fi
    fi
    ysh_emit_transaction_log "$YSH_TRANSACTION_REPORT"
    [ "$YSH_CHECK_CHANGED_COUNT" -eq 0 ]
}

ysh_diff_files() {
    YSH_DIFF_OLD=$1
    YSH_DIFF_NEW=$2
    YSH_DIFF_PATH=${3#./}
    YSH_DIFF_OLD_NEWLINES=$(LC_ALL=C wc -l < "$YSH_DIFF_OLD")
    YSH_DIFF_NEW_NEWLINES=$(LC_ALL=C wc -l < "$YSH_DIFF_NEW")
    ysh_diff_program \
        -v path="$YSH_DIFF_PATH" \
        -v old_newlines="$YSH_DIFF_OLD_NEWLINES" \
        -v new_newlines="$YSH_DIFF_NEW_NEWLINES" \
        "$YSH_DIFF_OLD" "$YSH_DIFF_NEW"
}

ysh_report_diff() {
    YSH_DIFF_CHANGED_COUNT=0
    while IFS= read -r YSH_DIFF_INPUT && IFS= read -r YSH_DIFF_NEW <&4 && IFS= read -r YSH_DIFF_CHANGED <&5; do
        if [ "$YSH_DIFF_CHANGED" -eq 1 ]; then
            YSH_DIFF_CHANGED_COUNT=$((YSH_DIFF_CHANGED_COUNT + 1))
            if ! ysh_diff_files "$YSH_DIFF_INPUT" "$YSH_DIFF_NEW" "$YSH_DIFF_INPUT"; then
                ysh_error "could not render diff: $YSH_DIFF_INPUT"
                return 2
            fi
        fi
    done < "$YSH_TRANSACTION_INPUT_LIST" 4< "$YSH_TRANSACTION_NEW_LIST" 5< "$YSH_TRANSACTION_CHANGE_LIST"
    ysh_emit_transaction_log "$YSH_TRANSACTION_REPORT"
    [ "$YSH_DIFF_CHANGED_COUNT" -eq 0 ]
}

ysh_finalize_edit_plan() {
    : > "$YSH_TRANSACTION_FINAL_CHANGE_LIST"
    while IFS= read -r YSH_PLAN_INPUT && IFS= read -r YSH_PLAN_NEW <&4 && IFS= read -r YSH_PLAN_CHANGED <&5; do
        if [ "$YSH_PLAN_CHANGED" -eq 1 ] && cmp -s "$YSH_PLAN_INPUT" "$YSH_PLAN_NEW"; then
            YSH_PLAN_CHANGED=0
        fi
        printf '%s\n' "$YSH_PLAN_CHANGED" >> "$YSH_TRANSACTION_FINAL_CHANGE_LIST"
    done < "$YSH_TRANSACTION_INPUT_LIST" 4< "$YSH_TRANSACTION_NEW_LIST" 5< "$YSH_TRANSACTION_CHANGE_LIST"
    cp "$YSH_TRANSACTION_FINAL_CHANGE_LIST" "$YSH_TRANSACTION_CHANGE_LIST"
}

ysh_require_edit_commands() {
    for YSH_REQUIRED_COMMAND in mktemp cp cmp mv rm wc; do
        if ! command -v "$YSH_REQUIRED_COMMAND" >/dev/null 2>&1; then
            ysh_error "edit transactions require command: $YSH_REQUIRED_COMMAND"
            return 2
        fi
    done
}

ysh_run_edit_transaction() {
    ysh_reset_transaction_vars
    trap 'ysh_cleanup_transaction' 0
    trap 'ysh_interrupt_transaction' 1 2 3 15
    YSH_TRANSACTION_INPUT_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-inputs.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_NEW_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-new.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_OLD_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-old.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_SNAPSHOT_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-snapshots.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_IDENTITY_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-identities.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_REPORT=$(mktemp "${TMPDIR:-/tmp}/ysh-report.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_CALL_LOG=$(mktemp "${TMPDIR:-/tmp}/ysh-call-log.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_OUTPUT=$(mktemp "${TMPDIR:-/tmp}/ysh-output.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_CHANGE_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-changes.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_FINAL_CHANGE_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-final-changes.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_COMMITTED_INPUT_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-committed-inputs.XXXXXX") || { ysh_abort_transaction 1; return $?; }
    YSH_TRANSACTION_COMMITTED_OLD_LIST=$(mktemp "${TMPDIR:-/tmp}/ysh-committed-old.XXXXXX") || { ysh_abort_transaction 1; return $?; }

    YSH_SAVED_IFS=$IFS
    IFS='
'
    set -f
    # Input filenames are stored one per line; embedded newlines are rejected before this function.
    # shellcheck disable=SC2086
    set -- $YSH_INPUT_FILES
    set +f
    IFS=$YSH_SAVED_IFS

    YSH_TRANSACTION_FILE_COUNT=0
    YSH_NORMALIZED_INPUT_FILES=
    YSH_OUTPUT_MODE=yaml
    for YSH_TRANSACTION_INPUT do
        if [ "$YSH_TRANSACTION_INPUT" = "-" ]; then
            ysh_error "$(ysh_edit_mode_flag) requires real input files"
            ysh_abort_transaction 2
            return $?
        fi
        if [ -L "$YSH_TRANSACTION_INPUT" ]; then
            ysh_error "$(ysh_edit_mode_flag) refuses symbolic links: $YSH_TRANSACTION_INPUT"
            ysh_abort_transaction 2
            return $?
        fi
        if [ ! -f "$YSH_TRANSACTION_INPUT" ]; then
            ysh_error "input file does not exist: $YSH_TRANSACTION_INPUT"
            ysh_abort_transaction 1
            return $?
        fi
        case "$YSH_TRANSACTION_INPUT" in
        */*)
            YSH_TRANSACTION_DIR=${YSH_TRANSACTION_INPUT%/*}
            YSH_TRANSACTION_NAME=${YSH_TRANSACTION_INPUT##*/}
            [ -n "$YSH_TRANSACTION_DIR" ] || YSH_TRANSACTION_DIR=/
            ;;
        *)
            YSH_TRANSACTION_DIR=.
            YSH_TRANSACTION_NAME=$YSH_TRANSACTION_INPUT
            ;;
        esac
        if ! YSH_TRANSACTION_PHYSICAL_DIR=$(CDPATH='' cd -- "$YSH_TRANSACTION_DIR" 2>/dev/null && pwd -P); then
            ysh_error "could not resolve input directory: $YSH_TRANSACTION_INPUT"
            ysh_abort_transaction 1
            return $?
        fi
        YSH_TRANSACTION_IDENTITY=$YSH_TRANSACTION_PHYSICAL_DIR/$YSH_TRANSACTION_NAME
        case "$YSH_TRANSACTION_INPUT" in
        */*) ;;
        *) YSH_TRANSACTION_INPUT=./$YSH_TRANSACTION_INPUT ;;
        esac
        while IFS= read -r YSH_TRANSACTION_EXISTING; do
            if [ "$YSH_TRANSACTION_EXISTING" = "$YSH_TRANSACTION_IDENTITY" ]; then
                ysh_error "$(ysh_edit_mode_flag) received the same input more than once: $YSH_TRANSACTION_INPUT"
                ysh_abort_transaction 2
                return $?
            fi
        done < "$YSH_TRANSACTION_IDENTITY_LIST"
        printf '%s\n' "$YSH_TRANSACTION_IDENTITY" >> "$YSH_TRANSACTION_IDENTITY_LIST"
        printf '%s\n' "$YSH_TRANSACTION_INPUT" >> "$YSH_TRANSACTION_INPUT_LIST"
        if [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; then
            if ! YSH_TRANSACTION_SNAPSHOT=$(umask 077 && mktemp "${TMPDIR:-/tmp}/ysh-snapshot.XXXXXX") 2>/dev/null; then
                ysh_error "could not create source snapshot for: $YSH_TRANSACTION_INPUT"
                ysh_abort_transaction 1
                return $?
            fi
            printf '%s\n' "$YSH_TRANSACTION_SNAPSHOT" >> "$YSH_TRANSACTION_SNAPSHOT_LIST"
            if ! cp "$YSH_TRANSACTION_INPUT" "$YSH_TRANSACTION_SNAPSHOT"; then
                ysh_error "could not snapshot input file: $YSH_TRANSACTION_INPUT"
                ysh_abort_transaction 1
                return $?
            fi
        else
            YSH_SNAPSHOT_DIR=${YSH_TRANSACTION_INPUT%/*}
            YSH_SNAPSHOT_NAME=${YSH_TRANSACTION_INPUT##*/}
            if ! YSH_TRANSACTION_SNAPSHOT=$(umask 077 && mktemp "${YSH_SNAPSHOT_DIR}/.${YSH_SNAPSHOT_NAME}.ysh-snapshot.XXXXXX") 2>/dev/null; then
                ysh_error "could not create source snapshot beside: $YSH_TRANSACTION_INPUT"
                ysh_abort_transaction 1
                return $?
            fi
            printf '%s\n' "$YSH_TRANSACTION_SNAPSHOT" >> "$YSH_TRANSACTION_SNAPSHOT_LIST"
            if ! cp -p "$YSH_TRANSACTION_INPUT" "$YSH_TRANSACTION_SNAPSHOT"; then
                ysh_error "could not snapshot input file: $YSH_TRANSACTION_INPUT"
                ysh_abort_transaction 1
                return $?
            fi
        fi
        if [ -z "$YSH_NORMALIZED_INPUT_FILES" ]; then
            YSH_NORMALIZED_INPUT_FILES=$YSH_TRANSACTION_SNAPSHOT
        else
            YSH_NORMALIZED_INPUT_FILES="${YSH_NORMALIZED_INPUT_FILES}
${YSH_TRANSACTION_SNAPSHOT}"
        fi
        YSH_TRANSACTION_FILE_COUNT=$((YSH_TRANSACTION_FILE_COUNT + 1))
    done

    if ! ysh_validate_transaction_inputs; then
        ysh_error "transaction aborted before evaluation"
        ysh_abort_transaction 1
        return $?
    fi

    YSH_SAVED_IFS=$IFS
    IFS='
'
    set -f
    # shellcheck disable=SC2086
    set -- $YSH_NORMALIZED_INPUT_FILES
    set +f
    IFS=$YSH_SAVED_IFS
    YSH_FILE_INDEX=0
    YSH_BATCH_FILES=1
    YSH_TRANSACTION_BATCH=1
    YSH_LOGICAL_INPUT_LIST=$YSH_TRANSACTION_INPUT_LIST
    : > "$YSH_TRANSACTION_CALL_LOG"
    if ! ysh_run_awk "$@" > "$YSH_TRANSACTION_OUTPUT" 2> "$YSH_TRANSACTION_CALL_LOG"; then
        ysh_emit_transaction_errors "$YSH_TRANSACTION_CALL_LOG"
        ysh_error "transaction aborted before writing any files"
        if [ "$YSH_PRESERVE_ONLY" -eq 1 ]; then
            ysh_abort_transaction 2
        else
            ysh_abort_transaction 1
        fi
        return $?
    fi
    if ! ysh_split_transaction_output; then
        ysh_error "transaction aborted before writing any files"
        if [ "$YSH_PRESERVE_ONLY" -eq 1 ]; then
            ysh_abort_transaction 2
        else
            ysh_abort_transaction 1
        fi
        return $?
    fi
    if ! ysh_finalize_edit_plan; then
        ysh_error "transaction aborted while finalizing the edit plan"
        ysh_abort_transaction 1
        return $?
    fi
    ysh_append_transaction_log

    if ! ysh_validate_transaction_inputs; then
        ysh_error "transaction aborted because an input changed; no files written"
        if [ "$YSH_PRESERVE_ONLY" -eq 1 ]; then
            ysh_abort_transaction 2
        else
            ysh_abort_transaction 1
        fi
        return $?
    fi

    if [ "$YSH_CHECK" -eq 1 ]; then
        YSH_CHECK_STATUS=0
        ysh_report_check || YSH_CHECK_STATUS=1
        ysh_close_transaction
        return "$YSH_CHECK_STATUS"
    fi
    if [ "$YSH_DIFF" -eq 1 ]; then
        if ysh_report_diff; then
            YSH_DIFF_STATUS=0
        else
            YSH_DIFF_STATUS=$?
        fi
        ysh_close_transaction
        return "$YSH_DIFF_STATUS"
    fi

    YSH_TRANSACTION_STATUS=0
    YSH_TRANSACTION_COMMITTING=1
    while IFS= read -r YSH_TRANSACTION_INPUT && IFS= read -r YSH_TRANSACTION_NEW <&4 &&
        IFS= read -r YSH_TRANSACTION_CHANGED <&5 && IFS= read -r YSH_TRANSACTION_OLD <&6; do
        if [ "$YSH_TRANSACTION_CHANGED" -eq 0 ]; then
            continue
        fi
        if [ -L "$YSH_TRANSACTION_INPUT" ] || [ ! -f "$YSH_TRANSACTION_INPUT" ] ||
            ! cmp -s "$YSH_TRANSACTION_OLD" "$YSH_TRANSACTION_INPUT"; then
            ysh_error "transaction input changed before replacement: $YSH_TRANSACTION_INPUT"
            YSH_TRANSACTION_STATUS=1
            break
        fi
        if ! mv -f "$YSH_TRANSACTION_NEW" "$YSH_TRANSACTION_INPUT"; then
            ysh_error "could not replace input file: $YSH_TRANSACTION_INPUT"
            YSH_TRANSACTION_STATUS=1
            break
        fi
        printf '%s\n' "$YSH_TRANSACTION_INPUT" >> "$YSH_TRANSACTION_COMMITTED_INPUT_LIST"
        printf '%s\n' "$YSH_TRANSACTION_OLD" >> "$YSH_TRANSACTION_COMMITTED_OLD_LIST"
    done < "$YSH_TRANSACTION_INPUT_LIST" 4< "$YSH_TRANSACTION_NEW_LIST" 5< "$YSH_TRANSACTION_CHANGE_LIST" \
        6< "$YSH_TRANSACTION_OLD_LIST"
    if [ "$YSH_TRANSACTION_STATUS" -ne 0 ]; then
        ysh_rollback_transaction || :
        YSH_TRANSACTION_COMMITTING=0
        ysh_abort_transaction 1
        return $?
    fi

    YSH_TRANSACTION_COMMITTING=0
    ysh_emit_transaction_log "$YSH_TRANSACTION_REPORT"
    ysh_close_transaction
}

ysh_main() {
    YSH_OUTPUT_MODE="value"
    YSH_INPUT_FORMAT=auto
    YSH_DOCUMENT=0
    YSH_ALL_DOCUMENTS=0
    YSH_EVAL_ALL=0
    YSH_BATCH_FILES=0
    YSH_TRANSACTION_BATCH=0
    YSH_QUERY=.
    YSH_INPUT_FILE=
    YSH_NULL_INPUT=0
    YSH_INPLACE=0
    YSH_CHECK=0
    YSH_DIFF=0
    YSH_PRESERVE_ONLY=0
    YSH_EXIT_STATUS=0
    YSH_EXPLAIN=0
    YSH_INDENT=2
    YSH_UNWRAP_SCALAR=1
    YSH_DISABLE_ENV_OPS=0
    YSH_DISABLE_FILE_OPS=0
    YSH_DISABLE_EVAL=0
    YSH_SHUFFLE_SEED=${YSH_SHUFFLE_SEED:-$$}
    YSH_INPUT_FILENAME=-
    YSH_FILE_INDEX=0
    YSH_INPUT_FILES=
    ysh_reset_transaction_vars
    YSH_LOGICAL_INPUT_LIST=
    YSH_MAX_INPUT_BYTES=${YSH_MAX_INPUT_BYTES:-16777216}
    YSH_MAX_NODES=${YSH_MAX_NODES:-100000}
    YSH_MAX_DEPTH=${YSH_MAX_DEPTH:-256}
    YSH_SCHEMA_FILE=
    YSH_PATCH_FILE=
    YSH_MERGE_PATCH_FILE=
    YSH_PATCH_TARGET_FILE=
    YSH_POSITIONAL_COUNT=0
    YSH_POSITIONAL_ONE=
    YSH_POSITIONAL_TWO=
    YSH_POSITIONAL_REST=
    YSH_POSITIONAL_REST_HAS_NEWLINE=0

    while [ "$#" -gt 0 ]; do
        case "$1" in
        -p|--input-format)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a format"
                return 2
            fi
            ysh_set_input_format "$2" || return $?
            shift 2
            ;;
        -p=*|--input-format=*)
            ysh_set_input_format "${1#*=}" || return $?
            shift
            ;;
        -o|--output|--output-format)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a format"
                return 2
            fi
            ysh_set_output_mode "$2" || return $?
            shift 2
            ;;
        -o=*|--output=*|--output-format=*)
            ysh_set_output_mode "${1#*=}" || return $?
            shift
            ;;
        -r|--raw-output)
            YSH_OUTPUT_MODE="value"
            shift
            ;;
        --json)
            YSH_OUTPUT_MODE="json"
            shift
            ;;
        -y|--yaml-output)
            YSH_OUTPUT_MODE="yaml"
            shift
            ;;
        -I|--indent)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires an integer from 1 through 9"
                return 2
            fi
            case "$2" in
            [1-9]) YSH_INDENT=$2 ;;
            *)
                ysh_error "$1 requires an integer from 1 through 9"
                return 2
                ;;
            esac
            shift 2
            ;;
        -I[1-9])
            YSH_INDENT=${1#-I}
            shift
            ;;
        -I=*|--indent=*)
            YSH_INDENT=${1#*=}
            case "$YSH_INDENT" in
            [1-9]) ;;
            *)
                ysh_error "--indent requires an integer from 1 through 9"
                return 2
                ;;
            esac
            shift
            ;;
        --unwrap-scalar|--unwrapScalar)
            if [ "$#" -lt 2 ]; then
                ysh_error "--unwrap-scalar must be true or false"
                return 2
            fi
            case "$2" in
            true) YSH_UNWRAP_SCALAR=1 ;;
            false) YSH_UNWRAP_SCALAR=0 ;;
            *)
                ysh_error "--unwrap-scalar must be true or false"
                return 2
                ;;
            esac
            shift 2
            ;;
        --unwrap-scalar=*|--unwrapScalar=*)
            case "${1#*=}" in
            true) YSH_UNWRAP_SCALAR=1 ;;
            false) YSH_UNWRAP_SCALAR=0 ;;
            *)
                ysh_error "--unwrap-scalar must be true or false"
                return 2
                ;;
            esac
            shift
            ;;
        --type)
            YSH_OUTPUT_MODE="type"
            shift
            ;;
        --tag)
            YSH_OUTPUT_MODE="tag"
            shift
            ;;
        --line)
            YSH_OUTPUT_MODE="line"
            shift
            ;;
        --ast)
            YSH_OUTPUT_MODE="ast"
            shift
            ;;
        --events)
            YSH_OUTPUT_MODE="events"
            shift
            ;;
        --toml-test-json)
            YSH_OUTPUT_MODE="toml-test-json"
            shift
            ;;
        --toml-test-encode)
            YSH_OUTPUT_MODE="toml-test-encode"
            shift
            ;;
        -n|--null-input)
            YSH_NULL_INPUT=1
            shift
            ;;
        -i|--inplace|--in-place)
            YSH_INPLACE=1
            shift
            ;;
        --check)
            YSH_CHECK=1
            shift
            ;;
        --diff)
            YSH_DIFF=1
            shift
            ;;
        --preserve-only)
            YSH_PRESERVE_ONLY=1
            shift
            ;;
        -e|--exit-status)
            YSH_EXIT_STATUS=1
            shift
            ;;
        --explain)
            YSH_EXPLAIN=1
            shift
            ;;
        --explain=*)
            case "${1#*=}" in
            text) YSH_EXPLAIN=1 ;;
            json) YSH_EXPLAIN=2 ;;
            *)
                ysh_error "unsupported explain format: ${1#*=}"
                return 2
                ;;
            esac
            shift
            ;;
        --security-disable-env-ops)
            YSH_DISABLE_ENV_OPS=1
            shift
            ;;
        --security-disable-file-ops)
            YSH_DISABLE_FILE_OPS=1
            shift
            ;;
        --security-disable-eval)
            YSH_DISABLE_EVAL=1
            shift
            ;;
        --schema|--apply-patch|--merge-patch|--generate-patch)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a file"
                return 2
            fi
            case "$1" in
            --schema) YSH_SCHEMA_FILE=$2 ;;
            --apply-patch) YSH_PATCH_FILE=$2 ;;
            --merge-patch) YSH_MERGE_PATCH_FILE=$2 ;;
            --generate-patch) YSH_PATCH_TARGET_FILE=$2 ;;
            esac
            shift 2
            ;;
        --schema=*|--apply-patch=*|--merge-patch=*|--generate-patch=*)
            YSH_OPT_NAME=${1%%=*}
            YSH_OPT_VALUE=${1#*=}
            if [ -z "$YSH_OPT_VALUE" ]; then
                ysh_error "$YSH_OPT_NAME requires a file"
                return 2
            fi
            case "$YSH_OPT_NAME" in
            --schema) YSH_SCHEMA_FILE=$YSH_OPT_VALUE ;;
            --apply-patch) YSH_PATCH_FILE=$YSH_OPT_VALUE ;;
            --merge-patch) YSH_MERGE_PATCH_FILE=$YSH_OPT_VALUE ;;
            --generate-patch) YSH_PATCH_TARGET_FILE=$YSH_OPT_VALUE ;;
            esac
            shift
            ;;
        --shuffle-seed)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a non-negative integer"
                return 2
            fi
            case "$2" in
            ""|*[!0-9]*)
                ysh_error "$1 requires a non-negative integer"
                return 2
                ;;
            esac
            YSH_SHUFFLE_SEED=$2
            shift 2
            ;;
        --shuffle-seed=*)
            YSH_SHUFFLE_SEED=${1#*=}
            case "$YSH_SHUFFLE_SEED" in
            ""|*[!0-9]*)
                ysh_error "--shuffle-seed requires a non-negative integer"
                return 2
                ;;
            esac
            shift
            ;;
        -d|--document)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a document index"
                return 2
            fi
            case "$2" in
            ""|*[!0-9]*)
                ysh_error "document index must be a non-negative integer"
                return 2
                ;;
            esac
            YSH_DOCUMENT=$2
            YSH_ALL_DOCUMENTS=0
            shift 2
            ;;
        -d=*|--document=*)
            YSH_DOCUMENT=${1#*=}
            case "$YSH_DOCUMENT" in
            ""|*[!0-9]*)
                ysh_error "document index must be a non-negative integer"
                return 2
                ;;
            esac
            YSH_ALL_DOCUMENTS=0
            shift
            ;;
        --all-documents)
            YSH_ALL_DOCUMENTS=1
            shift
            ;;
        --max-input-bytes|--max-nodes|--max-depth)
            if [ "$#" -lt 2 ]; then
                ysh_error "$1 requires a positive integer"
                return 2
            fi
            if ! ysh_is_positive_int "$2"; then
                ysh_error "$1 requires a positive integer"
                return 2
            fi
            case "$1" in
            --max-input-bytes) YSH_MAX_INPUT_BYTES=$2 ;;
            --max-nodes) YSH_MAX_NODES=$2 ;;
            --max-depth) YSH_MAX_DEPTH=$2 ;;
            esac
            shift 2
            ;;
        --max-input-bytes=*|--max-nodes=*|--max-depth=*)
            YSH_OPT_NAME=${1%%=*}
            YSH_OPT_VALUE=${1#*=}
            if ! ysh_is_positive_int "$YSH_OPT_VALUE"; then
                ysh_error "$YSH_OPT_NAME requires a positive integer"
                return 2
            fi
            case "$YSH_OPT_NAME" in
            --max-input-bytes) YSH_MAX_INPUT_BYTES=$YSH_OPT_VALUE ;;
            --max-nodes) YSH_MAX_NODES=$YSH_OPT_VALUE ;;
            --max-depth) YSH_MAX_DEPTH=$YSH_OPT_VALUE ;;
            esac
            shift
            ;;
        -V|--version)
            printf "v%s\n" "$YSH_VERSION"
            return 0
            ;;
        -h|--help)
            ysh_usage
            return 0
            ;;
        --)
            shift
            while [ "$#" -gt 0 ]; do
                YSH_POSITIONAL_COUNT=$((YSH_POSITIONAL_COUNT + 1))
                if [ "$YSH_POSITIONAL_COUNT" -eq 1 ]; then
                    YSH_POSITIONAL_ONE=$1
                elif [ "$YSH_POSITIONAL_COUNT" -eq 2 ]; then
                    YSH_POSITIONAL_TWO=$1
                else
                    case "$1" in
                    *'
'*) YSH_POSITIONAL_REST_HAS_NEWLINE=1 ;;
                    esac
                    if [ -z "$YSH_POSITIONAL_REST" ]; then
                        YSH_POSITIONAL_REST=$1
                    else
                        YSH_POSITIONAL_REST="${YSH_POSITIONAL_REST}
$1"
                    fi
                fi
                shift
            done
            ;;
        -?*)
            ysh_error "unknown option: $1"
            return 2
            ;;
        *)
            if [ "$YSH_POSITIONAL_COUNT" -eq 0 ]; then
                case "$1" in
                e|eval)
                    shift
                    continue
                    ;;
                ea|eval-all)
                    YSH_EVAL_ALL=1
                    shift
                    continue
                    ;;
                esac
            fi
            YSH_POSITIONAL_COUNT=$((YSH_POSITIONAL_COUNT + 1))
            if [ "$YSH_POSITIONAL_COUNT" -eq 1 ]; then
                YSH_POSITIONAL_ONE=$1
            elif [ "$YSH_POSITIONAL_COUNT" -eq 2 ]; then
                YSH_POSITIONAL_TWO=$1
            else
                case "$1" in
                *'
'*) YSH_POSITIONAL_REST_HAS_NEWLINE=1 ;;
                esac
                if [ -z "$YSH_POSITIONAL_REST" ]; then
                    YSH_POSITIONAL_REST=$1
                else
                    YSH_POSITIONAL_REST="${YSH_POSITIONAL_REST}
$1"
                fi
            fi
            shift
            ;;
        esac
    done

    if [ "$YSH_POSITIONAL_COUNT" -ge 2 ]; then
        case "$YSH_POSITIONAL_ONE" in
        .*)
            YSH_QUERY=$YSH_POSITIONAL_ONE
            YSH_INPUT_FILE=$YSH_POSITIONAL_TWO
            ;;
        *)
            if { ysh_is_readable_path "$YSH_POSITIONAL_ONE" || [ "$YSH_POSITIONAL_ONE" = "-" ]; } &&
                [ "${YSH_POSITIONAL_TWO#.}" != "$YSH_POSITIONAL_TWO" ]; then
                YSH_INPUT_FILE=$YSH_POSITIONAL_ONE
                YSH_QUERY=$YSH_POSITIONAL_TWO
            else
                YSH_QUERY=$YSH_POSITIONAL_ONE
                YSH_INPUT_FILE=$YSH_POSITIONAL_TWO
            fi
            ;;
        esac
    elif [ "$YSH_POSITIONAL_COUNT" -eq 1 ]; then
        if ysh_is_readable_path "$YSH_POSITIONAL_ONE" || [ "$YSH_POSITIONAL_ONE" = "-" ]; then
            YSH_INPUT_FILE=$YSH_POSITIONAL_ONE
        else
            case "$YSH_POSITIONAL_ONE" in
            *.yml|*.yaml|*.json|*.toml|*.ini|*.xml) YSH_INPUT_FILE=$YSH_POSITIONAL_ONE ;;
            *) YSH_QUERY=$YSH_POSITIONAL_ONE ;;
            esac
        fi
    fi

    if [ -n "$YSH_INPUT_FILE" ] && [ "$YSH_INPUT_FILE" != "-" ]; then
        if ! ysh_validate_readable_file "input file" "$YSH_INPUT_FILE"; then
            ysh_error_exit_code
            return $?
        fi
    fi
    if [ -n "$YSH_INPUT_FILE" ]; then
        YSH_INPUT_FILENAME=$YSH_INPUT_FILE
    fi

    if [ "$YSH_INPUT_FORMAT" = auto ]; then
        case "$YSH_INPUT_FILE" in
        *.json) YSH_INPUT_FORMAT=json ;;
        *.toml) YSH_INPUT_FORMAT=toml ;;
        *.ini) YSH_INPUT_FORMAT=ini ;;
        *.xml) YSH_INPUT_FORMAT=xml ;;
        *) YSH_INPUT_FORMAT=yaml ;;
        esac
    fi
    for YSH_CONTRACT_FILE in "$YSH_SCHEMA_FILE" "$YSH_PATCH_FILE" "$YSH_MERGE_PATCH_FILE" "$YSH_PATCH_TARGET_FILE"; do
        if [ -n "$YSH_CONTRACT_FILE" ]; then
            if ! ysh_validate_readable_file "contract file" "$YSH_CONTRACT_FILE"; then
                ysh_error_exit_code
                return $?
            fi
        fi
    done

    YSH_HAS_NEWLINE_FILENAME=0
    case "$YSH_INPUT_FILE" in
    *'
'*) YSH_HAS_NEWLINE_FILENAME=1 ;;
    esac
    if [ "$YSH_POSITIONAL_REST_HAS_NEWLINE" -eq 1 ]; then
        YSH_HAS_NEWLINE_FILENAME=1
    fi
    if [ "$YSH_HAS_NEWLINE_FILENAME" -eq 1 ]; then
        if [ "$YSH_INPLACE" -eq 1 ] || [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; then
            ysh_error "$(ysh_edit_mode_flag) does not support newlines in filenames"
            return 2
        fi
        if [ -n "$YSH_POSITIONAL_REST" ]; then
            ysh_error "multiple inputs do not support newlines in filenames"
            return 2
        fi
    fi

    if [ -n "$YSH_POSITIONAL_REST" ]; then
        if [ -z "$YSH_INPUT_FILE" ]; then
            ysh_error "multiple inputs require an explicit query"
            return 2
        fi
        YSH_INPUT_FILES="${YSH_INPUT_FILE}
${YSH_POSITIONAL_REST}"
    fi

    if [ "$YSH_INPUT_FORMAT" != yaml ]; then
        if [ -n "$YSH_INPUT_FILES" ] || [ "$YSH_EVAL_ALL" -eq 1 ]; then
            ysh_error "non-YAML input currently accepts one document at a time"
            return 2
        fi
        if [ "$YSH_INPLACE" -eq 1 ] || [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; then
            ysh_error "source-aware edits currently require YAML input"
            return 2
        fi
    fi
    if [ -n "$YSH_PATCH_TARGET_FILE" ] && { [ "$YSH_INPLACE" -eq 1 ] || [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; }; then
        ysh_error "--generate-patch cannot be combined with an edit transaction"
        return 2
    fi

    if [ "$YSH_CHECK" -eq 1 ] && [ "$YSH_INPLACE" -eq 1 ]; then
        ysh_error "--check cannot be combined with --inplace"
        return 2
    fi
    if [ "$YSH_DIFF" -eq 1 ] && { [ "$YSH_INPLACE" -eq 1 ] || [ "$YSH_CHECK" -eq 1 ]; }; then
        ysh_error "--diff cannot be combined with --inplace or --check"
        return 2
    fi
    if { [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; } && [ "$YSH_EXIT_STATUS" -eq 1 ]; then
        ysh_error "--check and --diff cannot be combined with --exit-status"
        return 2
    fi
    if [ "$YSH_CHECK" -eq 1 ]; then
        YSH_INPLACE=1
    fi
    if [ "$YSH_DIFF" -eq 1 ]; then
        YSH_INPLACE=1
    fi
    if [ "$YSH_PRESERVE_ONLY" -eq 1 ] && [ "$YSH_INPLACE" -eq 0 ]; then
        ysh_error "--preserve-only requires --inplace, --check, or --diff"
        return 2
    fi
    if [ "$YSH_INPLACE" -eq 1 ]; then
        if [ "$YSH_NULL_INPUT" -eq 1 ]; then
            ysh_error "$(ysh_edit_mode_flag) cannot be combined with --null-input"
            return 2
        fi
        if [ -z "$YSH_INPUT_FILE" ] || [ "$YSH_INPUT_FILE" = "-" ]; then
            ysh_error "$(ysh_edit_mode_flag) requires an input file"
            return 2
        fi
        if [ -z "$YSH_INPUT_FILES" ]; then
            YSH_INPUT_FILES=$YSH_INPUT_FILE
        fi
        ysh_require_edit_commands || return $?
        ysh_run_edit_transaction
        YSH_TRANSACTION_RESULT=$?
        if { [ "$YSH_CHECK" -eq 1 ] || [ "$YSH_DIFF" -eq 1 ]; } &&
            [ "$YSH_TRANSACTION_RESULT" -ne 0 ] && [ "$YSH_TRANSACTION_RESULT" -ne 1 ]; then
            return 2
        fi
        return "$YSH_TRANSACTION_RESULT"
    fi

    if [ -n "$YSH_INPUT_FILES" ]; then
        ysh_run_files
        return $?
    fi
    if [ "$YSH_EVAL_ALL" -eq 1 ]; then
        YSH_ALL_DOCUMENTS=0
    fi

    ysh_run_awk
}

if [ "${YSH_LIB:-0}" != 1 ]; then
    ysh_main "$@"
    exit $?
fi
