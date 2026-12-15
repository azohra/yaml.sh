function codec_initialize(    i, char) {
    codec_hex = "0123456789ABCDEF"
    codec_base64_alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    codec_toml_nul_marker = SUBSEP "YSH_TOML_NUL" SUBSEP
    CHR_BS = sprintf("%c", 8)
    CHR_FF = sprintf("%c", 12)
    CHR_NUL = sprintf("%c", 0)
    has_nul_char = (length(CHR_NUL) == 1)
    YAML_SPACES_64 = "                                                                "
    JSON_CTRL_RE = "["
    JSON_STR_CTRL_RE = "["
    TOML_CTRL_RE = "["
    XML_CTRL_RE = "["
    for (i = 1; i <= 255; i++) {
        char = sprintf("%c", i)
        codec_byte_value[char] = i
        if (i <= 31) {
            JSON_CTRL_RE = JSON_CTRL_RE char
            JSON_STR_CTRL_RE = JSON_STR_CTRL_RE char
            if (i != 9 && i != 10 && i != 13) {
                TOML_CTRL_RE = TOML_CTRL_RE char
                XML_CTRL_RE = XML_CTRL_RE char
            }
        } else if (i == 127) {
            JSON_CTRL_RE = JSON_CTRL_RE char
            TOML_CTRL_RE = TOML_CTRL_RE char
        }
    }
    JSON_CTRL_RE = JSON_CTRL_RE "]"
    JSON_STR_CTRL_RE = JSON_STR_CTRL_RE "]"
    TOML_CTRL_RE = TOML_CTRL_RE "]"
    XML_CTRL_RE = XML_CTRL_RE "]"
    for (i = 1; i <= length(codec_base64_alphabet); i++) {
        codec_base64_value[substr(codec_base64_alphabet, i, 1)] = i - 1
    }
    codec_random_state = (shuffle_seed + 0) % 2147483647
    if (codec_random_state <= 0) codec_random_state = 1
}

function codec_byte(char) {
    return codec_byte_value[char] + 0
}

function codec_base64_encode(value,    in_chunks, cn, ci, chunk, clen, carry, out_chunks, oc, buf, i, first, second, third, remaining) {
    if (value == "") return ""
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    carry = ""
    oc = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = carry in_chunks[ci]
        clen = length(chunk)
        carry = ""
        if (ci < cn && clen % 3 != 0) {
            carry = substr(chunk, clen - (clen % 3) + 1)
            clen -= clen % 3
        }
        buf = ""
        for (i = 1; i <= clen; i += 3) {
            remaining = clen - i + 1
            first = codec_byte(substr(chunk, i, 1))
            second = remaining > 1 ? codec_byte(substr(chunk, i + 1, 1)) : 0
            third = remaining > 2 ? codec_byte(substr(chunk, i + 2, 1)) : 0
            buf = buf substr(codec_base64_alphabet, int(first / 4) + 1, 1) \
                substr(codec_base64_alphabet, ((first % 4) * 16 + int(second / 16)) + 1, 1) \
                (remaining > 1 ? substr(codec_base64_alphabet, ((second % 16) * 4 + int(third / 64)) + 1, 1) : "=") \
                (remaining > 2 ? substr(codec_base64_alphabet, (third % 64) + 1, 1) : "=")
        }
        if (buf != "") out_chunks[++oc] = buf
    }
    return codec_join_chunks(out_chunks, oc)
}

function codec_base64_decode(value,    clean, in_chunks, cn, ci, chunk, clen, carry, out_chunks, oc, buf, i, first, second, third, fourth, char, padding, byte) {
    clean = value
    gsub(/[[:space:]]/, "", clean)
    if (length(clean) % 4 != 0) fail("invalid base64 length")
    if (clean == "") return ""
    cn = codec_slice_chunks_into(clean, in_chunks, 0)
    carry = ""
    oc = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = carry in_chunks[ci]
        clen = length(chunk)
        carry = ""
        if (ci < cn && clen % 4 != 0) {
            carry = substr(chunk, clen - (clen % 4) + 1)
            clen -= clen % 4
        }
        buf = ""
        for (i = 1; i <= clen; i += 4) {
            padding = 0
            char = substr(chunk, i, 1)
            if (!(char in codec_base64_value)) fail("invalid base64 character")
            first = codec_base64_value[char]
            char = substr(chunk, i + 1, 1)
            if (!(char in codec_base64_value)) fail("invalid base64 character")
            second = codec_base64_value[char]
            char = substr(chunk, i + 2, 1)
            if (char == "=") {
                third = 0
                padding = 2
            } else {
                if (!(char in codec_base64_value)) fail("invalid base64 character")
                third = codec_base64_value[char]
            }
            char = substr(chunk, i + 3, 1)
            if (char == "=") {
                fourth = 0
                if (!padding) padding = 1
            } else {
                if (padding || !(char in codec_base64_value)) fail("invalid base64 padding")
                fourth = codec_base64_value[char]
            }
            if (padding && (ci < cn || i + 3 != clen)) fail("base64 padding must end the input")
            if (padding == 2 && second % 16) fail("invalid base64 padding bits")
            if (padding == 1 && third % 4) fail("invalid base64 padding bits")
            byte = first * 4 + int(second / 16)
            if (!byte) fail("decoded base64 contains a NUL byte")
            buf = buf sprintf("%c", byte)
            if (padding < 2) {
                byte = (second % 16) * 16 + int(third / 4)
                if (!byte) fail("decoded base64 contains a NUL byte")
                buf = buf sprintf("%c", byte)
            }
            if (!padding) {
                byte = (third % 4) * 64 + fourth
                if (!byte) fail("decoded base64 contains a NUL byte")
                buf = buf sprintf("%c", byte)
            }
        }
        if (buf != "") out_chunks[++oc] = buf
    }
    return codec_join_chunks(out_chunks, oc)
}

function codec_uri_encode(value,    in_chunks, cn, ci, chunk, clen, out_chunks, oc, buf, i, char, byte) {
    if (value == "") return ""
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    oc = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = in_chunks[ci]
        clen = length(chunk)
        buf = ""
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
            if (char ~ /^[A-Za-z0-9_.~-]$/) {
                buf = buf char
            } else if (char == " ") {
                buf = buf "+"
            } else {
                byte = codec_byte(char)
                buf = buf "%" substr(codec_hex, int(byte / 16) + 1, 1) substr(codec_hex, (byte % 16) + 1, 1)
            }
        }
        out_chunks[++oc] = buf
    }
    return codec_join_chunks(out_chunks, oc)
}

function codec_uri_decode(value,    in_chunks, cn, ci, win, out_chunks, oc, buf, pos, piece, digits, byte) {
    if (value == "") return ""
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    ci = 1
    win = in_chunks[1]
    oc = 0
    buf = ""
    while (1) {
        pos = index(win, "%")
        if (!pos) {
            piece = win
            gsub(/\+/, " ", piece)
            buf = buf piece
            if (ci >= cn) break
            if (length(buf) >= 512) {
                out_chunks[++oc] = buf
                buf = ""
            }
            win = in_chunks[++ci]
            continue
        }
        if (pos > 1) {
            piece = substr(win, 1, pos - 1)
            gsub(/\+/, " ", piece)
            buf = buf piece
            win = substr(win, pos)
        }
        while (length(win) < 3 && ci < cn) {
            win = win in_chunks[++ci]
        }
        digits = substr(win, 2, 2)
        if (length(digits) != 2 || digits !~ /^[0-9A-Fa-f][0-9A-Fa-f]$/) fail("invalid URI escape")
        byte = base_integer(digits, 16) + 0
        if (!byte) fail("decoded URI contains a NUL byte")
        buf = buf sprintf("%c", byte)
        win = substr(win, 4)
        if (length(buf) >= 512) {
            out_chunks[++oc] = buf
            buf = ""
        }
    }
    if (buf != "") out_chunks[++oc] = buf
    return codec_join_chunks(out_chunks, oc)
}

function codec_shell_encode(value,    quote, in_chunks, cn, ci, chunk, clen, out_chunks, oc, buf, quoted, i, char) {
    if (value == "") return ""
    quote = SQ
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    oc = 0
    quoted = 0
    for (ci = 1; ci <= cn; ci++) {
        chunk = in_chunks[ci]
        clen = length(chunk)
        buf = ""
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
            if (char == quote) {
                if (quoted) {
                    buf = buf quote
                    quoted = 0
                }
                buf = buf "\\" quote
            } else if (quoted) {
                buf = buf char
            } else if (char ~ /^[A-Za-z0-9_.,:+=\/@%-]$/) {
                buf = buf char
            } else {
                buf = buf quote char
                quoted = 1
            }
        }
        out_chunks[++oc] = buf
    }
    if (quoted) out_chunks[++oc] = quote
    return codec_join_chunks(out_chunks, oc)
}

function codec_props_scalar(value,    escaped) {
    escaped = value
    gsub(/\\/, "\\\\", escaped)
    gsub(/\n/, "\\n", escaped)
    gsub(/\r/, "\\r", escaped)
    gsub(/\t/, "\\t", escaped)
    if (escaped ~ /^[[:space:]]/ || escaped ~ /[[:space:]]$/) escaped = json_quote(value)
    return escaped
}

function codec_props_walk(node, path,    resolved, result, i, child, next_path, key, collection) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        if (path == "") fail("properties encoding requires a mapping or sequence root")
        return path " = " codec_props_scalar(node_type[resolved] == "null" ? "null" : node_value[resolved]) "\n"
    }
    result = ""
    if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            next_path = path == "" ? (i - 1) : path "." (i - 1)
            result = result codec_props_walk(sequence_child[resolved, i], next_path)
        }
        return result
    }
    if (!(resolved in mapping_has_merge)) {
        for (i = 1; i <= mapping_count[resolved]; i++) {
            key = mapping_key[resolved, i]
            if (index(key, "\n") || index(key, "\r") || index(key, "=")) fail("property keys cannot contain newlines or equals signs")
            next_path = path == "" ? key : path "." key
            result = result codec_props_walk(mapping_child[resolved, i], next_path)
        }
        return result
    }
    collection = mapping_key_set(resolved)
    for (i = 1; i <= collection_count[collection]; i++) {
        key = collection_key[collection, i]
        if (index(key, "\n") || index(key, "\r") || index(key, "=")) fail("property keys cannot contain newlines or equals signs")
        next_path = path == "" ? key : path "." key
        child = mapping_lookup(resolved, key)
        result = result codec_props_walk(child, next_path)
    }
    return result
}

function codec_props_assign(root, path, value,    count, parts, current, i, index_value, child, wanted_kind) {
    count = split(path, parts, /\./)
    if (!count || parts[1] == "") fail("property key cannot be empty")
    current = root
    for (i = 1; i <= count; i++) {
        if (node_kind[current] == "mapping") {
            child = mapping_lookup(current, parts[i])
            if (i == count) {
                if (child) fail("duplicate property key: " path)
                add_mapping(current, parts[i], expression_scalar(value, "string"), 0, 0)
                break
            }
            wanted_kind = parts[i + 1] ~ /^(0|[1-9][0-9]*)$/ ? "sequence" : "mapping"
            if (!child) {
                child = new_node(wanted_kind, 0, "", "", "")
                add_mapping(current, parts[i], child, 0, 0)
            } else if (node_kind[child] != wanted_kind) fail("conflicting property path: " path)
            current = child
        } else if (node_kind[current] == "sequence") {
            if (parts[i] !~ /^(0|[1-9][0-9]*)$/) fail("property array segment must be a non-negative integer: " path)
            index_value = parts[i] + 1
            while (sequence_count[current] < index_value) add_sequence(current, expression_null(), 0)
            child = sequence_child[current, index_value]
            if (i == count) {
                if (node_type[child] != "null" || node_kind[child] != "scalar") fail("duplicate property key: " path)
                child = expression_scalar(value, "string")
                sequence_child[current, index_value] = child
                node_parent[child] = current
                node_parent_edge[child] = "index " (index_value - 1)
                break
            }
            wanted_kind = parts[i + 1] ~ /^(0|[1-9][0-9]*)$/ ? "sequence" : "mapping"
            if (node_kind[child] == "scalar" && node_type[child] == "null") {
                child = new_node(wanted_kind, 0, "", "", "")
                sequence_child[current, index_value] = child
                node_parent[child] = current
                node_parent_edge[child] = "index " (index_value - 1)
            } else if (node_kind[child] != wanted_kind) fail("conflicting property path: " path)
            current = child
        } else fail("conflicting property path: " path)
    }
}

function codec_props_decode(value,    root, line_count, lines, i, line, separator, key, item) {
    root = new_node("mapping", 0, "", "", "")
    line_count = split(value, lines, "\n")
    for (i = 1; i <= line_count; i++) {
        line = lines[i]
        sub(/\r$/, "", line)
        if (line ~ /^[[:space:]]*$/ || line ~ /^[[:space:]]*[#!]/) continue
        separator = index(line, "=")
        if (!separator) separator = index(line, ":")
        if (!separator) {
            if (!match(line, /[[:space:]]/)) fail("property entry requires a separator")
            separator = RSTART
        }
        key = trim(substr(line, 1, separator - 1))
        item = trim(substr(line, separator + 1))
        codec_props_assign(root, key, item)
    }
    return root
}

function codec_delimited_cell(node, separator,    resolved, value, escaped) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "scalar") fail("CSV and TSV encoding requires scalar cells")
    value = node_type[resolved] == "null" ? "null" : node_value[resolved]
    if (index(value, separator) || index(value, "\"") || index(value, "\n") || index(value, "\r") ||
        value ~ /^[[:space:]]/ || value ~ /[[:space:]]$/) {
        escaped = value
        gsub(/"/, "\"\"", escaped)
        return "\"" escaped "\""
    }
    return value
}

function codec_delimited_row(node, separator,    resolved, result, i) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence") fail("CSV and TSV rows must be arrays")
    result = ""
    for (i = 1; i <= sequence_count[resolved]; i++) {
        if (i > 1) result = result separator
        result = result codec_delimited_cell(sequence_child[resolved, i], separator)
    }
    return result
}

function codec_delimited_encode(node, separator,    resolved, first, chunks, cc, line, i, j, row, child, collection, key, header_count, headers) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence") fail("CSV and TSV encoding requires an array")
    if (!sequence_count[resolved]) return ""
    first = resolve_alias(sequence_child[resolved, 1])
    if (node_kind[first] == "scalar") return codec_delimited_row(resolved, separator)
    cc = 0
    if (node_kind[first] == "mapping") {
        if (!(first in mapping_has_merge)) {
            header_count = mapping_count[first]
            for (j = 1; j <= header_count; j++) headers[j] = mapping_key[first, j]
        } else {
            collection = mapping_key_set(first)
            header_count = collection_count[collection]
            for (j = 1; j <= header_count; j++) headers[j] = collection_key[collection, j]
        }
        line = ""
        for (j = 1; j <= header_count; j++) {
            key = headers[j]
            if (j > 1) line = line separator
            line = line codec_delimited_cell(expression_scalar(key, "string"), separator)
        }
        chunks[++cc] = line
        for (i = 1; i <= sequence_count[resolved]; i++) {
            row = resolve_alias(sequence_child[resolved, i])
            if (node_kind[row] != "mapping") fail("CSV and TSV object rows must be homogeneous")
            line = "\n"
            for (j = 1; j <= header_count; j++) {
                key = headers[j]
                if (j > 1) line = line separator
                child = mapping_lookup(row, key)
                line = line codec_delimited_cell(child ? child : expression_scalar("", "string"), separator)
            }
            chunks[++cc] = line
        }
        return codec_join_chunks(chunks, cc)
    }
    for (i = 1; i <= sequence_count[resolved]; i++) {
        chunks[++cc] = (i > 1 ? "\n" : "") codec_delimited_row(sequence_child[resolved, i], separator)
    }
    return codec_join_chunks(chunks, cc)
}

function codec_delimited_decode(value, separator,    row, column, field, field_chunks, fcc, quoted, after_quote, in_chunks, cn, ci, chunk, clen, i, char, next_char, skip_next, last_char, rows, columns, root, item, header, type, j, child) {
    row = 1
    column = 1
    field = ""
    fcc = 0
    quoted = 0
    after_quote = 0
    skip_next = 0
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    last_char = cn > 0 ? substr(in_chunks[cn], length(in_chunks[cn]), 1) : ""
    for (ci = 1; ci <= cn + 1; ci++) {
        chunk = (ci <= cn) ? in_chunks[ci] : "\n"
        clen = length(chunk)
        for (i = 1; i <= clen; i++) {
            if (skip_next) {
                skip_next = 0
                continue
            }
            char = substr(chunk, i, 1)
            next_char = (i < clen) ? substr(chunk, i + 1, 1) : (ci < cn ? substr(in_chunks[ci + 1], 1, 1) : "")
            if (quoted) {
                if (char == "\"" && next_char == "\"") {
                    field = field "\""
                    if (i < clen) i++
                    else skip_next = 1
                } else if (char == "\"") {
                    quoted = 0
                    after_quote = 1
                } else {
                    field = field char
                }
                if (length(field) >= 512) {
                    field_chunks[++fcc] = field
                    field = ""
                }
                continue
            }
            if (!after_quote && !fcc && field == "" && char == "\"") {
                quoted = 1
                continue
            }
            if (after_quote && char != separator && char != "\n" && char != "\r") fail("unexpected character after quoted CSV field")
            if (char == separator) {
                if (fcc) {
                    if (field != "") field_chunks[++fcc] = field
                    field = codec_join_chunks(field_chunks, fcc)
                    for (j = 1; j <= fcc; j++) delete field_chunks[j]
                    fcc = 0
                }
                codec_delimited_field[row, column++] = field
                field = ""
                after_quote = 0
            } else if (char == "\n" || char == "\r") {
                if (char == "\r" && next_char == "\n") {
                    if (i < clen) i++
                    else skip_next = 1
                }
                if (fcc) {
                    if (field != "") field_chunks[++fcc] = field
                    field = codec_join_chunks(field_chunks, fcc)
                    for (j = 1; j <= fcc; j++) delete field_chunks[j]
                    fcc = 0
                }
                codec_delimited_field[row, column] = field
                codec_delimited_columns[row] = column
                rows = row++
                column = 1
                field = ""
                after_quote = 0
            } else {
                if (char == "\"") fail("quote inside unquoted CSV field")
                field = field char
                if (length(field) >= 512) {
                    field_chunks[++fcc] = field
                    field = ""
                }
            }
        }
    }
    if (quoted) fail("unterminated quoted CSV field")
    if (rows > 1 && codec_delimited_columns[rows] == 1 && codec_delimited_field[rows, 1] == "" && (last_char == "\n" || last_char == "\r")) rows--
    root = new_node("sequence", 0, "", "", "")
    if (!rows) return root
    columns = codec_delimited_columns[1]
    for (j = 1; j <= columns; j++) {
        header = codec_delimited_field[1, j]
        if (header == "") fail("CSV and TSV headers cannot be empty")
        codec_delimited_header[j] = header
    }
    for (i = 2; i <= rows; i++) {
        if (codec_delimited_columns[i] > columns) fail("CSV and TSV rows cannot have more fields than the header")
        item = new_node("mapping", 0, "", "", "")
        for (j = 1; j <= columns; j++) {
            field = j <= codec_delimited_columns[i] ? codec_delimited_field[i, j] : ""
            type = scalar_type(field, "", field)
            child = expression_scalar(field, type)
            add_mapping(item, codec_delimited_header[j], child, 0, 0)
        }
        add_sequence(root, item, 0)
    }
    for (i = 1; i <= rows; i++) {
        for (j = 1; j <= codec_delimited_columns[i]; j++) delete codec_delimited_field[i, j]
        delete codec_delimited_columns[i]
    }
    for (j = 1; j <= columns; j++) delete codec_delimited_header[j]
    return root
}

function codec_toml_quote_run(source, position, quote,    count) {
    count = 3
    while (count < 5 && substr(source, position + count, 1) == quote) count++
    return count
}

function codec_strip_comment(value, marker,    result, i, char, quote, escaped, triple, next_three, quote_count, has_marker) {
    has_marker = 0
    for (i = 1; i <= length(marker); i++) {
        if (index(value, substr(marker, i, 1))) {
            has_marker = 1
            break
        }
    }
    if (!has_marker) return trim_right_horizontal(value)
    result = ""
    quote = ""
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        next_three = substr(value, i, 3)
        if (quote != "") {
            if (triple && next_three == quote quote quote) {
                quote_count = codec_toml_quote_run(value, i, quote)
                result = result substr(value, i, quote_count)
                i += quote_count - 1
                quote = ""
                triple = 0
            } else {
                result = result char
                if (quote == "\"" && char == "\\" && !escaped) escaped = 1
                else {
                    if (!triple && char == quote && !escaped) quote = ""
                    escaped = 0
                }
            }
        } else if (next_three == "\"\"\"" || next_three == "'''") {
            quote = char
            triple = 1
            result = result next_three
            i += 2
        } else if (char == "\"" || char == "'") {
            quote = char
            result = result char
        } else if (index(marker, char)) {
            while (i <= length(value) && substr(value, i, 1) != "\n") i++
            if (i <= length(value)) result = result "\n"
        } else {
            result = result char
        }
    }
    return trim_right_horizontal(result)
}

function codec_toml_next_statement(    line, statement, separator, complete, i, len, char, next_three, quote, triple, escaped, brackets, braces, quote_count, invalid_balance) {
    statement = ""
    separator = ""
    quote = ""
    triple = 0
    escaped = 0
    brackets = 0
    braces = 0
    invalid_balance = 0
    while (codec_toml_line_index <= codec_toml_line_count) {
        line = codec_toml_lines[codec_toml_line_index]
        delete codec_toml_lines[codec_toml_line_index]
        codec_toml_line_index++
        sub(/\r$/, "", line)
        if (statement == "" && trim(line) == "") continue
        statement = statement separator line
        separator = "\n"
        len = length(line)
        for (i = 1; i <= len; i++) {
            char = substr(line, i, 1)
            next_three = substr(line, i, 3)
            if (quote != "") {
                if (triple) {
                    if (next_three == quote quote quote) {
                        quote_count = codec_toml_quote_run(line, i, quote)
                        quote = ""
                        triple = 0
                        i += quote_count - 1
                    } else if (quote == "\"" && char == "\\") {
                        i++
                    }
                } else if (quote == "\"" && char == "\\" && !escaped) {
                    escaped = 1
                } else {
                    if (char == quote && !escaped) quote = ""
                    escaped = 0
                }
                continue
            }
            if (next_three == "\"\"\"" || next_three == "'''") {
                quote = char
                triple = 1
                i += 2
            } else if (char == "\"" || char == "'") {
                quote = char
            } else if (char == "#") {
                break
            } else if (char == "[") {
                brackets++
            } else if (char == "]") {
                brackets--
            } else if (char == "{") {
                braces++
            } else if (char == "}") {
                braces--
            }
            if (brackets < 0 || braces < 0) {
                invalid_balance = 1
                break
            }
        }
        if (!invalid_balance && quote == "" && brackets == 0 && braces == 0) {
            # Only strip comments once the whole statement is understood.  A # in a
            # multiline string is data, and line-at-a-time stripping loses that fact.
            complete = trim(codec_strip_comment(statement, "#"))
            if (complete != "") return complete
            statement = ""
            separator = ""
            quote = ""
            triple = 0
            escaped = 0
            brackets = 0
            braces = 0
            invalid_balance = 0
        }
    }
    if (statement != "") fail("unterminated TOML statement")
    return ""
}

function codec_toml_find_equals(value, start,    i, char, quote, escaped) {
    quote = ""
    for (i = start; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (quote != "") {
            if (quote == "\"" && char == "\\" && !escaped) escaped = 1
            else {
                if (char == quote && !escaped) quote = ""
                escaped = 0
            }
        } else if (char == "\"" || char == "'") quote = char
        else if (char == "=") return i
    }
    return 0
}

function codec_toml_inline_has_newline(value, start,    i, char, next_three, quote, triple, escaped, depth, brackets, quote_count) {
    depth = 0
    for (i = start; i <= length(value); i++) {
        char = substr(value, i, 1)
        next_three = substr(value, i, 3)
        if (quote != "") {
            if (triple && next_three == quote quote quote) {
                quote_count = codec_toml_quote_run(value, i, quote)
                quote = ""
                triple = 0
                i += quote_count - 1
            } else if (!triple && char == quote && !escaped) quote = ""
            else if (quote == "\"" && char == "\\" && !escaped) escaped = 1
            else escaped = 0
            continue
        }
        if (next_three == "\"\"\"" || next_three == "'''") {
            quote = char
            triple = 1
            i += 2
        } else if (char == "\"" || char == "'") quote = char
        else if (char == "{") depth++
        else if (char == "}" && --depth == 0) return 0
        else if (char == "[") brackets++
        else if (char == "]") brackets--
        else if ((char == "\n" || char == "\r") && brackets == 0) return 1
    }
    return 0
}

function codec_toml_skip_space() {
    while (codec_toml_position <= length(codec_toml_source) && substr(codec_toml_source, codec_toml_position, 1) ~ /[ \t\r\n]/) codec_toml_position++
}

function codec_toml_string(quote, triple,    result, char, digits, codepoint, count, quote_count, extra) {
    result = ""
    codec_toml_position += triple ? 3 : 1
    if (triple && substr(codec_toml_source, codec_toml_position, 2) == "\r\n") codec_toml_position += 2
    else if (triple && substr(codec_toml_source, codec_toml_position, 1) == "\n") codec_toml_position++
    while (codec_toml_position <= length(codec_toml_source)) {
        if (triple && substr(codec_toml_source, codec_toml_position, 3) == quote quote quote) {
            quote_count = codec_toml_quote_run(codec_toml_source, codec_toml_position, quote)
            extra = quote_count - 3
            while (extra > 0) {
                result = result quote
                extra--
            }
            codec_toml_position += quote_count
            return result
        }
        char = substr(codec_toml_source, codec_toml_position++, 1)
        if (!triple && char == quote) return result
        if (!triple && (char == "\n" || char == "\r")) fail("newline in single-line TOML string")
        if (quote == "'" || char != "\\") {
            result = result char
            continue
        }
        char = substr(codec_toml_source, codec_toml_position++, 1)
        if (triple && char ~ /[ \t]/) {
            while (substr(codec_toml_source, codec_toml_position, 1) ~ /[ \t]/) codec_toml_position++
            char = substr(codec_toml_source, codec_toml_position++, 1)
            if (char != "\n" && !(char == "\r" && substr(codec_toml_source, codec_toml_position, 1) == "\n")) fail("invalid TOML string escape")
            if (char == "\r") codec_toml_position++
            while (substr(codec_toml_source, codec_toml_position, 1) ~ /[ \t\r\n]/) codec_toml_position++
        } else if (triple && char == "\r" && substr(codec_toml_source, codec_toml_position, 1) == "\n") {
            codec_toml_position++
            while (substr(codec_toml_source, codec_toml_position, 1) ~ /[ \t\r\n]/) codec_toml_position++
        } else if (triple && char == "\n") {
            while (substr(codec_toml_source, codec_toml_position, 1) ~ /[ \t\r\n]/) codec_toml_position++
        } else if (char == "n") result = result "\n"
        else if (char == "r") result = result "\r"
        else if (char == "t") result = result "\t"
        else if (char == "b") result = result CHR_BS
        else if (char == "f") result = result CHR_FF
        else if (char == "\"") result = result "\""
        else if (char == "\\") result = result "\\"
        else if (char == "u" || char == "U") {
            count = char == "u" ? 4 : 8
            digits = substr(codec_toml_source, codec_toml_position, count)
            if (length(digits) != count || digits !~ /^[0-9A-Fa-f]+$/) fail("invalid TOML Unicode escape")
            codepoint = base_integer(digits, 16) + 0
            if (codepoint > 1114111 || (codepoint >= 55296 && codepoint <= 57343)) fail("invalid TOML Unicode code point")
            result = result (codepoint == 0 ? codec_toml_nul_marker : unicode_utf8(codepoint))
            codec_toml_position += count
        } else fail("invalid TOML string escape")
    }
    fail("unterminated TOML string")
}

function codec_toml_key_parts(value, parts,    position, count, char, start, key, saved_source, saved_position) {
    position = 1
    count = 0
    while (position <= length(value)) {
        while (substr(value, position, 1) ~ /[ \t]/) position++
        char = substr(value, position, 1)
        if (char == "\"" || char == "'") {
            saved_source = codec_toml_source
            saved_position = codec_toml_position
            codec_toml_source = value
            codec_toml_position = position
            key = codec_toml_string(char, 0)
            position = codec_toml_position
            codec_toml_source = saved_source
            codec_toml_position = saved_position
        } else {
            start = position
            while (substr(value, position, 1) ~ /[A-Za-z0-9_-]/) position++
            key = substr(value, start, position - start)
            if (key == "") fail("invalid TOML key")
        }
        parts[++count] = key
        while (substr(value, position, 1) ~ /[ \t]/) position++
        if (position > length(value)) break
        if (substr(value, position, 1) != ".") fail("invalid TOML dotted key")
        position++
        while (substr(value, position, 1) ~ /[ \t]/) position++
        if (position > length(value)) fail("invalid TOML dotted key")
    }
    return count
}

function codec_toml_date_valid(value,    year, month, day, days, leap) {
    if (value !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) return 0
    year = substr(value, 1, 4) + 0
    month = substr(value, 6, 2) + 0
    day = substr(value, 9, 2) + 0
    if (month < 1 || month > 12 || day < 1) return 0
    days = (month == 2 ? 28 : ((month == 4 || month == 6 || month == 9 || month == 11) ? 30 : 31))
    leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    if (month == 2 && leap) days = 29
    return day <= days
}

function codec_toml_time_valid(value,    offset, core, hour, minute, second, sign_at, offset_hour, offset_minute) {
    core = value
    offset = ""
    if (substr(core, length(core), 1) ~ /[Zz]/) {
        offset = substr(core, length(core), 1)
        core = substr(core, 1, length(core) - 1)
    } else {
        sign_at = 0
        for (offset_hour = 9; offset_hour <= length(core); offset_hour++) {
            if (substr(core, offset_hour, 1) == "+" || substr(core, offset_hour, 1) == "-") sign_at = offset_hour
        }
        if (sign_at) {
            offset = substr(core, sign_at)
            core = substr(core, 1, sign_at - 1)
            if (offset !~ /^[+-][0-9][0-9]:[0-9][0-9]$/) return 0
            offset_hour = substr(offset, 2, 2) + 0
            offset_minute = substr(offset, 5, 2) + 0
            if (offset_hour > 23 || offset_minute > 59) return 0
        }
    }
    if (core !~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?$/) return 0
    hour = substr(core, 1, 2) + 0
    minute = substr(core, 4, 2) + 0
    second = substr(core, 7, 2) + 0
    return hour <= 23 && minute <= 59 && second <= 60
}

function codec_toml_datetime(value,    date, time, node, tagged, codec_toml_datetime_tag) {
    codec_toml_datetime_tag = ""
    if (length(value) == 10 && codec_toml_date_valid(value)) codec_toml_datetime_tag = "date-local"
    else if (substr(value, 3, 1) == ":" && codec_toml_time_valid(value)) codec_toml_datetime_tag = "time-local"
    else if (length(value) > 18 && (substr(value, 11, 1) == "T" || substr(value, 11, 1) == "t" || substr(value, 11, 1) == " ")) {
        date = substr(value, 1, 10)
        time = substr(value, 12)
        if (codec_toml_date_valid(date) && codec_toml_time_valid(time)) {
            codec_toml_datetime_tag = time ~ /([Zz]|[+-][0-9][0-9]:[0-9][0-9])$/ ? "datetime" : "datetime-local"
        }
    }
    if (codec_toml_datetime_tag == "") return 0
    tagged = value
    if (substr(tagged, 11, 1) == "t" || substr(tagged, 11, 1) == " ") tagged = substr(tagged, 1, 10) "T" substr(tagged, 12)
    if (substr(tagged, length(tagged), 1) == "z") tagged = substr(tagged, 1, length(tagged) - 1) "Z"
    node = expression_scalar(tagged, "string")
    node_tag[node] = "!toml/" codec_toml_datetime_tag
    has_any_tag = 1
    return node
}

function codec_toml_assign_path(root, parts, count, value, array_table,    current, i, key, child, sequence, item) {
    if (count < 1) fail("TOML key cannot be empty")
    current = root
    for (i = 1; i < count; i++) {
        key = parts[i]
        child = mapping_lookup(current, key)
        if (!child) {
            child = new_node("mapping", 0, "", "", "")
            add_mapping(current, key, child, 0, 0)
            if (value) toml_dotted_table[child] = 1
        } else {
            child = resolve_alias(child)
            if (toml_inline_table[child]) fail("TOML inline tables cannot be extended")
            if (node_kind[child] == "sequence" && toml_array_table[child] && !value && sequence_count[child]) child = resolve_alias(sequence_child[child, sequence_count[child]])
            if (node_kind[child] != "mapping") fail("TOML dotted key traverses a non-table")
            if (value && toml_explicit_table[child]) fail("TOML dotted key cannot extend an explicitly defined table")
        }
        current = child
    }
    key = parts[count]
    if (array_table) {
        sequence = mapping_lookup(current, key)
        if (!sequence) {
            sequence = new_node("sequence", 0, "", "", "")
            add_mapping(current, key, sequence, 0, 0)
            toml_array_table[sequence] = 1
        } else if (node_kind[resolve_alias(sequence)] != "sequence" || !toml_array_table[resolve_alias(sequence)]) fail("TOML array table conflicts with an existing value")
        item = new_node("mapping", 0, "", "", "")
        add_sequence(sequence, item, 0)
        return item
    }
    if (value) {
        if (mapping_lookup(current, key)) fail("duplicate TOML key: " key)
        add_mapping(current, key, value, 0, 0)
        if (node_kind[resolve_alias(value)] == "mapping") toml_inline_table[resolve_alias(value)] = 1
        return value
    }
    child = mapping_lookup(current, key)
    if (!child) {
        child = new_node("mapping", 0, "", "", "")
        add_mapping(current, key, child, 0, 0)
        toml_explicit_table[child] = 1
    } else if (node_kind[resolve_alias(child)] != "mapping") fail("TOML table conflicts with an existing value")
    else {
        child = resolve_alias(child)
        if (toml_explicit_table[child] || toml_dotted_table[child] || toml_inline_table[child]) fail("TOML table is defined more than once")
        toml_explicit_table[child] = 1
    }
    return resolve_alias(child)
}

function codec_toml_value(    char, triple, node, key_text, key_count, key_parts, child, token, start, sign, normalized, date_node) {
    codec_toml_skip_space()
    char = substr(codec_toml_source, codec_toml_position, 1)
    triple = substr(codec_toml_source, codec_toml_position, 3) == char char char
    if (char == "\"" || char == "'") return expression_scalar(codec_toml_string(char, triple), "string")
    if (char == "[") {
        codec_toml_position++
        node = new_node("sequence", 0, "", "", "")
        codec_toml_skip_space()
        if (substr(codec_toml_source, codec_toml_position, 1) == "]") {
            codec_toml_position++
            return node
        }
        while (1) {
            add_sequence(node, codec_toml_value(), 0)
            codec_toml_skip_space()
            char = substr(codec_toml_source, codec_toml_position++, 1)
            if (char == "]") return node
            if (char != ",") fail("expected comma or closing bracket in TOML array")
            codec_toml_skip_space()
            if (substr(codec_toml_source, codec_toml_position, 1) == "]") {
                codec_toml_position++
                return node
            }
        }
    }
    if (char == "{") {
        if (codec_toml_inline_has_newline(codec_toml_source, codec_toml_position)) fail("TOML 1.0 inline tables cannot contain separator newlines")
        codec_toml_position++
        node = new_node("mapping", 0, "", "", "")
        codec_toml_skip_space()
        if (substr(codec_toml_source, codec_toml_position, 1) == "}") {
            codec_toml_position++
            return node
        }
        while (1) {
            start = codec_toml_position
            codec_toml_position = codec_toml_find_equals(codec_toml_source, start)
            if (!codec_toml_position) fail("TOML inline table entry requires =")
            key_text = trim(substr(codec_toml_source, start, codec_toml_position - start))
            codec_toml_position++
            key_count = codec_toml_key_parts(key_text, key_parts)
            child = codec_toml_value()
            codec_toml_assign_path(node, key_parts, key_count, child, 0)
            codec_toml_skip_space()
            char = substr(codec_toml_source, codec_toml_position++, 1)
            if (char == "}") return node
            if (char != ",") fail("expected comma or closing brace in TOML inline table")
        }
    }
    start = codec_toml_position
    while (codec_toml_position <= length(codec_toml_source)) {
        char = substr(codec_toml_source, codec_toml_position, 1)
        if (char == "," || char == "]" || char == "}") break
        codec_toml_position++
    }
    token = trim(substr(codec_toml_source, start, codec_toml_position - start))
    if (token == "true" || token == "false") return expression_scalar(token, "bool")
    if (index(token, "_")) {
        if (token ~ /^0x/ && token !~ /^0x[0-9A-Fa-f]+(_[0-9A-Fa-f]+)*$/) fail("invalid underscore in TOML hexadecimal integer")
        if (token ~ /^0o/ && token !~ /^0o[0-7]+(_[0-7]+)*$/) fail("invalid underscore in TOML octal integer")
        if (token ~ /^0b/ && token !~ /^0b[01]+(_[01]+)*$/) fail("invalid underscore in TOML binary integer")
        if (token !~ /^0[xob]/ && token !~ /^[+-]?(0|[1-9][0-9]*(_[0-9]+)*)(\.[0-9]+(_[0-9]+)*)?([eE][+-]?[0-9]+(_[0-9]+)*)?$/) fail("invalid underscore in TOML number")
    }
    normalized = token
    gsub(/_/, "", normalized)
    sign = 1
    if (substr(normalized, 1, 1) == "-") {
        sign = -1
        normalized = substr(normalized, 2)
    } else if (substr(normalized, 1, 1) == "+") normalized = substr(normalized, 2)
    if (sign != 1 || substr(token, 1, 1) == "+") {
        if (normalized ~ /^0[xob]/) fail("TOML base-prefixed integers cannot have a sign")
    }
    if (normalized ~ /^0x[0-9A-Fa-f]+$/) return expression_scalar(base_integer(substr(normalized, 3), 16), "int")
    if (normalized ~ /^0o[0-7]+$/) return expression_scalar(base_integer(substr(normalized, 3), 8), "int")
    if (normalized ~ /^0b[01]+$/) return expression_scalar(base_integer(substr(normalized, 3), 2), "int")
    normalized = (sign < 0 ? "-" : "") normalized
    if (normalized ~ /^-?(0|[1-9][0-9]*)$/) return expression_scalar((normalized + 0 == 0 ? "0" : normalized), "int")
    if (normalized ~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) return expression_scalar(normalized, normalized ~ /[.eE]/ ? "float" : "int")
    if (normalized == "inf" || normalized == "-inf" || normalized == "nan" || normalized == "-nan") {
        node = expression_scalar(normalized ~ /nan$/ ? "nan" : normalized, "string")
        node_tag[node] = "!toml/float"
        has_any_tag = 1
        return node
    }
    date_node = codec_toml_datetime(token)
    if (date_node) return date_node
    fail("invalid TOML value: " token)
}

function codec_toml_decode(value,    root, current, statement, body, count, parts, equals, key_text, child, cr_check) {
    if (max_input_bytes > 0 && length(value) > max_input_bytes) fail("embedded TOML size limit exceeded (max " max_input_bytes " bytes)")
    if (value ~ TOML_CTRL_RE || (has_nul_char && index(value, CHR_NUL))) {
        fail("TOML contains a forbidden control character")
    }
    if (index(value, "\r")) {
        cr_check = value
        gsub(/\r\n/, "", cr_check)
        if (index(cr_check, "\r")) fail("TOML contains a forbidden control character")
    }
    root = new_node("mapping", 0, "", "", "")
    current = root
    codec_toml_line_count = split(value, codec_toml_lines, "\n")
    codec_toml_line_index = 1
    while ((statement = codec_toml_next_statement()) != "") {
        if (substr(statement, 1, 2) == "[[" && substr(statement, length(statement) - 1) == "]]" ) {
            if (index(statement, "\n")) fail("TOML table headers must stay on one line")
            body = trim(substr(statement, 3, length(statement) - 4))
            count = codec_toml_key_parts(body, parts)
            current = codec_toml_assign_path(root, parts, count, 0, 1)
        } else if (substr(statement, 1, 1) == "[" && substr(statement, length(statement), 1) == "]") {
            if (index(statement, "\n")) fail("TOML table headers must stay on one line")
            body = trim(substr(statement, 2, length(statement) - 2))
            count = codec_toml_key_parts(body, parts)
            current = codec_toml_assign_path(root, parts, count, 0, 0)
        } else {
            codec_toml_source = statement
            codec_toml_position = 1
            equals = codec_toml_find_equals(codec_toml_source, codec_toml_position)
            if (!equals) fail("TOML assignment requires =")
            key_text = trim(substr(codec_toml_source, 1, equals - 1))
            count = codec_toml_key_parts(key_text, parts)
            codec_toml_position = equals + 1
            child = codec_toml_value()
            codec_toml_skip_space()
            if (codec_toml_position <= length(codec_toml_source)) fail("trailing content after TOML value")
            codec_toml_assign_path(current, parts, count, child, 0)
        }
    }
    return root
}

function codec_toml_key(value) {
    return value ~ /^[A-Za-z0-9_-]+$/ ? value : json_quote(value)
}

function codec_toml_scalar(resolved,    lowered, value) {
    if (substr(node_tag_of(resolved), 1, 6) == "!toml/") return node_value[resolved]
    if (node_type[resolved] == "string") return "\"" json_escape(node_value[resolved]) "\""
    if (node_type[resolved] == "null") fail("TOML has no null value")
    if (node_type[resolved] == "bool") {
        lowered = tolower(node_value[resolved])
        if (lowered == "true" || lowered == "false") return lowered
        return "\"" json_escape(node_value[resolved]) "\""
    }
    if (node_type[resolved] == "int" && node_value[resolved] ~ /^[-+]?(0|[1-9][0-9_]*|0b[01_]+|0o[0-7_]+|0x[0-9a-fA-F_]+)$/) {
        return json_integer(node_value[resolved])
    }
    if (node_type[resolved] == "float") {
        value = node_value[resolved]
        gsub(/_/, "", value)
        lowered = tolower(value)
        if (lowered == ".inf" || lowered == "+.inf") return "inf"
        if (lowered == "-.inf") return "-inf"
        if (lowered == ".nan" || lowered == "+.nan" || lowered == "-.nan") return "nan"
        if (substr(value, 1, 1) == "+") value = substr(value, 2)
        if (substr(value, 1, 1) == ".") value = "0" value
        else if (substr(value, 1, 2) == "-.") value = "-0" substr(value, 2)
        if (value ~ /\.$/) value = value "0"
        return value
    }
    if (node_type[resolved] == "timestamp") return node_value[resolved]
    return "\"" json_escape(node_value[resolved]) "\""
}

function codec_toml_inline(node,    resolved, result, i, key, collection) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        return codec_toml_scalar(resolved)
    }
    if (node_kind[resolved] == "sequence") {
        result = "["
        for (i = 1; i <= sequence_count[resolved]; i++) result = result (i > 1 ? ", " : "") codec_toml_inline(sequence_child[resolved, i])
        return result "]"
    }
    result = "{"
    if (!(resolved in mapping_has_merge)) {
        for (i = 1; i <= mapping_count[resolved]; i++) {
            result = result (i > 1 ? ", " : "") codec_toml_key(mapping_key[resolved, i]) " = " codec_toml_inline(mapping_child[resolved, i])
        }
        return result "}"
    }
    collection = mapping_key_set(resolved)
    for (i = 1; i <= collection_count[collection]; i++) {
        key = collection_key[collection, i]
        result = result (i > 1 ? ", " : "") codec_toml_key(key) " = " codec_toml_inline(mapping_lookup(resolved, key))
    }
    return result "}"
}

function codec_toml_array_tables(node,    resolved, i) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence" || !sequence_count[resolved]) return 0
    for (i = 1; i <= sequence_count[resolved]; i++) if (node_kind[resolve_alias(sequence_child[resolved, i])] != "mapping") return 0
    return 1
}

function codec_toml_emit_table(node, path, header,    resolved, result, i, key, child, child_path, j, collection, merge_free, count) {
    resolved = resolve_alias(node)
    merge_free = !(resolved in mapping_has_merge)
    if (merge_free) {
        count = mapping_count[resolved]
    } else {
        collection = mapping_key_set(resolved)
        count = collection_count[collection]
    }
    result = header == "" ? "" : header "\n"
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[resolved, i] : collection_key[collection, i]
        child = resolve_alias(merge_free ? mapping_child[resolved, i] : mapping_lookup(resolved, key))
        if (node_kind[child] != "mapping" && !codec_toml_array_tables(child)) result = result codec_toml_key(key) " = " codec_toml_inline(child) "\n"
    }
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[resolved, i] : collection_key[collection, i]
        child = resolve_alias(merge_free ? mapping_child[resolved, i] : mapping_lookup(resolved, key))
        child_path = path == "" ? codec_toml_key(key) : path "." codec_toml_key(key)
        if (node_kind[child] == "mapping") {
            if (result != "" && substr(result, length(result), 1) != "\n") result = result "\n"
            result = result "\n" codec_toml_emit_table(child, child_path, "[" child_path "]")
        } else if (codec_toml_array_tables(child)) {
            for (j = 1; j <= sequence_count[child]; j++) result = result "\n" codec_toml_emit_table(sequence_child[child, j], child_path, "[[" child_path "]]" )
        }
    }
    return result
}

function codec_toml_encode(node,    resolved, result) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "mapping") fail("TOML encoding requires a mapping root")
    result = codec_toml_emit_table(resolved, "", "")
    sub(/^\n+/, "", result)
    return result
}

function codec_toml_test_json(node,    resolved, result, type, i) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        if (substr(node_tag_of(resolved), 1, 6) == "!toml/") type = substr(node_tag_of(resolved), 7)
        else if (node_type[resolved] == "int") type = "integer"
        else if (node_type[resolved] == "bool") type = "bool"
        else type = node_type[resolved] == "float" ? "float" : "string"
        return "{\"type\":" json_quote(type) ",\"value\":" json_quote(node_value[resolved]) "}"
    }
    if (node_kind[resolved] == "sequence") {
        result = "["
        for (i = 1; i <= sequence_count[resolved]; i++) result = result (i > 1 ? "," : "") codec_toml_test_json(sequence_child[resolved, i])
        return result "]"
    }
    result = "{"
    for (i = 1; i <= mapping_count[resolved]; i++) {
        result = result (i > 1 ? "," : "") json_quote(mapping_key[resolved, i]) ":" codec_toml_test_json(mapping_child[resolved, i])
    }
    return result "}"
}

function codec_toml_test_decode(node,    resolved, result, type_node, value_node, type, value, i, child) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "sequence") {
        result = new_node("sequence", 0, "", "", "")
        for (i = 1; i <= sequence_count[resolved]; i++) add_sequence(result, codec_toml_test_decode(sequence_child[resolved, i]), 0)
        return result
    }
    if (node_kind[resolved] != "mapping") fail("toml-test tagged JSON must contain objects and arrays")
    type_node = mapping_lookup(resolved, "type")
    value_node = mapping_lookup(resolved, "value")
    if (mapping_count[resolved] == 2 && type_node && value_node &&
        node_kind[resolve_alias(type_node)] == "scalar" && node_type[resolve_alias(type_node)] == "string" &&
        node_kind[resolve_alias(value_node)] == "scalar" && node_type[resolve_alias(value_node)] == "string") {
        type = node_value[resolve_alias(type_node)]
        value = node_value[resolve_alias(value_node)]
        if (type == "string") return expression_scalar(value, "string")
        if (type != "integer" && type != "float" && type != "bool" && type != "datetime" &&
            type != "datetime-local" && type != "date-local" && type != "time-local") fail("unknown toml-test scalar type: " type)
        if (type == "float" && value ~ /^[+-]?[0-9]+$/) value = value ".0"
        child = expression_scalar(value, type == "integer" ? "int" : (type == "bool" ? "bool" : "string"))
        node_tag[child] = "!toml/" type
        has_any_tag = 1
        return child
    }
    result = new_node("mapping", 0, "", "", "")
    for (i = 1; i <= mapping_count[resolved]; i++) {
        add_mapping(result, mapping_key[resolved, i], codec_toml_test_decode(mapping_child[resolved, i]), 0, 0)
    }
    return result
}

function codec_ini_decode(value,    root, current, line_count, lines, i, line, clean, section, count, parts, separator, key, raw, child) {
    if (max_input_bytes > 0 && length(value) > max_input_bytes) fail("embedded INI size limit exceeded (max " max_input_bytes " bytes)")
    root = new_node("mapping", 0, "", "", "")
    current = root
    line_count = split(value, lines, "\n")
    for (i = 1; i <= line_count; i++) {
        line = lines[i]
        sub(/\r$/, "", line)
        clean = trim(codec_strip_comment(line, "#;"))
        if (clean == "") continue
        if (substr(clean, 1, 1) == "[" && substr(clean, length(clean), 1) == "]") {
            section = trim(substr(clean, 2, length(clean) - 2))
            if (section == "") fail("INI section name cannot be empty")
            count = split(section, parts, /\./)
            current = codec_toml_assign_path(root, parts, count, 0, 0)
            continue
        }
        separator = index(clean, "=")
        if (!separator) separator = index(clean, ":")
        if (!separator) fail("INI assignment requires = or :")
        key = trim(substr(clean, 1, separator - 1))
        raw = trim(substr(clean, separator + 1))
        if (key == "") fail("INI key cannot be empty")
        if ((substr(raw, 1, 1) == "\"" && substr(raw, length(raw), 1) == "\"") ||
            (substr(raw, 1, 1) == "'" && substr(raw, length(raw), 1) == "'")) {
            codec_toml_source = raw
            codec_toml_position = 1
            raw = codec_toml_string(substr(raw, 1, 1), 0)
        }
        child = expression_scalar(raw, "string")
        if (mapping_lookup(current, key)) fail("duplicate INI key: " key)
        add_mapping(current, key, child, 0, 0)
    }
    return root
}

function codec_ini_emit(node, path,    resolved, result, i, key, child, child_path, nested, collection, merge_free, count) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "mapping") fail("INI encoding requires mappings")
    merge_free = !(resolved in mapping_has_merge)
    if (merge_free) {
        count = mapping_count[resolved]
    } else {
        collection = mapping_key_set(resolved)
        count = collection_count[collection]
    }
    result = path == "" ? "" : "[" path "]\n"
    nested = ""
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[resolved, i] : collection_key[collection, i]
        child = resolve_alias(merge_free ? mapping_child[resolved, i] : mapping_lookup(resolved, key))
        if (node_kind[child] == "mapping") {
            child_path = path == "" ? key : path "." key
            nested = nested (nested == "" ? "" : "\n") codec_ini_emit(child, child_path)
        } else {
            if (node_kind[child] != "scalar") fail("INI encoding supports scalar values and nested sections")
            result = result key " = \"" json_escape(expression_to_string(child)) "\"\n"
        }
    }
    if (nested != "") result = result (result == "" ? "" : "\n") nested
    return result
}

function codec_ini_encode(node) {
    return codec_ini_emit(resolve_alias(node), "")
}

function codec_xml_ensure(need) {
    if (codec_xml_wlen - codec_xml_pos + 1 >= need) return
    if (codec_xml_pos > 1) {
        codec_xml_win = substr(codec_xml_win, codec_xml_pos)
        codec_xml_pos = 1
        codec_xml_wlen = length(codec_xml_win)
    }
    while (codec_xml_wlen < need && codec_xml_ci < codec_xml_cn) {
        codec_xml_win = codec_xml_win codec_xml_chunks[++codec_xml_ci]
        delete codec_xml_chunks[codec_xml_ci]
        codec_xml_wlen = length(codec_xml_win)
    }
}

function codec_xml_name(    name, rem) {
    name = ""
    while (1) {
        codec_xml_ensure(1)
        if (codec_xml_pos > codec_xml_wlen) break
        rem = substr(codec_xml_win, codec_xml_pos)
        if (!match(rem, /^[A-Za-z0-9_.:-]+/)) break
        name = name substr(rem, 1, RLENGTH)
        codec_xml_pos += RLENGTH
        if (codec_xml_pos <= codec_xml_wlen) break
    }
    if (name == "" || substr(name, 1, 1) !~ /[A-Za-z_:]/) fail("invalid XML name")
    return name
}

function codec_xml_skip_space(    char, rem) {
    while (1) {
        if (codec_xml_pos > codec_xml_wlen) {
            if (codec_xml_ci >= codec_xml_cn) return
            codec_xml_win = codec_xml_chunks[++codec_xml_ci]
            delete codec_xml_chunks[codec_xml_ci]
            codec_xml_pos = 1
            codec_xml_wlen = length(codec_xml_win)
        }
        char = substr(codec_xml_win, codec_xml_pos, 1)
        if (char != " " && char != "\t" && char != "\r" && char != "\n") return
        rem = substr(codec_xml_win, codec_xml_pos)
        if (match(rem, /[^ \t\r\n]/)) {
            codec_xml_pos += RSTART - 1
            return
        }
        codec_xml_pos = codec_xml_wlen + 1
    }
}

function codec_xml_codepoint_valid(codepoint) {
    return codepoint == 9 || codepoint == 10 || codepoint == 13 ||
        (codepoint >= 32 && codepoint <= 55295) ||
        (codepoint >= 57344 && codepoint <= 65533) ||
        (codepoint >= 65536 && codepoint <= 1114111)
}

function codec_xml_name_valid(name) {
    return name ~ /^[A-Za-z_:][A-Za-z0-9_.:-]*$/
}

function codec_xml_entity(value,    in_chunks, cn, ci, win, out_chunks, oc, buf, amp, semi, entity, codepoint, base) {
    if (!index(value, "&")) return value
    cn = codec_slice_chunks_into(value, in_chunks, 0)
    ci = 1
    win = in_chunks[1]
    oc = 0
    buf = ""
    while (1) {
        amp = index(win, "&")
        if (!amp) {
            buf = buf win
            if (ci >= cn) break
            if (length(buf) >= 512) {
                out_chunks[++oc] = buf
                buf = ""
            }
            win = in_chunks[++ci]
            continue
        }
        if (amp > 1) {
            buf = buf substr(win, 1, amp - 1)
            win = substr(win, amp)
        }
        semi = index(win, ";")
        while (!semi && ci < cn) {
            win = win in_chunks[++ci]
            semi = index(win, ";")
        }
        if (!semi) fail("unterminated XML entity reference")
        entity = substr(win, 2, semi - 2)
        if (entity == "amp") buf = buf "&"
        else if (entity == "lt") buf = buf "<"
        else if (entity == "gt") buf = buf ">"
        else if (entity == "quot") buf = buf "\""
        else if (entity == "apos") buf = buf "'"
        else if (substr(entity, 1, 1) == "#") {
            base = substr(entity, 2, 1) ~ /[xX]/ ? 16 : 10
            entity = substr(entity, base == 16 ? 3 : 2)
            if (entity == "" || (base == 16 && entity !~ /^[0-9A-Fa-f]+$/) || (base == 10 && entity !~ /^[0-9]+$/)) fail("invalid XML character reference")
            codepoint = base_integer(entity, base) + 0
            if (!codec_xml_codepoint_valid(codepoint)) fail("invalid XML character reference")
            buf = buf unicode_utf8(codepoint)
        } else fail("XML named entities are limited to the five predefined entities")
        win = substr(win, semi + 1)
        if (length(buf) >= 512) {
            out_chunks[++oc] = buf
            buf = ""
        }
    }
    if (buf != "") out_chunks[++oc] = buf
    return codec_join_chunks(out_chunks, oc)
}

function codec_xml_read_until(needle, keep_text, err_msg,    nlen, rem, found, chunks, cc, take) {
    nlen = length(needle)
    cc = 0
    while (1) {
        codec_xml_ensure(nlen)
        if (codec_xml_wlen - codec_xml_pos + 1 < nlen) fail(err_msg)
        rem = substr(codec_xml_win, codec_xml_pos)
        found = index(rem, needle)
        if (found) {
            if (keep_text && found > 1) chunks[++cc] = substr(rem, 1, found - 1)
            codec_xml_pos += found + nlen - 1
            return keep_text ? codec_join_chunks(chunks, cc) : ""
        }
        if (codec_xml_ci >= codec_xml_cn) fail(err_msg)
        take = length(rem) - nlen + 1
        if (take > 0) {
            if (keep_text) chunks[++cc] = substr(rem, 1, take)
            codec_xml_pos += take
        } else {
            codec_xml_ensure(length(rem) + 1)
        }
    }
}

function codec_xml_skip_misc() {
    while (1) {
        codec_xml_skip_space()
        codec_xml_ensure(4)
        if (substr(codec_xml_win, codec_xml_pos, 4) == "<!--") {
            codec_xml_pos += 4
            codec_xml_read_until("-->", 0, "unterminated XML comment")
        } else if (substr(codec_xml_win, codec_xml_pos, 2) == "<?") {
            codec_xml_pos += 2
            codec_xml_read_until("?>", 0, "unterminated XML processing instruction")
        } else break
    }
}

function codec_xml_add_child(node, key, child,    existing, sequence) {
    existing = mapping_lookup(node, key)
    if (!existing) {
        add_mapping(node, key, child, 0, 0)
        return
    }
    existing = resolve_alias(existing)
    if (node_kind[existing] == "sequence") {
        add_sequence(existing, child, 0)
        return
    }
    sequence = new_node("sequence", 0, "", "", "")
    add_sequence(sequence, expression_clone_node(existing), 0)
    add_sequence(sequence, child, 0)
    expression_replace_node(existing, sequence, 1)
}

function codec_xml_element(    name, attr, quote, raw, node, child, child_name, text, text_chunks, tcc, raw_chunks, rcc, closing, rem, found, has_structure, j) {
    codec_xml_ensure(1)
    if (substr(codec_xml_win, codec_xml_pos, 1) != "<") fail("expected XML element")
    codec_xml_pos++
    name = codec_xml_name()
    node = new_node("mapping", 0, "", "", "")
    codec_xml_skip_space()
    codec_xml_ensure(2)
    while (substr(codec_xml_win, codec_xml_pos, 1) != ">" && substr(codec_xml_win, codec_xml_pos, 2) != "/>") {
        attr = codec_xml_name()
        codec_xml_skip_space()
        codec_xml_ensure(1)
        if (substr(codec_xml_win, codec_xml_pos++, 1) != "=") fail("XML attribute requires =")
        codec_xml_skip_space()
        codec_xml_ensure(1)
        quote = substr(codec_xml_win, codec_xml_pos++, 1)
        if (quote != "\"" && quote != "'") fail("XML attribute value must be quoted")
        raw = codec_xml_read_until(quote, 1, "unterminated XML attribute")
        if (mapping_lookup(node, "+@" attr)) fail("duplicate XML attribute: " attr)
        add_mapping(node, "+@" attr, expression_scalar(codec_xml_entity(raw), "string"), 0, 0)
        has_structure = 1
        codec_xml_skip_space()
        codec_xml_ensure(2)
    }
    if (substr(codec_xml_win, codec_xml_pos, 2) == "/>") {
        codec_xml_pos += 2
        codec_xml_last_name = name
        return has_structure ? node : expression_null()
    }
    codec_xml_pos++
    tcc = 0
    while (1) {
        codec_xml_ensure(9)
        if (codec_xml_pos > codec_xml_wlen) fail("unterminated XML element: " name)
        if (substr(codec_xml_win, codec_xml_pos, 2) == "</") {
            codec_xml_pos += 2
            closing = codec_xml_name()
            codec_xml_skip_space()
            codec_xml_ensure(1)
            if (substr(codec_xml_win, codec_xml_pos++, 1) != ">") fail("invalid XML closing tag")
            if (closing != name) fail("XML closing tag " closing " does not match " name)
            break
        }
        if (substr(codec_xml_win, codec_xml_pos, 9) == "<![CDATA[") {
            codec_xml_pos += 9
            text_chunks[++tcc] = codec_xml_read_until("]]>", 1, "unterminated XML CDATA section")
            continue
        }
        if (substr(codec_xml_win, codec_xml_pos, 4) == "<!--") {
            codec_xml_pos += 4
            codec_xml_read_until("-->", 0, "unterminated XML comment")
            continue
        }
        if (substr(codec_xml_win, codec_xml_pos, 2) == "<?") {
            codec_xml_pos += 2
            codec_xml_read_until("?>", 0, "unterminated XML processing instruction")
            continue
        }
        if (substr(codec_xml_win, codec_xml_pos, 1) == "<") {
            child = codec_xml_element()
            child_name = codec_xml_last_name
            codec_xml_add_child(node, child_name, child)
            has_structure = 1
            continue
        }
        rcc = 0
        while (1) {
            codec_xml_ensure(1)
            if (codec_xml_pos > codec_xml_wlen) break
            rem = substr(codec_xml_win, codec_xml_pos)
            found = index(rem, "<")
            if (found) {
                if (found > 1) {
                    raw_chunks[++rcc] = substr(rem, 1, found - 1)
                    codec_xml_pos += found - 1
                }
                break
            }
            raw_chunks[++rcc] = rem
            codec_xml_pos = codec_xml_wlen + 1
        }
        if (rcc) {
            raw = codec_join_chunks(raw_chunks, rcc)
            for (j = 1; j <= rcc; j++) delete raw_chunks[j]
            text_chunks[++tcc] = codec_xml_entity(raw)
        }
    }
    text = tcc ? codec_join_chunks(text_chunks, tcc) : ""
    codec_xml_last_name = name
    if (!has_structure) return expression_scalar(text, "string")
    if (trim(text) != "") add_mapping(node, "+content", expression_scalar(text, "string"), 0, 0)
    return node
}

function codec_xml_decode(value,    root, child, name) {
    if (max_input_bytes > 0 && length(value) > max_input_bytes) fail("embedded XML size limit exceeded (max " max_input_bytes " bytes)")
    if (toupper(value) ~ /<!DOCTYPE/ || toupper(value) ~ /<!ENTITY/) fail("XML DTDs and entity declarations are disabled")
    if (value ~ XML_CTRL_RE || (has_nul_char && index(value, CHR_NUL))) fail("XML contains a forbidden control character")
    codec_xml_cn = codec_slice_chunks_into(value, codec_xml_chunks, 0)
    codec_xml_ci = 0
    codec_xml_win = ""
    codec_xml_pos = 1
    codec_xml_wlen = 0
    codec_xml_ensure(3)
    if (substr(codec_xml_win, 1, 3) == sprintf("%c%c%c", 239, 187, 191)) codec_xml_pos = 4
    codec_xml_skip_misc()
    child = codec_xml_element()
    name = codec_xml_last_name
    codec_xml_skip_misc()
    if (codec_xml_pos <= codec_xml_wlen || codec_xml_ci < codec_xml_cn) fail("XML input must contain exactly one root element")
    codec_xml_win = ""
    codec_xml_wlen = 0
    root = new_node("mapping", 0, "", "", "")
    add_mapping(root, name, child, 0, 0)
    return root
}

function codec_xml_escape(value, attribute,    result) {
    result = value
    gsub(/&/, "\\&amp;", result)
    gsub(/</, "\\&lt;", result)
    gsub(/>/, "\\&gt;", result)
    if (attribute) gsub(/"/, "\\&quot;", result)
    return result
}

function codec_xml_emit_element(name, node,    resolved, result, i, key, child, content, has_children, j, collection, merge_free, count) {
    if (!codec_xml_name_valid(name)) fail("invalid XML element name: " name)
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        if (node_type[resolved] == "null") return "<" name "/>"
        return "<" name ">" codec_xml_escape(expression_to_string(resolved), 0) "</" name ">"
    }
    if (node_kind[resolved] != "mapping") fail("XML elements must be scalar or mapping values")
    merge_free = !(resolved in mapping_has_merge)
    if (merge_free) {
        count = mapping_count[resolved]
    } else {
        collection = mapping_key_set(resolved)
        count = collection_count[collection]
    }
    result = "<" name
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[resolved, i] : collection_key[collection, i]
        child = resolve_alias(merge_free ? mapping_child[resolved, i] : mapping_lookup(resolved, key))
        if (substr(key, 1, 2) == "+@") {
            if (node_kind[child] != "scalar") fail("XML attributes must be scalar")
            if (!codec_xml_name_valid(substr(key, 3))) fail("invalid XML attribute name: " substr(key, 3))
            result = result " " substr(key, 3) "=\"" codec_xml_escape(expression_to_string(child), 1) "\""
        } else if (key == "+content") content = expression_to_string(child)
        else has_children = 1
    }
    if (!has_children && content == "") return result "/>"
    result = result ">" codec_xml_escape(content, 0)
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[resolved, i] : collection_key[collection, i]
        if (substr(key, 1, 1) == "+") continue
        child = resolve_alias(merge_free ? mapping_child[resolved, i] : mapping_lookup(resolved, key))
        if (node_kind[child] == "sequence") {
            for (j = 1; j <= sequence_count[child]; j++) result = result codec_xml_emit_element(key, sequence_child[child, j])
        } else result = result codec_xml_emit_element(key, child)
    }
    return result "</" name ">"
}

function codec_xml_encode(node,    resolved, collection, key) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "mapping") fail("XML encoding requires a mapping with exactly one root element")
    if (!(resolved in mapping_has_merge)) {
        if (mapping_count[resolved] != 1) fail("XML encoding requires a mapping with exactly one root element")
        return codec_xml_emit_element(mapping_key[resolved, 1], mapping_child[resolved, 1]) "\n"
    }
    collection = mapping_key_set(resolved)
    if (collection_count[collection] != 1) fail("XML encoding requires a mapping with exactly one root element")
    key = collection_key[collection, 1]
    return codec_xml_emit_element(key, mapping_lookup(resolved, key)) "\n"
}

function codec_random_next(    high, low, test) {
    high = int(codec_random_state / 127773)
    low = codec_random_state % 127773
    test = 16807 * low - 2836 * high
    codec_random_state = test > 0 ? test : test + 2147483647
    return codec_random_state
}

function codec_json_ensure(need) {
    if (codec_json_wlen - codec_json_pos + 1 >= need) return
    if (codec_json_pos > 1) {
        codec_json_win = substr(codec_json_win, codec_json_pos)
        codec_json_pos = 1
        codec_json_wlen = length(codec_json_win)
    }
    while (codec_json_wlen < need && codec_json_ci < codec_json_cn) {
        codec_json_win = codec_json_win codec_json_chunks[++codec_json_ci]
        delete codec_json_chunks[codec_json_ci]
        codec_json_wlen = length(codec_json_win)
    }
}

function codec_json_skip_space(    char, rem) {
    while (1) {
        if (codec_json_pos > codec_json_wlen) {
            if (codec_json_ci >= codec_json_cn) return
            codec_json_win = codec_json_chunks[++codec_json_ci]
            delete codec_json_chunks[codec_json_ci]
            codec_json_pos = 1
            codec_json_wlen = length(codec_json_win)
        }
        char = substr(codec_json_win, codec_json_pos, 1)
        if (char != " " && char != "\t" && char != "\r" && char != "\n") return
        rem = substr(codec_json_win, codec_json_pos)
        if (match(rem, /[^ \t\r\n]/)) {
            codec_json_pos += RSTART - 1
            return
        }
        codec_json_pos = codec_json_wlen + 1
    }
}

function codec_json_string(    chunks, cc, buf, rem, qpos, bpos, piece, escaped, digits, codepoint, high, low) {
    codec_json_ensure(1)
    if (substr(codec_json_win, codec_json_pos, 1) != "\"") fail("JSON string must begin with a quote")
    codec_json_pos++
    cc = 0
    buf = ""
    while (1) {
        codec_json_ensure(1)
        if (codec_json_pos > codec_json_wlen) fail("unterminated JSON string")
        rem = substr(codec_json_win, codec_json_pos)
        qpos = index(rem, "\"")
        bpos = index(rem, "\\")
        if (qpos && (!bpos || qpos < bpos)) {
            piece = substr(rem, 1, qpos - 1)
            if (piece ~ JSON_STR_CTRL_RE || (has_nul_char && index(piece, CHR_NUL))) fail("unescaped control character in JSON string")
            codec_json_pos += qpos
            if (!cc) return buf piece
            chunks[++cc] = buf piece
            return codec_join_chunks(chunks, cc)
        }
        if (bpos) {
            if (bpos > 1) {
                piece = substr(rem, 1, bpos - 1)
                if (piece ~ JSON_STR_CTRL_RE || (has_nul_char && index(piece, CHR_NUL))) fail("unescaped control character in JSON string")
                buf = buf piece
            }
            codec_json_pos += bpos
            codec_json_ensure(12)
            if (codec_json_pos > codec_json_wlen) fail("unterminated JSON escape")
            escaped = substr(codec_json_win, codec_json_pos++, 1)
            if (escaped == "\"" || escaped == "\\" || escaped == "/") buf = buf escaped
            else if (escaped == "b") buf = buf CHR_BS
            else if (escaped == "f") buf = buf CHR_FF
            else if (escaped == "n") buf = buf "\n"
            else if (escaped == "r") buf = buf "\r"
            else if (escaped == "t") buf = buf "\t"
            else if (escaped == "u") {
                digits = substr(codec_json_win, codec_json_pos, 4)
                if (length(digits) != 4 || digits !~ /^[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/) fail("invalid Unicode escape in JSON string")
                codec_json_pos += 4
                codepoint = base_integer(digits, 16) + 0
                if (codepoint >= 55296 && codepoint <= 56319) {
                    if (substr(codec_json_win, codec_json_pos, 2) != "\\u") fail("unpaired high surrogate in JSON string")
                    codec_json_pos += 2
                    digits = substr(codec_json_win, codec_json_pos, 4)
                    if (length(digits) != 4 || digits !~ /^[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/) fail("invalid low surrogate in JSON string")
                    codec_json_pos += 4
                    low = base_integer(digits, 16) + 0
                    if (low < 56320 || low > 57343) fail("invalid low surrogate in JSON string")
                    high = codepoint
                    codepoint = 65536 + (high - 55296) * 1024 + (low - 56320)
                } else if (codepoint >= 56320 && codepoint <= 57343) {
                    fail("unpaired low surrogate in JSON string")
                }
                if (!codepoint) {
                    if (output_mode != "toml-test-encode") fail("JSON strings cannot contain NUL")
                    buf = buf codec_toml_nul_marker
                } else buf = buf unicode_utf8(codepoint)
            } else fail("invalid JSON escape")
            if (length(buf) >= 512) {
                chunks[++cc] = buf
                buf = ""
            }
            continue
        }
        if (rem ~ JSON_STR_CTRL_RE || (has_nul_char && index(rem, CHR_NUL))) fail("unescaped control character in JSON string")
        buf = buf rem
        if (length(buf) >= 512) {
            chunks[++cc] = buf
            buf = ""
        }
        codec_json_pos = codec_json_wlen + 1
    }
}

function codec_json_value(    char, node, key, value, number, rem) {
    codec_json_skip_space()
    codec_json_ensure(6)
    char = substr(codec_json_win, codec_json_pos, 1)
    if (char == "\"") return expression_scalar(codec_json_string(), "string")
    if (char == "{") {
        codec_json_pos++
        node = new_node("mapping", 0, "", "", "")
        codec_json_skip_space()
        codec_json_ensure(1)
        if (substr(codec_json_win, codec_json_pos, 1) == "}") {
            codec_json_pos++
            return node
        }
        while (1) {
            codec_json_skip_space()
            codec_json_ensure(1)
            if (substr(codec_json_win, codec_json_pos, 1) != "\"") fail("JSON object keys must be strings")
            key = codec_json_string()
            codec_json_skip_space()
            codec_json_ensure(1)
            if (substr(codec_json_win, codec_json_pos, 1) != ":") fail("expected colon after JSON object key")
            codec_json_pos++
            value = codec_json_value()
            add_mapping(node, key, value, 0, 0)
            codec_json_skip_space()
            codec_json_ensure(1)
            char = substr(codec_json_win, codec_json_pos++, 1)
            if (char == "}") return node
            if (char != ",") fail("expected comma or closing brace in JSON object")
        }
    }
    if (char == "[") {
        codec_json_pos++
        node = new_node("sequence", 0, "", "", "")
        codec_json_skip_space()
        codec_json_ensure(1)
        if (substr(codec_json_win, codec_json_pos, 1) == "]") {
            codec_json_pos++
            return node
        }
        while (1) {
            add_sequence(node, codec_json_value(), 0)
            codec_json_skip_space()
            codec_json_ensure(1)
            char = substr(codec_json_win, codec_json_pos++, 1)
            if (char == "]") return node
            if (char != ",") fail("expected comma or closing bracket in JSON array")
        }
    }
    if (char == "t" && substr(codec_json_win, codec_json_pos, 4) == "true") {
        codec_json_pos += 4
        return expression_scalar("true", "bool")
    }
    if (char == "f" && substr(codec_json_win, codec_json_pos, 5) == "false") {
        codec_json_pos += 5
        return expression_scalar("false", "bool")
    }
    if (char == "n" && substr(codec_json_win, codec_json_pos, 4) == "null") {
        codec_json_pos += 4
        return expression_null()
    }
    number = ""
    while (1) {
        codec_json_ensure(1)
        if (codec_json_pos > codec_json_wlen) break
        rem = substr(codec_json_win, codec_json_pos)
        if (!match(rem, /^[0-9eE+.-]+/)) break
        number = number substr(rem, 1, RLENGTH)
        codec_json_pos += RLENGTH
        if (codec_json_pos <= codec_json_wlen) break
    }
    if (number == "" || number !~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) fail("invalid JSON value")
    return expression_scalar(number, (number ~ /[.eE]/ ? "float" : "int"))
}

function codec_json_decode(value,    node) {
    if (max_input_bytes > 0 && length(value) > max_input_bytes) fail("embedded JSON size limit exceeded (max " max_input_bytes " bytes)")
    codec_json_cn = codec_slice_chunks_into(value, codec_json_chunks, 0)
    codec_json_ci = 0
    codec_json_win = ""
    codec_json_pos = 1
    codec_json_wlen = 0
    node = codec_json_value()
    codec_json_skip_space()
    if (codec_json_pos <= codec_json_wlen || codec_json_ci < codec_json_cn) fail("trailing content after JSON value")
    codec_json_win = ""
    codec_json_wlen = 0
    return node
}

function codec_yaml_decode(value,    saved_document_index, saved_file_offset, saved_file_index, saved_filename, saved_combined, saved_inplace, saved_embedded, saved_pending_comment, saved_pending_comment_start, saved_pending_comment_end, saved_last_content_node, saved_last_content_is_key, saved_explicit_block_node, embedded_document, source_base, line_count, yaml_lines, i, source_line, root, node, start_node, start_pending, start_alias, start_merge, last_document, anchor_index, key) {
    if (max_input_bytes > 0 && length(value) > max_input_bytes) fail("embedded YAML size limit exceeded (max " max_input_bytes " bytes)")
    saved_document_index = document_index
    saved_file_offset = file_document_offset
    saved_file_index = current_input_file_index
    saved_filename = current_input_filename
    saved_combined = combined_files_mode
    saved_inplace = inplace_mode
    saved_embedded = codec_yaml_embedded
    saved_pending_comment = parser_pending_comment
    saved_pending_comment_start = parser_pending_comment_start
    saved_pending_comment_end = parser_pending_comment_end
    saved_last_content_node = parser_last_content_node
    saved_last_content_is_key = parser_last_content_is_key
    saved_explicit_block_node = explicit_block_node
    start_node = node_count + 1
    start_pending = pending_node_count + 1
    start_alias = alias_node_count + 1
    start_merge = merge_mapping_count + 1

    embedded_document = 1000000 + (++codec_yaml_serial * 1000)
    source_base = embedded_document
    document_index = embedded_document
    file_document_offset = embedded_document
    current_input_file_index = 0
    current_input_filename = "<embedded>"
    combined_files_mode = 0
    inplace_mode = 0
    codec_yaml_embedded = 1
    parser_pending_comment = ""
    parser_pending_comment_start = 0
    parser_pending_comment_end = 0
    parser_last_content_node = 0
    parser_last_content_is_key = 0
    explicit_block_node = 0
    clear_structure()
    block_active = 0
    multiline_scalar_active = 0
    multiline_scalar_chunk_count = 0
    multiline_flow_active = 0
    multiline_flow_chunk_count = 0
    multiline_flow_reentry = 0
    document_ended = 0

    source_line = source_base
    line_count = split(value, yaml_lines, "\n")
    for (i = 1; i <= line_count; i++) {
        yaml_feed_line(yaml_lines[i], ++source_line, 0)
    }
    if (multiline_scalar_active) fail("unclosed quoted scalar in embedded YAML")
    if (multiline_flow_active) fail("unclosed flow collection in embedded YAML")
    flush_block()
    parser_flush_pending_foot()
    fail_pending_explicit_keys(source_line + 1)
    if (!(embedded_document in document_root)) create_empty_document(source_line + 1)
    finalize_nodes(start_pending)
    validate_aliases(start_alias)
    validate_merges(start_merge)
    for (i = start_alias; i <= alias_node_count; i++) delete alias_nodes[i]
    alias_node_count = start_alias - 1
    for (i = start_merge; i <= merge_mapping_count; i++) delete merge_mappings[i]
    merge_mapping_count = start_merge - 1
    root = document_root[embedded_document]

    last_document = document_index
    for (node = start_node; node <= node_count; node++) {
        delete node_line[node]
        delete node_column[node]
        delete node_document[node]
        delete node_file_index[node]
        delete node_filename[node]
    }
    for (document_index = embedded_document; document_index <= last_document; document_index++) {
        for (anchor_index = 1; anchor_index <= document_anchor_count[document_index]; anchor_index++) {
            key = document_index SUBSEP document_anchor_name[document_index, anchor_index]
            delete anchor_target[key]
            delete document_anchor_name[document_index, anchor_index]
        }
        delete document_anchor_count[document_index]
        if (document_index in document_root) {
            delete root_document[document_root[document_index]]
            delete document_root[document_index]
        }
        delete document_file_index[document_index]
        delete document_filename[document_index]
        delete document_has_content[document_index]
        delete document_explicit[document_index]
        delete document_directive_pending[document_index]
    }
    clear_structure()
    block_active = 0
    multiline_scalar_active = 0
    multiline_scalar_chunk_count = 0
    multiline_flow_active = 0
    multiline_flow_chunk_count = 0
    multiline_flow_reentry = 0
    document_ended = 0
    document_index = saved_document_index
    file_document_offset = saved_file_offset
    current_input_file_index = saved_file_index
    current_input_filename = saved_filename
    combined_files_mode = saved_combined
    inplace_mode = saved_inplace
    codec_yaml_embedded = saved_embedded
    parser_pending_comment = saved_pending_comment
    parser_pending_comment_start = saved_pending_comment_start
    parser_pending_comment_end = saved_pending_comment_end
    parser_last_content_node = saved_last_content_node
    parser_last_content_is_key = saved_last_content_is_key
    explicit_block_node = saved_explicit_block_node
    return root
}

function local_file_read(path,    line, chunk, chunk_lines, chunk_count, chunks, status, bytes) {
    if (path == "" || index(path, "\n") || index(path, "\r")) fail("load path must be a non-empty single line")
    chunk = ""
    chunk_lines = 0
    chunk_count = 0
    while ((status = (getline line < path)) > 0) {
        bytes += length(line) + 1
        if (max_input_bytes > 0 && bytes > max_input_bytes) {
            close(path)
            fail("loaded file size limit exceeded (max " max_input_bytes " bytes)")
        }
        chunk = chunk line "\n"
        if (++chunk_lines >= 256) {
            chunks[++chunk_count] = chunk
            chunk = ""
            chunk_lines = 0
        }
    }
    close(path)
    if (status < 0) fail("could not load file: " path)
    if (chunk != "") chunks[++chunk_count] = chunk
    return codec_join_chunks(chunks, chunk_count)
}

function codec_read_file(path) {
    if (disable_file_ops) fail("file operations are disabled")
    return local_file_read(path)
}

