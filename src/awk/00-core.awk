function fail(message) {
    print "Error: " message > "/dev/stderr"
    exit_status = 1
    exit 1
}

function trim(value) {
    sub(/^[[:space:]]+/, "", value)
    sub(/[[:space:]]+$/, "", value)
    return value
}

function trim_left_horizontal(value) {
    sub(/^[ \t]+/, "", value)
    return value
}

function trim_right_horizontal(value) {
    sub(/[ \t]+$/, "", value)
    return value
}

function leading_horizontal_width(value,    copy) {
    copy = value
    sub(/[^ \t].*$/, "", copy)
    return length(copy)
}

function trailing_backslash_count(value, position,    count) {
    count = 0
    while (position > 0 && substr(value, position, 1) == "\\") {
        count++
        position--
    }
    return count
}

function trim_quoted_right(value, double_quoted) {
    if (double_quoted && match(value, /\\[ \t]+$/)) {
        if (trailing_backslash_count(value, RSTART) % 2 == 1) {
            return substr(value, 1, RSTART + 1)
        }
    }
    return trim_right_horizontal(value)
}

function base_integer(value, base,    result, i, char, digit) {
    result = 0
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (char >= "0" && char <= "9") {
            digit = char + 0
        } else {
            digit = index("abcdef", tolower(char)) + 9
        }
        result = result * base + digit
    }
    return sprintf("%.0f", result)
}

function codec_join_chunks(chunks, count,    i, next_count) {
    if (count <= 0) {
        return ""
    }
    while (count > 1) {
        next_count = 0
        for (i = 1; i <= count; i += 2) {
            if (i < count) {
                chunks[++next_count] = chunks[i] chunks[i + 1]
            } else {
                chunks[++next_count] = chunks[i]
            }
        }
        count = next_count
    }
    return chunks[1]
}

function json_escape(value,    result, i, char, byte) {
    if (!index(value, "\\") && !index(value, "\"") && value !~ JSON_CTRL_RE &&
        !(has_nul_char && index(value, CHR_NUL)) &&
        (codec_toml_nul_marker == "" || !index(value, codec_toml_nul_marker))) {
        return value
    }
    result = ""
    for (i = 1; i <= length(value); i++) {
        if (codec_toml_nul_marker != "" && substr(value, i, length(codec_toml_nul_marker)) == codec_toml_nul_marker) {
            result = result "\\u0000"
            i += length(codec_toml_nul_marker) - 1
            continue
        }
        char = substr(value, i, 1)
        if (char == "\\") {
            result = result "\\\\"
        } else if (char == "\"") {
            result = result "\\\""
        } else if (char == "\n") {
            result = result "\\n"
        } else if (char == "\r") {
            result = result "\\r"
        } else if (char == "\t") {
            result = result "\\t"
        } else if (char == CHR_BS) {
            result = result "\\b"
        } else if (char == CHR_FF) {
            result = result "\\f"
        } else {
            byte = codec_byte(char)
            if (byte < 32 || byte == 127) result = result "\\u00" substr(codec_hex, int(byte / 16) + 1, 1) substr(codec_hex, (byte % 16) + 1, 1)
            else result = result char
        }
    }
    return result
}

function json_quote(value) {
    return "\"" json_escape(value) "\""
}

