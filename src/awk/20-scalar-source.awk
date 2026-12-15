function unicode_utf8(codepoint,    first, second, third, fourth) {
    if (codepoint <= 127) {
        return sprintf("%c", codepoint)
    }
    if (codepoint <= 2047) {
        first = 192 + int(codepoint / 64)
        second = 128 + (codepoint % 64)
        return sprintf("%c%c", first, second)
    }
    if (codepoint <= 65535) {
        first = 224 + int(codepoint / 4096)
        second = 128 + int((codepoint % 4096) / 64)
        third = 128 + (codepoint % 64)
        return sprintf("%c%c%c", first, second, third)
    }
    first = 240 + int(codepoint / 262144)
    second = 128 + int((codepoint % 262144) / 4096)
    third = 128 + int((codepoint % 4096) / 64)
    fourth = 128 + (codepoint % 64)
    return sprintf("%c%c%c%c", first, second, third, fourth)
}

function decode_double_quoted(value,    in_chunks, in_count, in_idx, win, out_chunks, out_count, out_buf, pos, next_char, digits, count, codepoint) {
    if (!index(value, "\\")) {
        return value
    }
    if (!escape_table_ready) {
        escape_literal["n"] = "\n"
        escape_literal["r"] = "\r"
        escape_literal["t"] = "\t"
        escape_literal["b"] = sprintf("%c", 8)
        escape_literal["0"] = sprintf("%c", 0)
        escape_literal["a"] = sprintf("%c", 7)
        escape_literal["v"] = sprintf("%c", 11)
        escape_literal["f"] = sprintf("%c", 12)
        escape_literal["e"] = sprintf("%c", 27)
        escape_literal[" "] = " "
        escape_literal["\t"] = "\t"
        escape_literal["_"] = unicode_utf8(160)
        escape_literal["N"] = unicode_utf8(133)
        escape_literal["L"] = unicode_utf8(8232)
        escape_literal["P"] = unicode_utf8(8233)
        escape_literal["/"] = "/"
        escape_literal["\\"] = "\\"
        escape_literal["\""] = "\""
        escape_table_ready = 1
    }
    in_count = codec_slice_chunks_into(value, in_chunks, 0)
    in_idx = 1
    win = in_chunks[1]
    out_count = 0
    out_buf = ""
    while (1) {
        pos = index(win, "\\")
        if (!pos) {
            out_buf = out_buf win
            if (in_idx >= in_count) {
                break
            }
            if (length(out_buf) >= 512) {
                out_chunks[++out_count] = out_buf
                out_buf = ""
            }
            win = in_chunks[++in_idx]
            continue
        }
        if (pos > 1) {
            out_buf = out_buf substr(win, 1, pos - 1)
            win = substr(win, pos)
        }
        while (length(win) < 12 && in_idx < in_count) {
            win = win in_chunks[++in_idx]
        }
        if (length(win) == 1) {
            out_buf = out_buf "\\"
            break
        }
        next_char = substr(win, 2, 1)
        if (next_char in escape_literal) {
            out_buf = out_buf escape_literal[next_char]
            win = substr(win, 3)
        } else if (next_char == "x") {
            digits = substr(win, 3, 2)
            if (length(digits) != 2 || digits !~ /^[0-9a-fA-F]+$/) {
                fail("invalid hexadecimal escape on line " NR)
            }
            out_buf = out_buf unicode_utf8(base_integer(digits, 16) + 0)
            win = substr(win, 5)
        } else if (next_char == "u" || next_char == "U") {
            count = next_char == "u" ? 4 : 8
            digits = substr(win, 3, count)
            if (length(digits) != count || digits !~ /^[0-9a-fA-F]+$/) {
                fail("invalid Unicode escape on line " NR)
            }
            codepoint = base_integer(digits, 16) + 0
            if (codepoint > 1114111 || (codepoint >= 55296 && codepoint <= 57343)) {
                fail("invalid Unicode code point on line " NR)
            }
            out_buf = out_buf unicode_utf8(codepoint)
            win = substr(win, 3 + count)
        } else {
            fail("invalid escape sequence on line " NR)
        }
        if (length(out_buf) >= 512) {
            out_chunks[++out_count] = out_buf
            out_buf = ""
        }
    }
    if (out_buf != "") {
        out_chunks[++out_count] = out_buf
    }
    return codec_join_chunks(out_chunks, out_count)
}

function fold_quoted_scalar(value, double_quoted,    count, i, line, buf, chunks, cc, content, breaks, escaped_break, quoted_line) {
    count = split(value, quoted_line, /\n/)
    buf = ""
    cc = 0
    breaks = 0
    escaped_break = 0

    for (i = 1; i <= count; i++) {
        line = quoted_line[i]
        if (i == 1) {
            content = trim_quoted_right(line, double_quoted)
        } else if (i == count) {
            content = trim_left_horizontal(line)
        } else {
            content = trim_quoted_right(trim_left_horizontal(line), double_quoted)
        }

        if (escaped_break) {
            buf = buf content
            escaped_break = 0
            breaks = 0
        } else if (content != "") {
            if (breaks == 1) {
                buf = buf " "
            } else {
                while (breaks > 1) {
                    buf = buf "\n"
                    breaks--
                }
            }
            buf = buf content
            breaks = 0
        }

        if (i < count && double_quoted && content != "" &&
            trailing_backslash_count(content, length(content)) % 2 == 1) {
            buf = substr(buf, 1, length(buf) - 1)
            escaped_break = 1
        } else if (i < count) {
            breaks++
        }
        if (length(buf) >= 512) {
            chunks[++cc] = buf
            buf = ""
        }
    }

    if (breaks == 1) {
        buf = buf " "
    } else {
        while (breaks > 1) {
            buf = buf "\n"
            breaks--
        }
    }
    if (buf != "") {
        chunks[++cc] = buf
    }
    return codec_join_chunks(chunks, cc)
}

function scalar_value(value,    quote, inner) {
    value = trim(value)
    quote = SQ

    if (length(value) >= 2 && substr(value, 1, 1) == "\"" && substr(value, length(value), 1) == "\"") {
        inner = substr(value, 2, length(value) - 2)
        if (index(inner, "\n")) {
            inner = fold_quoted_scalar(inner, 1)
        }
        return decode_double_quoted(inner)
    }

    if (length(value) >= 2 && substr(value, 1, 1) == quote && substr(value, length(value), 1) == quote) {
        value = substr(value, 2, length(value) - 2)
        if (index(value, "\n")) {
            value = fold_quoted_scalar(value, 0)
        }
        gsub(quote quote, quote, value)
    }
    return value
}

function scalar_type(raw, tag, value,    lowered, normalized_tag, first) {
    if (tag != "") {
        normalized_tag = tag
        sub(/^tag:yaml.org,2002:/, "", normalized_tag)
        if (normalized_tag == "str") {
            return "string"
        }
        if (normalized_tag == "null" || normalized_tag == "bool" || normalized_tag == "int" || normalized_tag == "float" || normalized_tag == "timestamp") {
            return normalized_tag
        }
        return "tagged"
    }

    raw = trim(raw)
    first = substr(raw, 1, 1)
    if ((first == "\"" && substr(raw, length(raw), 1) == "\"") ||
        (first == SQ && substr(raw, length(raw), 1) == SQ)) {
        return "string"
    }

    if (value == "" || value == "~") {
        return "null"
    }
    if (value ~ /^(0|[1-9][0-9]*)$/) {
        return "int"
    }
    first = substr(value, 1, 1)
    if (index("0123456789+-.", first)) {
        if (value ~ /^[-+]?(0|[1-9][0-9_]*)$/ || value ~ /^[-+]?0b[01_]+$/ || value ~ /^[-+]?0o[0-7_]+$/ || value ~ /^[-+]?0x[0-9a-fA-F_]+$/) {
            return "int"
        }
        if (value ~ /^[-+]?[0-9][0-9_]*\.[0-9_]*([eE][-+]?[0-9]+)?$/ ||
            value ~ /^[-+]?\.[0-9_]+([eE][-+]?[0-9]+)?$/ ||
            value ~ /^[-+]?[0-9][0-9_]*[eE][-+]?[0-9]+$/ || tolower(value) ~ /^[-+]?\.(inf|nan)$/) {
            return "float"
        }
        if (value ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]([Tt]|[[:space:]]|$)/) {
            return "timestamp"
        }
        return "string"
    }
    if (first == "n" || first == "N" || first == "t" || first == "T" || first == "f" || first == "F") {
        lowered = tolower(value)
        if (lowered == "null") {
            return "null"
        }
        if (lowered == "true" || lowered == "false") {
            return "bool"
        }
    }
    return "string"
}

function presentation_comment_position(value,    i, len, char, previous, quote, escaped, braces, brackets, chunks, cn, ci, chunk, clen, base, skip_sq, next_c) {
    if (!index(value, "#")) {
        return 0
    }
    quote = ""
    escaped = 0
    braces = 0
    brackets = 0
    len = length(value)
    if (len <= 512) {
        for (i = 1; i <= len; i++) {
            char = substr(value, i, 1)
            previous = (i > 1 ? substr(value, i - 1, 1) : "")

            if (quote != "") {
                if (escaped) {
                    escaped = 0
                } else if (quote == "\"" && char == "\\") {
                    escaped = 1
                } else if (quote == SQ && char == SQ && substr(value, i + 1, 1) == SQ) {
                    i++
                } else if (char == quote) {
                    quote = ""
                }
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}" && braces > 0) {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]" && brackets > 0) {
                brackets--
            } else if (char == "#" && braces == 0 && brackets == 0 && (i == 1 || previous ~ /[[:space:]]/)) {
                return i
            }
        }
        return 0
    }
    cn = codec_slice_chunks_into(value, chunks, 0)
    previous = ""
    base = 0
    skip_sq = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = chunks[ci]
        clen = length(chunk)
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
            if (skip_sq) {
                skip_sq = 0
                previous = char
                continue
            }
            if (quote != "") {
                if (escaped) {
                    escaped = 0
                } else if (quote == "\"" && char == "\\") {
                    escaped = 1
                } else if (quote == SQ && char == SQ) {
                    next_c = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(chunks[ci + 1], 1, 1) : "")
                    if (next_c == SQ) {
                        if (i < clen) i++
                        else skip_sq = 1
                    } else {
                        quote = ""
                    }
                } else if (char == quote) {
                    quote = ""
                }
                previous = char
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}" && braces > 0) {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]" && brackets > 0) {
                brackets--
            } else if (char == "#" && braces == 0 && brackets == 0 && (previous == "" || previous ~ /[[:space:]]/)) {
                return base + i
            }
            previous = char
        }
        base += clen
    }
    return 0
}

function strip_inline_comment(value,    comment_at) {
    comment_at = presentation_comment_position(value)
    return trim(comment_at ? substr(value, 1, comment_at - 1) : value)
}

function strip_flow_line_comment(value,    i, len, char, previous, quote, escaped, chunks, cn, ci, chunk, clen, base, skip_sq, next_c) {
    if (!index(value, "#")) {
        return trim(value)
    }
    quote = ""
    escaped = 0
    len = length(value)
    if (len <= 512) {
        for (i = 1; i <= len; i++) {
            char = substr(value, i, 1)
            previous = i > 1 ? substr(value, i - 1, 1) : ""
            if (escaped) {
                escaped = 0
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ && substr(value, i + 1, 1) == SQ) {
                    i++
                    continue
                }
                if (char == quote) {
                    quote = ""
                }
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "#" && (i == 1 || previous ~ /[[:space:]]/)) {
                return trim(substr(value, 1, i - 1))
            }
        }
        return trim(value)
    }
    cn = codec_slice_chunks_into(value, chunks, 0)
    previous = ""
    base = 0
    skip_sq = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = chunks[ci]
        clen = length(chunk)
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
            if (skip_sq) {
                skip_sq = 0
                previous = char
                continue
            }
            if (escaped) {
                escaped = 0
                previous = char
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                previous = char
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ) {
                    next_c = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(chunks[ci + 1], 1, 1) : "")
                    if (next_c == SQ) {
                        if (i < clen) i++
                        else skip_sq = 1
                        previous = char
                        continue
                    }
                }
                if (char == quote) {
                    quote = ""
                }
                previous = char
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "#" && (previous == "" || previous ~ /[[:space:]]/)) {
                return trim(substr(value, 1, base + i - 1))
            }
            previous = char
        }
        base += clen
    }
    return trim(value)
}

function parser_pending_comment_add(raw, source_line,    text) {
    text = raw
    sub(/^[[:space:]]*#[ ]?/, "", text)
    if (parser_pending_comment != "") parser_pending_comment = parser_pending_comment "\n"
    parser_pending_comment = parser_pending_comment text
    if (!parser_pending_comment_start) parser_pending_comment_start = source_line
    parser_pending_comment_end = source_line
}

function parser_record_content(node, as_key) {
    if (parser_pending_comment != "") {
        has_any_comment = 1
        if (as_key) {
            node_key_head_comment[node] = parser_pending_comment
            node_key_head_comment_start[node] = parser_pending_comment_start
            node_key_head_comment_end[node] = parser_pending_comment_end
        } else {
            node_head_comment[node] = parser_pending_comment
            node_head_comment_start[node] = parser_pending_comment_start
            node_head_comment_end[node] = parser_pending_comment_end
        }
        parser_pending_comment = ""
        parser_pending_comment_start = 0
        parser_pending_comment_end = 0
    }
    parser_last_content_node = node
    parser_last_content_is_key = as_key
}

function parser_flush_pending_foot() {
    if (parser_pending_comment == "" || !parser_last_content_node) return
    has_any_comment = 1
    if (parser_last_content_is_key) {
        node_key_foot_comment[parser_last_content_node] = parser_pending_comment
        node_key_foot_comment_start[parser_last_content_node] = parser_pending_comment_start
        node_key_foot_comment_end[parser_last_content_node] = parser_pending_comment_end
    } else {
        node_foot_comment[parser_last_content_node] = parser_pending_comment
        node_foot_comment_start[parser_last_content_node] = parser_pending_comment_start
        node_foot_comment_end[parser_last_content_node] = parser_pending_comment_end
    }
    parser_pending_comment = ""
    parser_pending_comment_start = 0
    parser_pending_comment_end = 0
}

function start_flow_line(value,    prefix) {
    prefix = value
    sub(/[^ ].*$/, "", prefix)
    return prefix strip_flow_line_comment(value)
}

function flow_position_start(value, source_line,    len) {
    active_flow_position_map = ++flow_position_serial
    flow_comment_pos_count[active_flow_position_map] = 0
    if (!need_positions) {
        flow_span_count[active_flow_position_map] = 0
        flow_span_max[active_flow_position_map] = 0
        return
    }
    len = length(value)
    flow_span_count[active_flow_position_map] = 1
    flow_span_start[active_flow_position_map, 1] = 1
    flow_span_end[active_flow_position_map, 1] = len
    flow_span_line[active_flow_position_map, 1] = source_line
    flow_span_col[active_flow_position_map, 1] = 1
    flow_span_has_space[active_flow_position_map, 1] = 0
    flow_span_max[active_flow_position_map] = len
}

function flow_position_append(raw, value, source_line, base_len,    position, offset, idx, len) {
    if (!active_flow_position_map || !need_positions) return
    position = base_len + 1
    offset = index(raw, value)
    if (!offset) offset = 1
    len = length(value)
    idx = ++flow_span_count[active_flow_position_map]
    flow_span_start[active_flow_position_map, idx] = position
    flow_span_end[active_flow_position_map, idx] = position + len
    flow_span_line[active_flow_position_map, idx] = source_line
    flow_span_col[active_flow_position_map, idx] = offset
    flow_span_has_space[active_flow_position_map, idx] = 1
    flow_span_max[active_flow_position_map] = position + len
}

function flow_pending_comment_add(raw, source_line,    text) {
    text = raw
    sub(/^[[:space:]]*#[ ]?/, "", text)
    if (multiline_flow_pending_comment != "") multiline_flow_pending_comment = multiline_flow_pending_comment "\n"
    multiline_flow_pending_comment = multiline_flow_pending_comment text
    if (!multiline_flow_pending_start) multiline_flow_pending_start = source_line
    multiline_flow_pending_end = source_line
}

function flow_position_bind_pending(position,    ci) {
    if (!active_flow_position_map || multiline_flow_pending_comment == "") return
    flow_position_comment[active_flow_position_map, position] = multiline_flow_pending_comment
    flow_position_comment_start[active_flow_position_map, position] = multiline_flow_pending_start
    flow_position_comment_end[active_flow_position_map, position] = multiline_flow_pending_end
    ci = ++flow_comment_pos_count[active_flow_position_map]
    flow_comment_pos_list[active_flow_position_map, ci] = position
    multiline_flow_pending_comment = ""
    multiline_flow_pending_start = 0
    multiline_flow_pending_end = 0
}

function flow_position_take_comment(position, node, as_key,    key) {
    if (!active_flow_position_map || !flow_comment_pos_count[active_flow_position_map]) return
    key = active_flow_position_map SUBSEP position
    if (!(key in flow_position_comment)) return
    has_any_comment = 1
    if (as_key) {
        node_key_head_comment[node] = flow_position_comment[key]
        node_key_head_comment_start[node] = flow_position_comment_start[key]
        node_key_head_comment_end[node] = flow_position_comment_end[key]
    } else {
        node_head_comment[node] = flow_position_comment[key]
        node_head_comment_start[node] = flow_position_comment_start[key]
        node_head_comment_end[node] = flow_position_comment_end[key]
    }
    delete flow_position_comment[key]
    delete flow_position_comment_start[key]
    delete flow_position_comment_end[key]
}

function flow_position_find_span(position,    lo, hi, mid) {
    if (!active_flow_position_map || position < 1 || position > flow_span_max[active_flow_position_map]) return 0
    lo = 1
    hi = flow_span_count[active_flow_position_map]
    while (lo <= hi) {
        mid = int((lo + hi) / 2)
        if (position < flow_span_start[active_flow_position_map, mid]) {
            hi = mid - 1
        } else if (position > flow_span_end[active_flow_position_map, mid]) {
            lo = mid + 1
        } else {
            return mid
        }
    }
    return 0
}

function flow_position_source_line(position, fallback,    idx) {
    idx = flow_position_find_span(position)
    return idx ? flow_span_line[active_flow_position_map, idx] : fallback
}

function flow_position_source_column(position, fallback,    idx, start) {
    idx = flow_position_find_span(position)
    if (!idx) return fallback
    start = flow_span_start[active_flow_position_map, idx]
    if (!flow_span_has_space[active_flow_position_map, idx]) {
        return position
    }
    if (position == start) {
        return flow_span_col[active_flow_position_map, idx]
    }
    return flow_span_col[active_flow_position_map, idx] + (position - start - 1)
}

function flow_position_clear(    i, count, pos) {
    if (!active_flow_position_map) return
    count = flow_span_count[active_flow_position_map]
    for (i = 1; i <= count; i++) {
        delete flow_span_start[active_flow_position_map, i]
        delete flow_span_end[active_flow_position_map, i]
        delete flow_span_line[active_flow_position_map, i]
        delete flow_span_col[active_flow_position_map, i]
        delete flow_span_has_space[active_flow_position_map, i]
    }
    delete flow_span_count[active_flow_position_map]
    delete flow_span_max[active_flow_position_map]
    count = flow_comment_pos_count[active_flow_position_map]
    for (i = 1; i <= count; i++) {
        pos = flow_comment_pos_list[active_flow_position_map, i]
        delete flow_comment_pos_list[active_flow_position_map, i]
        delete flow_position_comment[active_flow_position_map, pos]
        delete flow_position_comment_start[active_flow_position_map, pos]
        delete flow_position_comment_end[active_flow_position_map, pos]
    }
    delete flow_comment_pos_count[active_flow_position_map]
    active_flow_position_map = 0
    multiline_flow_pending_comment = ""
    multiline_flow_pending_start = 0
    multiline_flow_pending_end = 0
}

function flow_continuation_indent(value,    prefix, indent, clean, separator) {
    prefix = value
    sub(/[^ ].*$/, "", prefix)
    indent = length(prefix)
    clean = trim(substr(value, indent + 1))
    if (clean ~ /^---[[:space:]]/) {
        clean = trim(substr(clean, 4))
    }
    if (clean ~ /^-[[:space:]]/) {
        return indent + 1
    }
    separator = find_mapping_separator(clean, 1)
    return separator ? indent + 1 : indent
}

function flow_opening(value,    square, brace) {
    square = index(value, "[")
    brace = index(value, "{")
    if (square && (!brace || square < brace)) {
        return "["
    }
    return brace ? "{" : ""
}

function find_top_level_colon(value, require_space,    i, len, char, next_char, previous, quote, escaped, braces, brackets, pos, chunks, cn, ci, chunk, clen, base, skip_sq, next_c, first, last, inner) {
    pos = index(value, ":")
    if (!pos) {
        return 0
    }
    if (!index(value, "\"") && !index(value, SQ) && !index(value, "[") && !index(value, "{")) {
        if (!require_space) {
            return pos
        }
        next_char = substr(value, pos + 1, 1)
        if (next_char == "" || next_char == " " || next_char == "\t") {
            return pos
        }
        return match(value, /:([ \t]|$)/) ? RSTART : 0
    }
    len = length(value)
    first = substr(value, 1, 1)
    last = substr(value, len, 1)
    if ((first == "{" && last == "}") || (first == "[" && last == "]")) {
        inner = substr(value, 2, len - 2)
        if (!index(inner, "{") && !index(inner, "}") && !index(inner, "[") && !index(inner, "]") &&
            !index(inner, "\"") && !index(inner, SQ)) {
            return 0
        }
    }
    quote = ""
    escaped = 0
    braces = 0
    brackets = 0
    if (len <= 512) {
        for (i = 1; i <= len; i++) {
            char = substr(value, i, 1)
            previous = i > 1 ? substr(value, i - 1, 1) : ""
            if (escaped) {
                escaped = 0
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ && substr(value, i + 1, 1) == SQ) {
                    i++
                    continue
                }
                if (char == quote) {
                    quote = ""
                }
                continue
            }
            if ((char == "\"" || char == SQ) &&
                (i == 1 || previous ~ /[[:space:]\[{},]/)) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}" && braces > 0) {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]" && brackets > 0) {
                brackets--
            } else if (char == ":" && braces == 0 && brackets == 0) {
                next_char = substr(value, i + 1, 1)
                if (!require_space || next_char == "" || next_char ~ /[[:space:]]/) {
                    return i
                }
            }
        }
        return 0
    }
    cn = codec_slice_chunks_into(value, chunks, 0)
    previous = ""
    base = 0
    skip_sq = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = chunks[ci]
        clen = length(chunk)
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
            if (skip_sq) {
                skip_sq = 0
                previous = char
                continue
            }
            if (escaped) {
                escaped = 0
                previous = char
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                previous = char
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ) {
                    next_c = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(chunks[ci + 1], 1, 1) : "")
                    if (next_c == SQ) {
                        if (i < clen) i++
                        else skip_sq = 1
                        previous = char
                        continue
                    }
                }
                if (char == quote) {
                    quote = ""
                }
                previous = char
                continue
            }
            if ((char == "\"" || char == SQ) &&
                (previous == "" || previous ~ /[[:space:]\[{},]/)) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}" && braces > 0) {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]" && brackets > 0) {
                brackets--
            } else if (char == ":" && braces == 0 && brackets == 0) {
                next_char = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(chunks[ci + 1], 1, 1) : "")
                if (!require_space || next_char == "" || next_char ~ /[[:space:]]/) {
                    return base + i
                }
            }
            previous = char
        }
        base += clen
    }
    return 0
}

function find_mapping_separator(value, require_space,    offset, remainder, space, separator) {
    if (!index(value, ":")) {
        return 0
    }
    if (value ~ /^\*[^[:space:]]+:$/ &&
        index(value, "[") == 0 && index(value, "]") == 0 &&
        index(value, "{") == 0 && index(value, "}") == 0 &&
        index(value, ",") == 0) {
        return 0
    }
    offset = 1
    remainder = value
    while (substr(remainder, 1, 1) == "&" || substr(remainder, 1, 1) == "!") {
        space = match(remainder, /[[:space:]]/)
        if (!space) {
            return 0
        }
        offset += space
        remainder = substr(remainder, space + 1)
        while (substr(remainder, 1, 1) ~ /[[:space:]]/) {
            remainder = substr(remainder, 2)
            offset++
        }
    }
    separator = find_top_level_colon(remainder, require_space)
    return separator ? offset + separator - 1 : 0
}

function split_flow(value, output, offsets,    count, start, i, len, char, quote, escaped, braces, brackets, raw, leading, chunks, cn, ci, chunk, clen, base, seg_start, seg_chunks, seg_cc, j, skip_sq, next_c) {
    count = 0
    start = 1
    quote = ""
    escaped = 0
    braces = 0
    brackets = 0

    if (trim(value) == "") {
        return 0
    }

    if (!index(value, "\"") && !index(value, SQ) && !index(value, "[") && !index(value, "{")) {
        count = split(value, output, ",")
        if (need_positions || (active_flow_position_map && flow_comment_pos_count[active_flow_position_map])) {
            start = 1
            for (i = 1; i <= count; i++) {
                raw = output[i]
                leading = leading_horizontal_width(raw)
                output[i] = trim(raw)
                offsets[i] = start + leading
                start += length(raw) + 1
            }
        } else {
            for (i = 1; i <= count; i++) {
                raw = output[i]
                sub(/^[[:space:]]+/, "", raw)
                sub(/[[:space:]]+$/, "", raw)
                output[i] = raw
                offsets[i] = 0
            }
        }
        return count
    }

    len = length(value)
    if (len <= 512) {
        for (i = 1; i <= len; i++) {
            char = substr(value, i, 1)
            if (escaped) {
                escaped = 0
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ && substr(value, i + 1, 1) == SQ) {
                    i++
                    continue
                }
                if (char == quote) {
                    quote = ""
                }
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}") {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]") {
                brackets--
            } else if (char == "," && braces == 0 && brackets == 0) {
                raw = substr(value, start, i - start)
                leading = leading_horizontal_width(raw)
                output[++count] = trim(raw)
                offsets[count] = start + leading
                start = i + 1
            }
        }
        raw = substr(value, start)
        leading = leading_horizontal_width(raw)
        output[++count] = trim(raw)
        offsets[count] = start + leading
        return count
    }

    cn = codec_slice_chunks_into(value, chunks, 0)
    base = 0
    seg_cc = 0
    skip_sq = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = chunks[ci]
        clen = length(chunk)
        seg_start = 1
        for (i = 1; i <= clen; i++) {
            if (skip_sq) {
                skip_sq = 0
                continue
            }
            char = substr(chunk, i, 1)
            if (escaped) {
                escaped = 0
                continue
            }
            if (quote == "\"" && char == "\\") {
                escaped = 1
                continue
            }
            if (quote != "") {
                if (quote == SQ && char == SQ) {
                    next_c = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(chunks[ci + 1], 1, 1) : "")
                    if (next_c == SQ) {
                        if (i < clen) i++
                        else skip_sq = 1
                        continue
                    }
                }
                if (char == quote) {
                    quote = ""
                }
                continue
            }
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "{") {
                braces++
            } else if (char == "}") {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]") {
                brackets--
            } else if (char == "," && braces == 0 && brackets == 0) {
                if (i > seg_start) {
                    seg_chunks[++seg_cc] = substr(chunk, seg_start, i - seg_start)
                }
                raw = seg_cc ? codec_join_chunks(seg_chunks, seg_cc) : ""
                for (j = 1; j <= seg_cc; j++) delete seg_chunks[j]
                seg_cc = 0
                leading = leading_horizontal_width(raw)
                output[++count] = trim(raw)
                offsets[count] = start + leading
                start = base + i + 1
                seg_start = i + 1
            }
        }
        if (seg_start <= clen) {
            seg_chunks[++seg_cc] = (seg_start == 1) ? chunk : substr(chunk, seg_start)
        }
        base += clen
    }
    raw = seg_cc ? codec_join_chunks(seg_chunks, seg_cc) : ""
    for (j = 1; j <= seg_cc; j++) delete seg_chunks[j]
    leading = leading_horizontal_width(raw)
    output[++count] = trim(raw)
    offsets[count] = start + leading
    return count
}

function expand_tag(token,    rest, position, handle, suffix, key) {
    if (token == "") {
        return ""
    }
    if (substr(token, 1, 2) == "!<" && substr(token, length(token), 1) == ">") {
        return substr(token, 3, length(token) - 3)
    }
    if (index(token, "[") || index(token, "]") || index(token, "{") ||
        index(token, "}") || index(token, ",")) {
        fail("invalid tag " token " on line " NR)
    }
    if (substr(token, 1, 2) == "!!") {
        key = document_index SUBSEP "!!"
        if (key in tag_prefix) {
            return tag_prefix[key] substr(token, 3)
        }
        return "tag:yaml.org,2002:" substr(token, 3)
    }
    if (substr(token, 1, 1) != "!") {
        fail("invalid tag " token " on line " NR)
    }

    rest = substr(token, 2)
    position = index(rest, "!")
    if (position) {
        handle = "!" substr(rest, 1, position)
        suffix = substr(rest, position + 1)
        key = document_index SUBSEP handle
        if (!(key in tag_prefix)) {
            fail("undefined tag handle " handle " on line " NR)
        }
        return tag_prefix[key] suffix
    }
    key = document_index SUBSEP "!"
    if (key in tag_prefix) {
        return tag_prefix[key] substr(token, 2)
    }
    return token
}

function valid_anchor_name(name) {
    if (name == "" || name ~ /[[:space:]]/) {
        return 0
    }
    if (index(name, "[") || index(name, "]") || index(name, "{") || index(name, "}") || index(name, ",")) {
        return 0
    }
    return 1
}

function parse_properties(value, source_line,    separator, token) {
    parsed_anchor = ""
    parsed_tag = ""
    value = trim(value)

    while (substr(value, 1, 1) == "&" || substr(value, 1, 1) == "!") {
        separator = match(value, /[[:space:]]/)
        if (separator) {
            token = substr(value, 1, separator - 1)
            value = trim(substr(value, separator + 1))
        } else {
            token = value
            value = ""
        }

        if (substr(token, 1, 1) == "&") {
            if (parsed_anchor != "") {
                fail("multiple anchors on one node on line " source_line)
            }
            parsed_anchor = substr(token, 2)
            if (!valid_anchor_name(parsed_anchor)) {
                fail("invalid anchor name on line " source_line)
            }
        } else {
            if (parsed_tag != "") {
                fail("multiple tags on one node on line " source_line)
            }
            parsed_tag = expand_tag(token)
        }
    }
    return value
}

