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

function leading_horizontal_width(value) {
    return match(value, /[^ \t]/) ? RSTART - 1 : length(value)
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

function codec_slice_chunks_into(value, chunks, count,    len, half) {
    len = length(value)
    if (len <= 512) {
        if (len > 0) chunks[++count] = value
        return count
    }
    half = int(len / 2)
    count = codec_slice_chunks_into(substr(value, 1, half), chunks, count)
    return codec_slice_chunks_into(substr(value, half + 1), chunks, count)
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

function json_escape_chunk(value,    result, i, len, char, byte, mlen) {
    if (!index(value, "\\") && !index(value, "\"") && value !~ JSON_CTRL_RE &&
        !(has_nul_char && index(value, CHR_NUL)) &&
        (codec_toml_nul_marker == "" || !index(value, codec_toml_nul_marker))) {
        return value
    }
    result = ""
    len = length(value)
    mlen = length(codec_toml_nul_marker)
    for (i = 1; i <= len; i++) {
        if (mlen > 0 && substr(value, i, mlen) == codec_toml_nul_marker) {
            result = result "\\u0000"
            i += mlen - 1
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

function json_escape(value,    chunks, count, i, pos, mlen, out, out_n, rest) {
    if (!index(value, "\\") && !index(value, "\"") && value !~ JSON_CTRL_RE &&
        !(has_nul_char && index(value, CHR_NUL)) &&
        (codec_toml_nul_marker == "" || !index(value, codec_toml_nul_marker))) {
        return value
    }
    if (length(value) <= 512) {
        return json_escape_chunk(value)
    }
    if (codec_toml_nul_marker != "" && index(value, codec_toml_nul_marker)) {
        mlen = length(codec_toml_nul_marker)
        rest = value
        out_n = 0
        while ((pos = index(rest, codec_toml_nul_marker)) > 0) {
            if (pos > 1) {
                out[++out_n] = json_escape(substr(rest, 1, pos - 1))
            }
            out[++out_n] = "\\u0000"
            rest = substr(rest, pos + mlen)
        }
        if (rest != "") {
            out[++out_n] = json_escape(rest)
        }
        return codec_join_chunks(out, out_n)
    }
    count = codec_slice_chunks_into(value, chunks, 0)
    for (i = 1; i <= count; i++) {
        chunks[i] = json_escape_chunk(chunks[i])
    }
    return codec_join_chunks(chunks, count)
}

function json_quote(value) {
    return "\"" json_escape(value) "\""
}

