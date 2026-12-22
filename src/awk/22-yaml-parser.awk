function set_flow_key_position(node, column_base, piece_offset, source_line) {
    if (!need_positions) return
    node_key_column[node] = column_base ? flow_position_source_column(column_base + piece_offset, column_base + piece_offset) : 0
    node_key_line[node] = column_base ? flow_position_source_line(column_base + piece_offset, source_line) : source_line
}

function parse_core(value, source_line, tag, anchor, column_base,    node, inner, count, i, separator, raw_key, raw_value, leading, key, child, alias_name, piece, piece_offset, is_merge, pieces, offsets, decoded) {
    if (substr(value, 1, 1) == "*" && valid_anchor_name(substr(value, 2))) {
        if (tag != "" || anchor != "") {
            fail("aliases cannot carry a tag or anchor on line " source_line)
        }
        alias_name = substr(value, 2)
        return alias_node(alias_name, source_line)
    }

    if ((substr(value, 1, 1) == "[" || substr(value, 1, 1) == "{") && flow_balance(value) != 0) {
        fail("unbalanced flow collection on line " source_line)
    }

    if (substr(value, 1, 1) == "[" && substr(value, length(value), 1) == "]") {
        node = new_node("sequence", source_line, "", "", tag)
        bind_anchor(anchor, node)
        inner = substr(value, 2, length(value) - 2)
        count = split_flow(inner, pieces, offsets)
        for (i = 1; i <= count; i++) {
            piece = pieces[i]
            piece_offset = offsets[i]
            if (i == count && piece == "") {
                continue
            }
            if (piece == "") {
                fail("empty entry between flow commas on line " source_line)
            }
            separator = find_mapping_separator(piece, 1)
            if (!separator && (substr(piece, 1, 1) == "\"" || substr(piece, 1, 1) == SQ)) {
                separator = find_mapping_separator(piece, 0)
            }
            if (separator) {
                raw_key = trim(substr(piece, 1, separator - 1))
                if (raw_key ~ /^\?[[:space:]]/) {
                    raw_key = trim(substr(raw_key, 2))
                }
                child = new_node("mapping", need_positions ? flow_position_source_line(column_base + piece_offset, source_line) : source_line, "", "", "")
                if (need_positions) node_column[child] = column_base ? flow_position_source_column(column_base + piece_offset, column_base + piece_offset) : 0
                key = parse_scalar_key(raw_key, source_line)
                is_merge = parsed_key_is_merge
                raw_value = substr(piece, separator + 1)
                leading = leading_horizontal_width(raw_value)
                raw_value = trim(raw_value)
                add_mapping(child, key, parse_value(raw_value, source_line, -1, 0, column_base ? column_base + piece_offset + separator + leading : 0), source_line, is_merge)
                set_flow_key_position(mapping_child[child, 1], column_base, piece_offset, source_line)
            } else {
                child = parse_value(piece, source_line, -1, 0, column_base ? column_base + piece_offset : 0)
            }
            if (column_base) flow_position_take_comment(column_base + piece_offset, child, 0)
            add_sequence(node, child, source_line)
        }
        return node
    }

    if (substr(value, 1, 1) == "{" && substr(value, length(value), 1) == "}") {
        node = new_node("mapping", source_line, "", "", tag)
        bind_anchor(anchor, node)
        inner = substr(value, 2, length(value) - 2)
        count = split_flow(inner, pieces, offsets)
        for (i = 1; i <= count; i++) {
            piece = pieces[i]
            piece_offset = offsets[i]
            if (i == count && piece == "") {
                continue
            }
            if (piece == "") {
                fail("empty entry between flow commas on line " source_line)
            }
            separator = find_mapping_separator(piece, 0)
            if (separator) {
                raw_key = trim(substr(piece, 1, separator - 1))
                if (raw_key ~ /^\?[[:space:]]/) {
                    raw_key = trim(substr(raw_key, 2))
                }
                key = parse_scalar_key(raw_key, source_line)
                is_merge = parsed_key_is_merge
                raw_value = substr(piece, separator + 1)
                leading = leading_horizontal_width(raw_value)
                raw_value = trim(raw_value)
                child = parse_value(raw_value, source_line, -1, 0, column_base ? column_base + piece_offset + separator + leading : 0)
            } else {
                key = parse_scalar_key(piece, source_line)
                is_merge = parsed_key_is_merge
                child = new_node("scalar", need_positions ? flow_position_source_line(column_base + piece_offset, source_line) : source_line, "", "null", "")
                if (need_positions) node_column[child] = column_base ? flow_position_source_column(column_base + piece_offset + length(piece), column_base + piece_offset + length(piece)) : 0
            }
            set_flow_key_position(child, column_base, piece_offset, source_line)
            add_mapping(node, key, child, source_line, is_merge)
            if (column_base) flow_position_take_comment(column_base + piece_offset, child, 1)
        }
        return node
    }

    if (substr(value, 1, 1) == "[" || substr(value, 1, 1) == "{") {
        fail("multiline or unclosed flow collection on line " source_line)
    }

    if ((substr(value, 1, 1) == "\"" && substr(value, length(value), 1) != "\"") ||
        (substr(value, 1, 1) == SQ && substr(value, length(value), 1) != SQ)) {
        fail("trailing content after quoted scalar on line " source_line)
    }
    decoded = scalar_value(value)
    node = new_node("scalar", source_line, decoded, scalar_type(value, tag, decoded), tag)
    bind_anchor(anchor, node)
    return node
}

function record_node_presentation(node, syntax, original, comment_at,    first) {
    if (need_style || has_any_comment) {
        first = substr(syntax, 1, 1)
        if (node_kind[node] != "alias") {
            if (need_style && first == SQ) {
                node_style[node] = "single"
                has_any_style = 1
            } else if (need_style && first == "\"") {
                node_style[node] = "double"
                has_any_style = 1
            } else if (need_style && first == "|") {
                node_style[node] = "literal"
                has_any_style = 1
            } else if (need_style && first == ">") {
                node_style[node] = "folded"
                has_any_style = 1
            } else if (first == "[" || first == "{") {
                node_style[node] = "flow"
                has_any_style = 1
            }
        }
    }
    if (comment_at) {
        node_line_comment[node] = trim(substr(original, comment_at + 1))
        has_any_comment = 1
    }
    return node
}

function parse_value(value, source_line, indent, allow_block, column_base,    comment_at, cleaned, remainder, tag, anchor, node, first) {
    comment_at = presentation_comment_position(value)
    cleaned = trim(comment_at ? substr(value, 1, comment_at - 1) : value)
    first = substr(cleaned, 1, 1)
    if (first == "&" || first == "!") {
        remainder = parse_properties(cleaned, source_line)
        tag = parsed_tag
        anchor = parsed_anchor
    } else {
        remainder = cleaned
        tag = ""
        anchor = ""
    }

    if (remainder == "") {
        node = new_node("pending", source_line, "", "", tag)
        bind_anchor(anchor, node)
        return record_node_presentation(node, remainder, value, comment_at)
    }
    if (!allow_block && remainder == "-") {
        fail("plain dash is not valid in a flow collection on line " source_line)
    }
    if (allow_block && (first == "!" || first == "&") && remainder ~ /^-[[:space:]]/) {
        fail("block sequence entries must begin on their own line, on line " source_line)
    }
    if (allow_block && remainder ~ /^[|>]([-+]?[1-9]?|[1-9][-+]?)$/) {
        node = new_node("scalar", source_line, "", "string", tag)
        bind_anchor(anchor, node)
        start_block(node, remainder, indent, source_line)
        return record_node_presentation(node, remainder, value, comment_at)
    }
    if (allow_block && remainder ~ /^[|>]/) {
        fail("invalid block scalar indicator on line " source_line)
    }
    if (substr(remainder, 1, 1) == "@" || substr(remainder, 1, 1) == "`") {
        fail("reserved indicator cannot start a plain scalar on line " source_line)
    }
    if (!(substr(remainder, 1, 1) == "*" && valid_anchor_name(substr(remainder, 2))) &&
        find_top_level_colon(remainder, 1)) {
        fail("mapping indicator inside plain scalar on line " source_line)
    }
    node = parse_core(remainder, source_line, tag, anchor, column_base)
    if (need_positions && column_base) {
        node_line[node] = flow_position_source_line(column_base, source_line)
        node_column[node] = flow_position_source_column(column_base, column_base)
    }
    return record_node_presentation(node, remainder, value, comment_at)
}

# Most flow collections are one line of plain or simply quoted scalars. Build
# those directly; return 0, having created nothing, for parse_value to handle.
function parse_simple_flow(value, source_line,    is_mapping, count, i, piece, separator, first, node, child, pieces, keys, quoted) {
    is_mapping = substr(value, 1, 1) == "{"
    value = substr(value, 2, length(value) - 2)
    count = value ~ /^ *$/ ? 0 : split(value, pieces, ",")
    for (i = 1; i <= count; i++) {
        piece = pieces[i]
        sub(/^ +/, "", piece)
        sub(/ +$/, "", piece)
        if (is_mapping) {
            separator = index(piece, ": ")
            keys[i] = substr(piece, 1, separator - 1)
            if (keys[i] !~ /^[A-Za-z_][A-Za-z0-9_.\/-]*$/) return 0
            piece = substr(piece, separator + 2)
            sub(/^ +/, "", piece)
        }
        quoted[i] = piece ~ /^"[^"\\]*"$/ ? "double" : piece ~ /^'[^']*'$/ ? "single" : ""
        if (quoted[i]) piece = substr(piece, 2, length(piece) - 2)
        else if (piece !~ /^-?[A-Za-z0-9_\/.+~]([A-Za-z0-9_\/.+~=()@ -]*[A-Za-z0-9_\/.+~=()@-])?$/) return 0
        pieces[i] = piece
    }
    node = new_node(is_mapping ? "mapping" : "sequence", 0, "", "", "")
    if (need_style || has_any_comment) {
        node_style[node] = "flow"
        has_any_style = 1
    }
    for (i = 1; i <= count; i++) {
        piece = pieces[i]
        child = new_node("scalar", 0, piece, quoted[i] ? "string" : scalar_type(piece, "", piece), "")
        if (need_style && quoted[i]) node_style[child] = quoted[i]
        if (is_mapping) add_mapping(node, keys[i], child, source_line, 0)
        else add_sequence(node, child, source_line)
    }
    return node
}

function is_plain_scalar_source(value, source_line,    remainder, first) {
    remainder = parse_properties(strip_inline_comment(trim(value)), source_line)
    first = substr(remainder, 1, 1)
    return remainder != "" && first != "\"" && first != SQ &&
        first != "[" && first != "{" && first != "|" && first != ">"
}

function clear_plain_context(node) {
    if (plain_node == node) {
        plain_node = 0
        plain_is_root = 0
    }
}

function set_context(indent, node) {
    if (ctx_sp > 0 && ctx_indent[ctx_sp] == indent) {
        if (ctx_node[ctx_sp] != node && ctx_node[ctx_sp] == plain_node) {
            plain_node = 0
            plain_is_root = 0
        }
        ctx_node[ctx_sp] = node
        return
    }
    while (ctx_sp > 0 && ctx_indent[ctx_sp] > indent) {
        if (ctx_node[ctx_sp] == plain_node) {
            plain_node = 0
            plain_is_root = 0
        }
        ctx_sp--
    }
    if (ctx_sp > 0 && ctx_indent[ctx_sp] == indent) {
        if (ctx_node[ctx_sp] != node && ctx_node[ctx_sp] == plain_node) {
            plain_node = 0
            plain_is_root = 0
        }
        ctx_node[ctx_sp] = node
    } else {
        ctx_indent[++ctx_sp] = indent
        ctx_node[ctx_sp] = node
    }
}

function clear_context(indent,    i, j) {
    if (ctx_sp > 0 && ctx_indent[ctx_sp] == indent) {
        if (ctx_node[ctx_sp] == plain_node) {
            plain_node = 0
            plain_is_root = 0
        }
        ctx_sp--
        return
    }
    for (i = ctx_sp; i >= 1; i--) {
        if (ctx_indent[i] == indent) {
            if (ctx_node[i] == plain_node) {
                plain_node = 0
                plain_is_root = 0
            }
            for (j = i; j < ctx_sp; j++) {
                ctx_indent[j] = ctx_indent[j + 1]
                ctx_node[j] = ctx_node[j + 1]
            }
            ctx_sp--
            return
        }
        if (ctx_indent[i] < indent) {
            return
        }
    }
}

function set_list_context(indent, sequence) {
    if (list_sp > 0 && list_indent[list_sp] == indent) {
        list_node_stk[list_sp] = sequence
        return
    }
    while (list_sp > 0 && list_indent[list_sp] > indent) {
        list_sp--
    }
    if (list_sp > 0 && list_indent[list_sp] == indent) {
        list_node_stk[list_sp] = sequence
    } else {
        list_indent[++list_sp] = indent
        list_node_stk[list_sp] = sequence
    }
}

function clear_list_context(indent,    i, j) {
    if (list_sp > 0 && list_indent[list_sp] == indent) {
        list_sp--
        return
    }
    for (i = list_sp; i >= 1; i--) {
        if (list_indent[i] == indent) {
            for (j = i; j < list_sp; j++) {
                list_indent[j] = list_indent[j + 1]
                list_node_stk[j] = list_node_stk[j + 1]
            }
            list_sp--
            return
        }
        if (list_indent[i] < indent) {
            return
        }
    }
}

function clear_deeper(indent,    i) {
    while (ctx_sp > 0 && ctx_indent[ctx_sp] > indent) {
        if (ctx_node[ctx_sp] == plain_node) {
            plain_node = 0
            plain_is_root = 0
        }
        ctx_sp--
    }
    while (list_sp > 0 && list_indent[list_sp] > indent) {
        list_sp--
    }
    if (explicit_key_count > 0) {
        for (i = indent + 1; i <= max_explicit_indent; i++) {
            if (i in explicit_key_valid) {
                delete explicit_key[i]
                delete explicit_key_valid[i]
                delete explicit_key_last_line[i]
                explicit_key_count--
            }
        }
    }
}

function clear_structure(    i) {
    ctx_sp = 0
    list_sp = 0
    plain_node = 0
    plain_is_root = 0
    if (explicit_key_count > 0) {
        for (i = 0; i <= max_explicit_indent; i++) {
            if (i in explicit_key_valid) {
                delete explicit_key[i]
                delete explicit_key_valid[i]
                delete explicit_key_last_line[i]
            }
        }
        explicit_key_count = 0
        max_explicit_indent = 0
    }
}

function find_parent(indent,    i) {
    for (i = ctx_sp; i >= 1; i--) {
        if (ctx_indent[i] < indent) {
            return ctx_node[i]
        }
    }
    return 0
}

function validate_container_indent(node, indent, source_line) {
    if (!(node in container_entry_indent)) {
        container_entry_indent[node] = indent
    } else if (container_entry_indent[node] != indent) {
        fail("inconsistent collection indentation on line " source_line)
    }
}

function close_plain_contexts() {
    plain_node = 0
    plain_is_root = 0
}

function fail_pending_explicit_keys(source_line,    i) {
    if (explicit_key_count <= 0) {
        return
    }
    for (i = 0; i <= max_explicit_indent; i++) {
        if (i in explicit_key_valid) {
            add_explicit_null(i, source_line)
        }
    }
}

function start_block(node, indicator, indent, source_line,    digit) {
    block_active = 1
    block_node = node
    block_style = substr(indicator, 1, 1)
    block_chomp = "clip"
    if (indicator ~ /-/) {
        block_chomp = "strip"
    } else if (indicator ~ /\+/) {
        block_chomp = "keep"
    }
    block_base_indent = document_marker_inline ? -1 : indent
    digit = indicator
    gsub(/[^1-9]/, "", digit)
    block_content_indent = digit == "" ? -1 : block_base_indent + (digit + 0)
    block_leading_blank_max = 0
    block_count = 0
}

function append_block_line(value, more_indented, raw_blank) {
    block_lines[++block_count] = value
    block_line_more[block_count] = more_indented
    block_line_raw_blank[block_count] = raw_blank
}

function flush_block(    value, i, line, previous, more, previous_more, seen_nonblank, last_nonblank_more, blank_run, chunks, cc, buf, buf_lines) {
    if (!block_active) {
        return
    }

    cc = 0
    buf = ""
    buf_lines = 0
    previous = ""
    previous_more = 0
    seen_nonblank = 0
    last_nonblank_more = 0
    blank_run = 0
    for (i = 1; i <= block_count; i++) {
        line = block_lines[i]
        if (block_line_raw_blank[i]) {
            if (block_content_indent >= 0) {
                line = length(line) > block_content_indent ? substr(line, block_content_indent + 1) : ""
            } else {
                line = ""
            }
        }
        more = block_line_more[i]
        if (block_line_raw_blank[i] && line != "") {
            more = 1
        }
        if (block_style == "|") {
            buf = buf line "\n"
        } else if (line == "") {
            buf = buf "\n"
            blank_run = 1
        } else {
            if (i == 1 || previous == "") {
                if (blank_run && seen_nonblank && (last_nonblank_more || more)) {
                    buf = buf "\n"
                }
                buf = buf line
            } else if (previous_more || more) {
                buf = buf "\n" line
            } else {
                buf = buf " " line
            }
            seen_nonblank = 1
            last_nonblank_more = more
            blank_run = 0
        }
        if (++buf_lines >= 64) {
            chunks[++cc] = buf
            buf = ""
            buf_lines = 0
        }
        previous = line
        previous_more = more
        delete block_lines[i]
        delete block_line_more[i]
        delete block_line_raw_blank[i]
    }
    if (block_style == ">" && block_count > 0 && previous != "") {
        buf = buf "\n"
    }
    if (buf != "") {
        chunks[++cc] = buf
    }
    value = codec_join_chunks(chunks, cc)

    if (block_chomp == "strip") {
        sub(/\n+$/, "", value)
    } else if (block_chomp == "clip") {
        sub(/\n+$/, "", value)
        if (value != "") {
            value = value "\n"
        }
    }

    node_value[block_node] = value
    if (explicit_block_node == block_node) {
        explicit_key[explicit_block_indent] = value
        explicit_block_node = 0
    }
    block_active = 0
    block_count = 0
}

function parse_mapping_into(value, parent, indent, source_line, separator,    raw_key, key, child, raw_value, raw_suffix, column, is_merge) {
    validate_container_indent(parent, indent, source_line)
    if (!separator) {
        separator = find_mapping_separator(value, 1)
    }
    if (!separator) {
        fail("invalid mapping syntax on line " source_line)
    }

    raw_key = trim(substr(value, 1, separator - 1))
    key = parse_scalar_key(raw_key, source_line)
    is_merge = parsed_key_is_merge
    raw_suffix = substr(value, separator + 1)
    raw_value = trim(raw_suffix)
    column = raw_value == "" ? indent + separator + 1 : indent + separator + leading_horizontal_width(raw_suffix) + 1
    if (raw_key != "" && raw_value ~ /^-[[:space:]]/) {
        fail("block sequence entries must begin on their own line, on line " source_line)
    }
    child = parse_value(raw_value, source_line, indent, 1, column)
    if (node_kind[child] == "pending" || need_positions) {
        node_indent[child] = indent
    }
    if (need_positions) {
        node_column[child] = column
        node_key_column[child] = indent + 1
        node_key_line[child] = source_line
    }
    add_mapping(parent, key, child, source_line, is_merge)
    parser_record_content(child, 1)
    if (source_line in source_line_comment) {
        has_any_comment = 1
        if (node_kind[child] == "scalar" || node_kind[child] == "alias" || node_style_of(child) == "flow") {
            node_line_comment[child] = source_line_comment[source_line]
        } else {
            node_key_line_comment[child] = source_line_comment[source_line]
            delete node_line_comment[child]
        }
    }

    clear_list_context(indent)
    if (node_kind[child] == "pending") {
        set_context(indent, child)
    } else if (node_kind[child] == "scalar" && is_plain_scalar_source(raw_value, source_line)) {
        set_context(indent, child)
        if (!presentation_comment_position(raw_value)) {
            plain_node = child
            plain_base_indent = indent
            plain_last_line = source_line
            plain_is_root = 0
        }
    } else {
        clear_context(indent)
    }
    return child
}

function mapping_parent(indent, source_line,    parent) {
    parent = find_parent(indent)
    if (!parent) {
        return ensure_root("mapping", source_line)
    }
    ensure_container(parent, "mapping", source_line)
    return parent
}

function parse_mapping_line(value, indent, source_line, separator) {
    parse_mapping_into(value, mapping_parent(indent, source_line), indent, source_line, separator)
}

function parse_sequence_line(value, indent, source_line,    sequence, parent, original, remainder, tag, anchor, item, separator, nested_indent) {
    if (list_sp > 0 && list_indent[list_sp] == indent) {
        sequence = list_node_stk[list_sp]
    } else if (ctx_sp > 0 && ctx_indent[ctx_sp] == indent) {
        sequence = ctx_node[ctx_sp]
        ensure_container(sequence, "sequence", source_line)
    } else {
        parent = find_parent(indent)
        if (!parent) {
            sequence = ensure_root("sequence", source_line)
        } else {
            sequence = parent
            ensure_container(sequence, "sequence", source_line)
        }
    }

    validate_container_indent(sequence, indent, source_line)

    set_list_context(indent, sequence)
    remainder = substr(value, 2)
    nested_indent = indent + 1
    while (substr(remainder, 1, 1) == " " || substr(remainder, 1, 1) == "\t") {
        nested_indent++
        remainder = substr(remainder, 2)
    }
    original = trim(remainder)

    if (original == "") {
        item = new_node("pending", source_line, "", "", "")
    } else if (original == "-" || original ~ /^-[[:space:]]/) {
        item = new_node("sequence", source_line, "", "", "")
        add_sequence(sequence, item, source_line)
        parser_record_content(item, 0)
        set_context(indent, item)
        parse_sequence_line(original, nested_indent, source_line)
        return
    } else {
        remainder = parse_properties(strip_inline_comment(original), source_line)
        tag = parsed_tag
        anchor = parsed_anchor
        separator = find_mapping_separator(remainder, 1)
        if (separator && substr(remainder, 1, 1) != "{" && substr(remainder, 1, 1) != "[") {
            item = new_node("mapping", source_line, "", "", tag)
            if (need_positions) {
                node_indent[item] = indent
                node_column[item] = nested_indent + 1
            }
            bind_anchor(anchor, item)
            add_sequence(sequence, item, source_line)
            parser_record_content(item, 0)
            set_context(indent, item)
            parse_mapping_into(remainder, item, indent + 2, source_line, separator)
            return
        }
        item = parse_value(original, source_line, indent, 1, original == "" ? indent + 2 : nested_indent + 1)
    }

    add_sequence(sequence, item, source_line)
    parser_record_content(item, 0)
    if (source_line in source_line_comment) {
        node_line_comment[item] = source_line_comment[source_line]
        has_any_comment = 1
    }
    if (node_kind[item] == "pending" || need_positions) {
        node_indent[item] = indent
    }
    if (need_positions) {
        node_column[item] = original == "" ? indent + 2 : nested_indent + 1
    }
    if (node_kind[item] == "pending" || node_kind[item] == "mapping" ||
        (node_kind[item] == "scalar" && is_plain_scalar_source(original, source_line))) {
        set_context(indent, item)
        if (node_kind[item] == "scalar" && !presentation_comment_position(original)) {
            plain_node = item
            plain_base_indent = indent
            plain_last_line = source_line
            plain_is_root = 0
        }
    } else {
        clear_context(indent)
    }
}

function indentation(value, source_line,    pos) {
    pos = match(value, /[^ ]/)
    if (!pos) {
        return length(value)
    }
    if (substr(value, pos, 1) == "\t") {
        fail("tabs cannot be used for indentation on line " source_line)
    }
    return pos - 1
}

function parse_directive(text, source_line,    count, handle, prefix, directive_piece) {
    count = split(text, directive_piece, /[[:space:]]+/)

    document_directive_pending[document_index] = 1
    if (directive_piece[1] == "%YAML") {
        if (count != 2 || directive_piece[2] !~ /^[0-9]+\.[0-9]+$/) {
            fail("malformed YAML directive on line " source_line)
        }
        if (document_yaml_directive_seen[document_index]) {
            fail("duplicate YAML directive on line " source_line)
        }
        document_yaml_directive_seen[document_index] = 1
        return
    }
    if (directive_piece[1] == "%TAG" && count == 3) {
        handle = directive_piece[2]
        prefix = directive_piece[3]
        if (substr(handle, 1, 1) == "!" && substr(handle, length(handle), 1) == "!") {
            if (document_tag_directive_seen[document_index SUBSEP handle]) {
                fail("duplicate TAG directive on line " source_line)
            }
            document_tag_directive_seen[document_index SUBSEP handle] = 1
            tag_prefix[document_index SUBSEP handle] = prefix
            return
        }
        fail("malformed TAG directive on line " source_line)
    }
    if (directive_piece[1] == "%TAG") {
        fail("malformed TAG directive on line " source_line)
    }
    if (substr(directive_piece[1], 1, 1) == "%") {
        return
    }
    fail("unsupported or malformed directive on line " source_line)
}

function add_explicit_value(indent, text, source_line,    parent, child, raw_value) {
    if (!(indent in explicit_key_valid)) {
        fail("explicit mapping value has no scalar key on line " source_line)
    }
    parent = mapping_parent(indent, source_line)
    raw_value = trim(substr(text, 2))
    if (raw_value ~ /^-[[:space:]]/) {
        child = new_node("sequence", source_line, "", "", "")
        add_mapping(parent, explicit_key[indent], child, source_line, 0)
        parser_record_content(child, 1)
        set_list_context(indent + 2, child)
        parse_sequence_line(raw_value, indent + 2, source_line)
    } else {
        child = parse_value(raw_value, source_line, indent, 1, raw_value == "" ? indent + 2 : indent + 2 + leading_horizontal_width(substr(text, 2)))
        add_mapping(parent, explicit_key[indent], child, source_line, 0)
        parser_record_content(child, 1)
    }
    if (node_kind[child] == "pending" || need_positions) {
        node_indent[child] = indent
    }
    if (need_positions) {
        node_key_column[child] = indent + 1
        node_key_line[child] = source_line
        node_column[child] = raw_value == "" ? indent + 2 : indent + 2 + leading_horizontal_width(substr(text, 2))
    }
    delete explicit_key[indent]
    delete explicit_key_valid[indent]
    delete explicit_key_last_line[indent]
    explicit_key_count--
    if (node_kind[child] == "pending" || (node_kind[child] == "scalar" && raw_value != "" &&
        substr(raw_value, 1, 1) != "\"" && substr(raw_value, 1, 1) != SQ)) {
        set_context(indent, child)
        if (node_kind[child] == "scalar") {
            plain_node = child
            plain_base_indent = 0
            plain_last_line = source_line
            plain_is_root = 0
        }
    }
}

function add_explicit_null(indent, source_line,    parent, child) {
    if (!(indent in explicit_key_valid)) {
        return
    }
    # The key without a value ended earlier; it belongs to its own line.
    source_line = explicit_key_line[indent]
    parent = mapping_parent(indent, source_line)
    child = new_node("scalar", source_line, "", "null", "")
    add_mapping(parent, explicit_key[indent], child, source_line, 0)
    if (need_positions) {
        node_key_column[child] = indent + 1
        node_key_line[child] = source_line
    }
    parser_record_content(child, 1)
    delete explicit_key[indent]
    delete explicit_key_valid[indent]
    delete explicit_key_last_line[indent]
    explicit_key_count--
}

function find_explicit_key_indent(indent,    i) {
    if (explicit_key_count <= 0) {
        return -1
    }
    for (i = indent - 1; i >= 0; i--) {
        if (i in explicit_key_valid) {
            return i
        }
    }
    return -1
}

function fill_pending_scalar(node, text, source_line,    cleaned, remainder, tag, anchor, target, existing_tag) {
    cleaned = strip_inline_comment(trim(text))
    remainder = parse_properties(cleaned, source_line)
    tag = parsed_tag
    anchor = parsed_anchor
    if (remainder == "" || substr(remainder, 1, 1) == "[" || substr(remainder, 1, 1) == "{" || remainder ~ /^[|>]/) {
        return 0
    }
    if (substr(remainder, 1, 1) == "*" && valid_anchor_name(substr(remainder, 2))) {
        target = document_index SUBSEP substr(remainder, 2)
        if (!(target in anchor_target)) {
            fail("undefined or forward alias " remainder " on line " source_line)
        }
        target = resolve_alias(anchor_target[target])
        if (node_kind[target] != "scalar") {
            fail("collection alias cannot fill a scalar value on line " source_line)
        }
        node_kind[node] = "scalar"
        node_value[node] = node_value[target]
        node_type[node] = node_type[target]
        existing_tag = node_tag_of(target)
        if (existing_tag != "") {
            node_tag[node] = existing_tag
            has_any_tag = 1
        }
        return 1
    }
    node_kind[node] = "scalar"
    node_value[node] = scalar_value(remainder)
    existing_tag = node_tag_of(node)
    if (tag == "") {
        tag = existing_tag
    } else if (existing_tag != "" && existing_tag != tag) {
        fail("multiple tags on one node on line " source_line)
    }
    node_type[node] = scalar_type(remainder, tag, node_value[node])
    if (tag != "") {
        node_tag[node] = tag
        has_any_tag = 1
    }
    if (anchor != "") {
        if (node_anchor_of(node) != "") {
            fail("multiple anchors on one node on line " source_line)
        }
        bind_anchor(anchor, node)
    }
    if (substr(remainder, 1, 1) != "\"" && substr(remainder, 1, 1) != SQ) {
        plain_node = node
        plain_base_indent = 0
        plain_last_line = source_line
        plain_is_root = ((document_index in document_root) && document_root[document_index] == node) ? 1 : 0
    }
    return 1
}

function extend_pending_properties(node, text, source_line,    remainder, tag, anchor, existing_tag) {
    remainder = parse_properties(strip_inline_comment(trim(text)), source_line)
    tag = parsed_tag
    anchor = parsed_anchor
    if (remainder != "" || (tag == "" && anchor == "")) {
        return 0
    }
    if (tag != "") {
        existing_tag = node_tag_of(node)
        if (existing_tag != "" && existing_tag != tag) {
            fail("multiple tags on one node on line " source_line)
        }
        node_tag[node] = tag
        has_any_tag = 1
    }
    if (anchor != "") {
        if (node_anchor_of(node) != "") {
            fail("multiple anchors on one node on line " source_line)
        }
        bind_anchor(anchor, node)
    }
    return 1
}

function append_plain_scalar(node, text, source_line,    cleaned, separator) {
    cleaned = strip_inline_comment(trim(text))
    if (cleaned == "") {
        return 0
    }
    if (find_top_level_colon(cleaned, 1)) {
        fail("mapping indicator inside multiline plain scalar on line " source_line)
    }
    separator = source_line > plain_last_line + 1 ? "\n" : " "
    node_value[node] = node_value[node] separator scalar_value(cleaned)
    # Rescanning the whole value per line would be quadratic, and no typed
    # scalar other than an already classified one is this long.
    if (length(node_value[node]) <= 256) {
        node_type[node] = scalar_type(node_value[node], node_tag_of(node), node_value[node])
    }
    plain_last_line = source_line
    if (strip_inline_comment(text) != trim(text)) {
        plain_node = 0
        plain_is_root = 0
    }
    return 1
}

function process_line(raw, source_line,    indent, text, clean, key_text, separator, root, marker_content, parent, prefix, candidate, tab_position, explicit_indent, comment_at) {
    sub(/\r$/, "", raw)

    if (block_active) {
        candidate = strip_inline_comment(trim(raw))
        if (raw !~ /^[[:space:]]/ && (candidate == "..." || candidate == "---" || candidate ~ /^---[[:space:]]/)) {
            flush_block()
        }
    }

    if (block_active) {
        if (block_content_indent < 0 && raw ~ /^ *\t[ \t]*$/) {
            prefix = raw
            sub(/\t.*$/, "", prefix)
            if (length(prefix) == 0) {
                fail("tabs cannot begin block scalar indentation on line " source_line)
            }
            if (block_leading_blank_max > length(prefix)) {
                fail("invalid block scalar indentation on line " source_line)
            }
            block_content_indent = length(prefix)
            append_block_line(substr(raw, block_content_indent + 1), 1, 0)
            return
        }
        if (raw ~ /^[[:space:]]*$/) {
            if (block_content_indent < 0 && length(raw) > block_leading_blank_max) {
                block_leading_blank_max = length(raw)
            }
            append_block_line(raw, 0, 1)
            return
        }
        prefix = raw
        sub(/[^ ].*$/, "", prefix)
        indent = length(prefix)
        if (block_content_indent < 0 && indent > block_base_indent) {
            if (block_leading_blank_max > indent) {
                fail("invalid block scalar indentation on line " source_line)
            }
            block_content_indent = indent
        }
        if (block_content_indent >= 0 && indent >= block_content_indent) {
            append_block_line(substr(raw, block_content_indent + 1),
                indent > block_content_indent || substr(raw, block_content_indent + 1, 1) ~ /[ \t]/, 0)
            return
        }
        if (block_content_indent >= 0 && trim(raw) ~ /^#/) {
            flush_block()
        } else if (indent > block_base_indent) {
            if (block_content_indent < 0 || indent < block_content_indent) {
                fail("invalid block scalar indentation on line " source_line)
            }
        } else {
            flush_block()
        }
    }

    if (raw ~ /^[[:space:]]*#/) {
        close_plain_contexts()
        parser_pending_comment_add(raw, source_line)
        return
    }
    if (raw ~ /^[[:space:]]*$/) {
        parser_flush_pending_foot()
        return
    }

    multiline_scalar_delimiter = !index(raw, "\n") && raw ~ /["']/ ? multiline_scalar_quote(raw) : ""
    if (multiline_scalar_delimiter != "") {
        multiline_scalar_active = 1
        multiline_scalar_line = source_line
        multiline_scalar_chunk_count = 1
        multiline_scalar_chunks[1] = raw
        multiline_scalar_open = 1
        multiline_scalar_min_indent = flow_continuation_indent(raw)
        return
    }

    if (!multiline_flow_reentry && flow_balance(raw) > 0) {
        if (raw ~ /,#[^[:space:]]/) {
            fail("comments in flow collections require separation on line " source_line)
        }
        multiline_flow_active = 1
        multiline_flow_line = source_line
        multiline_flow_first = start_flow_line(raw)
        multiline_flow_chunk_count = 1
        multiline_flow_chunks[1] = multiline_flow_first
        multiline_flow_total_len = length(multiline_flow_first)
        multiline_flow_last_char = substr(trim(multiline_flow_first), length(trim(multiline_flow_first)), 1)
        mflow_quote = ""
        mflow_escaped = 0
        mflow_braces = 0
        mflow_brackets = 0
        flow_balance_step(multiline_flow_first)
        flow_position_start(multiline_flow_first, source_line)
        multiline_flow_min_indent = flow_continuation_indent(raw)
        multiline_flow_root = flow_opening(raw)
        multiline_flow_comment_break = 0
        return
    }

    if (index(raw, "\t")) {
        if (raw ~ /^ *-[ ]*\t-([[:space:]]|$)/ ||
            raw ~ /^ *\?[ ]*\t-([[:space:]]|$)/ ||
            raw ~ /^ *:[ ]*\t-([[:space:]]|$)/) {
            fail("tabs cannot separate block collection indicators on line " source_line)
        }

        prefix = raw
        sub(/[^ \t].*$/, "", prefix)
        if (index(prefix, "\t")) {
            candidate = substr(raw, length(prefix) + 1)
            tab_position = index(raw, "\t")
            if (find_mapping_separator(candidate, 1)) {
                fail("tabs cannot be used for mapping indentation on line " source_line)
            }
            if (substr(candidate, 1, 1) == "[" || substr(candidate, 1, 1) == "{") {
                raw = candidate
            } else {
                raw = substr(raw, 1, tab_position - 1) candidate
            }
        }
    }

    if (!document_ended && plain_is_root && plain_node) {
        root = plain_node
        candidate = strip_inline_comment(trim(raw))
        if (!(raw !~ /^[[:space:]]/ && (candidate == "---" || candidate ~ /^---[[:space:]]/ || candidate == "...")) &&
            (raw ~ /^[[:space:]]/ || !find_mapping_separator(candidate, 1))) {
            append_plain_scalar(root, raw, source_line)
            return
        }
    }

    indent = indentation(raw, source_line)
    text = substr(raw, indent + 1)
    comment_at = presentation_comment_position(text)
    if (comment_at) {
        has_any_comment = 1
        source_line_comment[source_line] = trim(substr(text, comment_at + 1))
        clean = trim(substr(text, 1, comment_at - 1))
    } else {
        clean = trim(text)
    }
    if (indent == 0 && (clean == "---" || clean == "...")) parser_flush_pending_foot()

    root = (document_index in document_root) ? document_root[document_index] : 0
    if (root && indent == 0 && node_kind[root] == "pending") {
        if (extend_pending_properties(root, text, source_line)) {
            return
        }
        if (text != "-" && text !~ /^-[[:space:]]/ &&
            text != "?" && text !~ /^\?[[:space:]]/ &&
            text != ":" && text !~ /^:[[:space:]]/ &&
            !find_mapping_separator(text, 1) && fill_pending_scalar(root, text, source_line)) {
            return
        }
    }

    if (substr(text, 1, 1) == "%") {
        if (document_ended && indent == 0) {
            document_index++
            document_ended = 0
            clear_structure()
        } else if (indent != 0 || (document_index in document_root) || document_explicit[document_index]) {
            fail("directives must appear before a document on line " source_line)
        }
        parse_directive(clean, source_line)
        return
    }

    if (clean == "---" || clean ~ /^---[[:space:]]/) {
        marker_content = trim(substr(clean, 4))
        if (marker_content ~ /^[!&]/ && find_mapping_separator(marker_content, 1)) {
            fail("node properties cannot introduce a mapping on a document marker, on line " source_line)
        }
        fail_pending_explicit_keys(source_line)
        if (document_has_content[document_index] || document_explicit[document_index]) {
            if (!document_has_content[document_index]) {
                create_empty_document(source_line)
            }
            document_index++
        }
        document_explicit[document_index] = 1
        delete document_directive_pending[document_index]
        document_ended = 0
        clear_structure()
        if (marker_content != "") {
            document_marker_inline = 1
            process_line(marker_content, source_line)
            document_marker_inline = 0
        }
        return
    }
    if (clean == "...") {
        if (document_ended) {
            return
        }
        if (document_directive_pending[document_index]) {
            fail("directive requires a document marker before line " source_line)
        }
        fail_pending_explicit_keys(source_line)
        if (!document_has_content[document_index] && document_explicit[document_index]) {
            create_empty_document(source_line)
        }
        document_ended = 1
        clear_structure()
        return
    }
    if (document_ended) {
        if ((document_index in document_root) || document_explicit[document_index] || document_has_content[document_index]) {
            document_index++
        }
        document_ended = 0
        clear_structure()
        parser_last_content_node = 0
    }

    clear_deeper(indent)
    explicit_indent = find_explicit_key_indent(indent)
    if (explicit_indent >= 0) {
        separator = source_line > explicit_key_last_line[explicit_indent] + 1 ? "\n" : " "
        explicit_key[explicit_indent] = explicit_key[explicit_indent] separator scalar_value(strip_inline_comment(trim(text)))
        explicit_key_last_line[explicit_indent] = source_line
        return
    }
    parent = find_parent(indent)
    if (parent && parent == plain_node && indent > plain_base_indent) {
        append_plain_scalar(parent, text, source_line)
        return
    }
    if (parent && node_kind[parent] == "pending" &&
        trim(text) ~ /^[|>]([-+]?[1-9]?|[1-9][-+]?)$/) {
        node_kind[parent] = "scalar"
        delete node_value[parent]
        node_type[parent] = "string"
        start_block(parent, trim(text), node_indent[parent], source_line)
        return
    }
    if (parent && node_kind[parent] == "pending" &&
        text != "-" && text !~ /^-[[:space:]]/ &&
        text != "?" && text !~ /^\?[[:space:]]/ &&
        text != ":" && text !~ /^:[[:space:]]/ &&
        !find_mapping_separator(text, 1)) {
        if (extend_pending_properties(parent, text, source_line)) {
            return
        }
        if (fill_pending_scalar(parent, text, source_line)) {
            return
        }
    }
    if (text == "?" || text ~ /^\?[[:space:]]/) {
        if (indent in explicit_key_valid) {
            add_explicit_null(indent, source_line)
        }
        key_text = trim(substr(text, 2))
        if (key_text ~ /^[|>]([-+]?[1-9]?|[1-9][-+]?)$/) {
            explicit_key[indent] = ""
            explicit_key_valid[indent] = 1
            explicit_key_last_line[indent] = source_line
            explicit_key_line[indent] = source_line
            explicit_key_count++
            if (indent > max_explicit_indent) max_explicit_indent = indent
            explicit_block_node = new_node("scalar", source_line, "", "string", "")
            explicit_block_indent = indent
            start_block(explicit_block_node, key_text, indent, source_line)
            return
        }
        if (key_text == "" || substr(key_text, 1, 1) == "[" || substr(key_text, 1, 1) == "{" || find_top_level_colon(key_text, 1)) {
            fail("collection-valued complex keys are not supported on line " source_line)
        }
        explicit_key[indent] = parse_scalar_key(key_text, source_line)
        explicit_key_valid[indent] = 1
        explicit_key_last_line[indent] = source_line
        explicit_key_line[indent] = source_line
        explicit_key_count++
        if (indent > max_explicit_indent) max_explicit_indent = indent
        return
    }
    if (text == ":" || text ~ /^:[[:space:]]/) {
        add_explicit_value(indent, text, source_line)
        return
    }
    if (indent in explicit_key_valid) {
        add_explicit_null(indent, source_line)
    }

    if (text == "-" || text ~ /^-[[:space:]]/) {
        parse_sequence_line(text, indent, source_line)
        return
    }

    separator = find_mapping_separator(clean, 1)
    if (separator) {
        parse_mapping_line(clean, indent, source_line, separator)
        return
    }

    if ((indent != 0 && substr(trim(text), 1, 1) != "[" && substr(trim(text), 1, 1) != "{") ||
        (document_index in document_root)) {
        fail("unknown syntax on line " source_line)
    }
    root = parse_value(text, source_line, indent, 1, indent + 1)
    if (need_positions) {
        node_column[root] = indent + 1
    }
    set_document_root(root)
    if (block_active && block_node == root && indent == 0) {
        block_base_indent = -1
    }
    if (node_kind[root] == "scalar" && is_plain_scalar_source(text, source_line) && !presentation_comment_position(text)) {
        plain_node = root
        plain_base_indent = indent
        plain_last_line = source_line
        plain_is_root = 1
    }
}

# Parses one self-contained block line: an optional "- ", an optional simple
# key, and a value that needs no lookahead. Returns 0 without consuming the line
# for anything else, which process_line then handles in full. Every shape
# accepted here must build the same graph that process_line would.
function parse_common_line(raw, source_line,    indent, text, comment_at, comment, dash, colon, key, value, first, plain, shape, entry_indent, parent, node, column, colon_seen, depth, deep, seen_key, entry) {
    if (index(raw, "\r")) sub(/\r$/, "", raw)
    if (!match(raw, /[^ ]/)) return 0
    indent = RSTART - 1
    if (block_active) {
        if (block_content_indent <= 0 || indent < block_content_indent ||
            substr(raw, RSTART, 1) == "\t") return 0
        append_block_line(substr(raw, block_content_indent + 1), indent > block_content_indent, 0)
        return 1
    }
    if (multiline_scalar_active || multiline_flow_active || document_ended || explicit_key_count || plain_is_root ||
        (plain_node && indent > plain_base_indent)) return 0

    entry_indent = indent
    if (substr(raw, RSTART, 2) == "- ") {
        dash = 1
        text = substr(raw, RSTART + 2)
        entry_indent += 2
    } else {
        text = indent ? substr(raw, RSTART) : raw
    }
    if (index(text, "#")) {
        if (text ~ /^#|["'[{]/) return 0
        comment_at = index(text, " #")
        if (comment_at) {
            comment = trim(substr(text, comment_at + 2))
            text = substr(text, 1, comment_at - 1)
            sub(/ +$/, "", text)
        }
    }
    colon = index(text, ":")
    if (!colon) {
        if (!dash) return 0
    } else if (text ~ /^[A-Za-z0-9_][A-Za-z0-9_.\/-]*: [A-Za-z0-9_\/.+~]([A-Za-z0-9_\/.+~=,()@ -]*[A-Za-z0-9_\/.+~=,()@-])?$/) {
        # The most common line of all needs no separate look at its value.
        key = substr(text, 1, colon - 1)
        plain = 1
    } else if (text ~ /^[A-Za-z0-9_][A-Za-z0-9_.\/-]*:( |$)/) {
        key = substr(text, 1, colon - 1)
    } else if (match(text, /^("[^"\\]+"|'[^']+'):( |$)/)) {
        colon = substr(text, RLENGTH, 1) == " " ? RLENGTH - 1 : RLENGTH
        key = substr(text, 2, colon - 3)
    } else if (dash) {
        colon_seen = 1
        colon = 0
    } else {
        return 0
    }
    value = colon ? substr(text, colon + 2) : text
    if (colon) colon_seen = 1

    if (plain) {
        first = substr(value, 1, 1)
    } else if (value == "") {
        if (!colon || length(text) > colon) return 0
        shape = "pending"
    } else {
        first = substr(value, 1, 1)
        if (value ~ /^[A-Za-z0-9_\/.+~$(<=^;\200-\377-]([A-Za-z0-9_\/.+~=,()@$*:;&!?<>^|%#"'\\\200-\377 -]*[A-Za-z0-9_\/.+~=,()@$*;&!?<>^|%#"'\\\200-\377-])?$/) {
            if ((colon_seen && index(value, ": ")) || (first == "-" && (value == "-" || substr(value, 2, 1) == " "))) return 0
            plain = 1
        } else if (first == "\"") {
            if (value !~ /^"[^"]*"$/ || value ~ /\\"$/) return 0
            shape = "double"
        } else if (first == SQ) {
            if (value !~ /^'[^']*'$/) return 0
            shape = "single"
        } else if (first == "[") {
            if (value !~ /^\[([^][{}#"']|"[^][{}#"'\\]*"|'[^][{}#"']*')*\]$/) return 0
            shape = "flow"
        } else if (first == "{") {
            if (!colon || value !~ /^\{([^][{}#"']|"[^][{}#"'\\]*"|'[^][{}#"']*')*\}$/) return 0
            shape = "flow"
        } else if (first == "|" || first == ">") {
            if (!colon || value !~ /^[|>][-+]?$/) return 0
            shape = "block"
        } else {
            # Braces are content here, but process_line balances them across
            # lines, so only closed ${NAME} and ${{ expression }} forms are taken.
            if (value !~ /^[A-Za-z0-9_\/.$(-][^][{}"'\t\r]*(\{(\{[^][{}"'\t\r]*('[^][{}"'\t\r]*'[^][{}"'\t\r]*)*\}|[^][{}"'\t\r]*)\}[^][{}"'\t\r]*)+$/ ||
                value ~ /: |[: ]$|^- /) return 0
            plain = 1
        }
    }

    while (ctx_sp > 0 && ctx_indent[ctx_sp] > indent) {
        if (ctx_node[ctx_sp] == plain_node) plain_node = 0
        ctx_sp--
    }
    while (list_sp > 0 && list_indent[list_sp] > indent) list_sp--
    if (dash) {
        if (list_sp > 0 && list_indent[list_sp] == indent) parent = list_node_stk[list_sp]
        else if (ctx_sp > 0) parent = ctx_node[ctx_sp]
        else parent = (document_index in document_root) ? document_root[document_index] : ensure_root("sequence", source_line)
    } else {
        if (ctx_sp > 0 && ctx_indent[ctx_sp] < indent) parent = ctx_node[ctx_sp]
        else if (ctx_sp > 1) parent = ctx_node[ctx_sp - 1]
        else parent = (document_index in document_root) ? document_root[document_index] : ensure_root("mapping", source_line)
    }
    # Consecutive entries usually share a container that is already known to
    # have this kind, indentation, and permitted depth.
    if (dash && parent == common_sequence) {
        if (common_sequence_indent != indent) return 0
    } else if (dash || parent != common_mapping) {
        if (node_kind[parent] == "pending") ensure_container(parent, dash ? "sequence" : "mapping", source_line)
        else if (node_kind[parent] != (dash ? "sequence" : "mapping")) return 0
        if (!(parent in container_entry_indent)) container_entry_indent[parent] = indent
        else if (container_entry_indent[parent] != indent) return 0
        deep = max_depth > 0 && node_depth[parent] >= max_depth
        if (!deep && dash) {
            common_sequence = parent
            common_sequence_indent = indent
        } else if (!deep) {
            common_mapping = parent
            common_mapping_indent = indent
        }
    } else if (common_mapping_indent != indent) {
        return 0
    }

    if (comment_at) has_any_comment = 1
    if (dash) {
        if (list_sp == 0 || list_indent[list_sp] != indent) {
            list_indent[++list_sp] = indent
            list_node_stk[list_sp] = parent
        }
        if (colon) {
            if (max_nodes > 0 && node_count >= max_nodes) fail("node limit exceeded (max " max_nodes ")")
            if (deep) fail("collection depth limit exceeded (max " max_depth ")")
            node = ++node_count
            node_kind[node] = "mapping"
            node_depth[node] = depth = node_depth[parent] + 1
            node_parent[node] = parent
            if (need_positions) {
                node_line[node] = source_line
                node_indent[node] = indent
                node_column[node] = entry_indent + 1
            }
            if (need_parent_edge) node_parent_edge[node] = "index " (sequence_count[parent] + 0)
            if (document_index != file_document_offset) node_document[node] = document_index - file_document_offset
            if (combined_files_mode) {
                node_file_index[node] = current_input_file_index
                node_filename[node] = current_input_filename
            }
            sequence_child[parent, ++sequence_count[parent]] = node
            if (parser_pending_comment != "") parser_record_content(node, 0)
            if (ctx_sp == 0 || ctx_indent[ctx_sp] != indent) ctx_indent[++ctx_sp] = indent
            ctx_node[ctx_sp] = node
            container_entry_indent[node] = entry_indent
            parent = node
            deep = max_depth > 0 && depth >= max_depth
            if (!deep) {
                common_mapping = parent
                common_mapping_indent = entry_indent
            }
        }
    }

    if (need_positions || !plain) column = colon ? entry_indent + colon + (value == "" ? 1 : 2) : entry_indent + 1
    if (!plain && shape == "flow") {
        node = need_positions ? 0 : parse_simple_flow(value, source_line)
        if (!node) node = parse_value(value, source_line, entry_indent, 1, column)
    } else if (!plain && shape == "pending") {
        node = new_node("pending", need_positions ? source_line : 0, "", "", "")
    } else {
        # Scalars dominate real files, so they are created and attached here
        # rather than through new_node, add_mapping, and add_sequence.
        if (max_nodes > 0 && node_count >= max_nodes) fail("node limit exceeded (max " max_nodes ")")
        node = ++node_count
        node_kind[node] = "scalar"
        if (need_positions) node_line[node] = source_line
        if (document_index != file_document_offset) node_document[node] = document_index - file_document_offset
        if (combined_files_mode) {
            node_file_index[node] = current_input_file_index
            node_filename[node] = current_input_filename
        }
        if (plain) {
            node_value[node] = value
            if (first >= "0" && first <= "9") node_type[node] = value ~ /^(0|[1-9][0-9]*)$/ ? "int" : scalar_type(value, "", value)
            else if (value == "true" || value == "false") node_type[node] = "bool"
            else if (index("+-.~", first) || (length(value) <= 5 && index("nNtTfF", first))) node_type[node] = scalar_type(value, "", value)
            else node_type[node] = "string"
        } else {
            node_type[node] = "string"
            if (shape == "block") start_block(node, value, entry_indent, source_line)
            else node_value[node] = shape == "double" && index(value, "\\") ? scalar_value(value) : substr(value, 2, length(value) - 2)
            if (need_style) {
                node_style[node] = shape != "block" ? shape : (first == "|" ? "literal" : "folded")
                has_any_style = 1
            }
        }
    }
    if (need_positions) node_column[node] = column
    if (colon) {
        if (need_positions || (!plain && shape == "pending")) node_indent[node] = entry_indent
        if (need_positions) {
            node_key_column[node] = entry_indent + 1
            node_key_line[node] = source_line
        }
        seen_key = parent SUBSEP key
        if (deep || (!plain && (shape == "flow" || shape == "pending")) || (seen_key in mapping_direct) ||
            (has_any_merge && (parent in mapping_has_merge))) {
            add_mapping(parent, key, node, source_line, 0)
        } else {
            entry = ++mapping_count[parent]
            mapping_key[parent, entry] = key
            mapping_child[parent, entry] = node
            mapping_direct[seen_key] = node
            if (need_scalar_parent) node_parent[node] = parent
            if (need_parent_edge || has_any_comment) node_parent_edge[node] = "key " key
        }
        if (list_sp > 0 && list_indent[list_sp] == entry_indent) list_sp--
    } else {
        entry_indent = indent
        if (need_positions) node_indent[node] = indent
        if (deep || (!plain && shape == "flow")) {
            add_sequence(parent, node, source_line)
        } else {
            entry = ++sequence_count[parent]
            sequence_child[parent, entry] = node
            if (need_scalar_parent) node_parent[node] = parent
            if (need_parent_edge) node_parent_edge[node] = "index " (entry - 1)
        }
    }
    if (parser_pending_comment != "") parser_record_content(node, colon ? 1 : 0)
    parser_last_content_node = node
    parser_last_content_is_key = colon ? 1 : 0
    if (comment_at) {
        if (shape == "pending") node_key_line_comment[node] = comment
        else node_line_comment[node] = comment
    }

    plain_node = 0
    if (plain || shape == "pending") {
        if (ctx_sp == 0 || ctx_indent[ctx_sp] != entry_indent) ctx_indent[++ctx_sp] = entry_indent
        ctx_node[ctx_sp] = node
        if (plain && (colon || !comment_at)) {
            plain_node = node
            plain_base_indent = entry_indent
            plain_last_line = source_line
        }
    } else if (ctx_sp > 0 && ctx_indent[ctx_sp] == entry_indent) {
        ctx_sp--
    }
    return 1
}

function yaml_feed_line(raw, source_line, strict_indent,    prefix, trimmed, first, clean, joined, i) {
    if (block_active) {
        process_line(raw, source_line)
        return
    }
    if (multiline_scalar_active) {
        if (strict_indent) {
            if (raw ~ /^(---|\.\.\.)([[:space:]]|$)/) {
                fail("document markers cannot appear inside quoted scalars on line " source_line)
            }
            prefix = raw
            sub(/[^ ].*$/, "", prefix)
            if (raw !~ /^[[:space:]]*$/ && length(prefix) < multiline_scalar_min_indent) {
                fail("invalid quoted scalar indentation on line " source_line)
            }
        }
        multiline_scalar_chunks[++multiline_scalar_chunk_count] = "\n" raw
        multiline_scalar_open = multiline_quote_step(raw, multiline_scalar_delimiter, multiline_scalar_open)
        if (!multiline_scalar_open) {
            if (inplace_mode) {
                source_multiline_scalar_end[multiline_scalar_line] = source_line
            }
            joined = codec_join_chunks(multiline_scalar_chunks, multiline_scalar_chunk_count)
            for (i = 1; i <= multiline_scalar_chunk_count; i++) delete multiline_scalar_chunks[i]
            multiline_scalar_chunk_count = 0
            multiline_scalar_active = 0
            process_line(joined, multiline_scalar_line)
        }
        return
    }
    if (multiline_flow_active) {
        trimmed = trim(raw)
        first = substr(trimmed, 1, 1)
        if (strict_indent) {
            prefix = raw
            sub(/[^ ].*$/, "", prefix)
            if (trimmed != "" && trimmed !~ /^#/ &&
                first != "}" && first != "]" &&
                length(prefix) < multiline_flow_min_indent) {
                fail("invalid flow collection indentation on line " source_line)
            }
            if (trimmed == "---" || trimmed == "...") {
                fail("document markers cannot appear inside flow collections on line " source_line)
            }
            if (multiline_flow_root == "[" && trimmed ~ /^:/) {
                fail("flow mapping values must follow their keys on line " source_line)
            }
            if (raw ~ /,#[^[:space:]]/) {
                fail("comments in flow collections require separation on line " source_line)
            }
        }
        if (raw ~ /^[[:space:]]*#/) {
            multiline_flow_comment_break = 1
            flow_pending_comment_add(raw, source_line)
            return
        }
        if (multiline_flow_comment_break) {
            if (multiline_flow_last_char != "," && first != "," && first != "}" && first != "]") {
                fail("flow entries separated by a comment require a comma on line " source_line)
            }
            multiline_flow_comment_break = 0
        }
        clean = strip_flow_line_comment(raw)
        if (trim(clean) == "") {
            return
        }
        flow_position_bind_pending(multiline_flow_total_len + 2)
        flow_position_append(raw, clean, source_line, multiline_flow_total_len)
        multiline_flow_chunks[++multiline_flow_chunk_count] = " " clean
        multiline_flow_total_len += length(clean) + 1
        multiline_flow_last_char = substr(clean, length(clean), 1)
        flow_balance_step(" " clean)
        if (mflow_braces + mflow_brackets <= 0) {
            if (inplace_mode) {
                source_multiline_flow_end[multiline_flow_line] = source_line
            }
            joined = codec_join_chunks(multiline_flow_chunks, multiline_flow_chunk_count)
            for (i = 1; i <= multiline_flow_chunk_count; i++) delete multiline_flow_chunks[i]
            multiline_flow_chunk_count = 0
            multiline_flow_active = 0
            multiline_flow_reentry = 1
            process_line(joined, multiline_flow_line)
            multiline_flow_reentry = 0
            flow_position_clear()
        }
        return
    }
    process_line(raw, source_line)
}

function multiline_quote_step(value, quote, open,    i, len, char, escaped) {
    escaped = 0
    len = length(value)
    for (i = 1; i <= len; i++) {
        char = substr(value, i, 1)
        if (quote == "\"" && open && escaped) {
            escaped = 0
            continue
        }
        if (quote == "\"" && open && char == "\\") {
            escaped = 1
            continue
        }
        if (char == quote) {
            if (quote == SQ && open && substr(value, i + 1, 1) == quote) {
                i++
                continue
            }
            open = !open
        }
    }
    return open
}

function flow_balance_step(value,    i, len, char, previous) {
    len = length(value)
    for (i = 1; i <= len; i++) {
        char = substr(value, i, 1)
        previous = i > 1 ? substr(value, i - 1, 1) : " "
        if (mflow_escaped) {
            mflow_escaped = 0
            continue
        }
        if (mflow_quote == "\"" && char == "\\") {
            mflow_escaped = 1
            continue
        }
        if (mflow_quote != "") {
            if (mflow_quote == SQ && char == SQ && substr(value, i + 1, 1) == SQ) {
                i++
                continue
            }
            if (char == mflow_quote) {
                mflow_quote = ""
            }
            continue
        }
        if (char == "\"" || char == SQ) {
            mflow_quote = char
        } else if (char == "#" && (i == 1 || previous ~ /[[:space:]]/)) {
            break
        } else if (char == "{") {
            mflow_braces++
        } else if (char == "}") {
            mflow_braces--
        } else if (char == "[") {
            mflow_brackets++
        } else if (char == "]") {
            mflow_brackets--
        }
    }
}

function quote_is_open(value, quote,    i, char, escaped) {
    escaped = 0
    for (i = 2; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (quote == "\"" && escaped) {
            escaped = 0
            continue
        }
        if (quote == "\"" && char == "\\") {
            escaped = 1
            continue
        }
        if (char == quote) {
            if (quote == SQ && substr(value, i + 1, 1) == quote) {
                i++
                continue
            }
            return 0
        }
    }
    return 1
}

function multiline_quote_is_open(value, quote,    i, char, escaped, open) {
    escaped = 0
    open = 0
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (quote == "\"" && open && escaped) {
            escaped = 0
            continue
        }
        if (quote == "\"" && open && char == "\\") {
            escaped = 1
            continue
        }
        if (char == quote) {
            if (quote == SQ && open && substr(value, i + 1, 1) == quote) {
                i++
                continue
            }
            open = !open
        }
    }
    return open
}

function multiline_scalar_quote(raw,    first_line, indent, text, clean, separator, candidate, space, quote) {
    first_line = raw
    sub(/\n.*/, "", first_line)
    candidate = first_line
    sub(/[^ ].*$/, "", candidate)
    indent = length(candidate)
    text = substr(first_line, indent + 1)
    clean = trim(text)

    if (clean ~ /^---[[:space:]]/) {
        clean = trim(substr(clean, 4))
    }
    # Peel nested block indicators: "- - key: \"..." opens a quoted scalar
    # behind any number of sequence dashes and mapping keys.
    while (1) {
        if (clean ~ /^-[[:space:]]/) {
            clean = trim(substr(clean, 2))
            continue
        }
        separator = find_top_level_colon(clean, 1)
        if (separator) {
            clean = trim(substr(clean, separator + 1))
            continue
        }
        break
    }
    candidate = clean

    while (substr(candidate, 1, 1) == "&" || substr(candidate, 1, 1) == "!") {
        space = match(candidate, /[[:space:]]/)
        if (!space) {
            return ""
        }
        candidate = trim(substr(candidate, space + 1))
    }

    quote = substr(candidate, 1, 1)
    if (quote != "\"" && quote != SQ) {
        return ""
    }
    return quote_is_open(candidate, quote) ? quote : ""
}

function flow_balance(value,    i, len, char, quote, escaped, braces, brackets, previous, chunks, cn, ci, chunk, clen, next_c, first, last, inner) {
    if (!index(value, "[") && !index(value, "{")) {
        return 0
    }
    len = length(value)
    first = substr(value, 1, 1)
    last = substr(value, len, 1)
    if ((first == "{" && last == "}") || (first == "[" && last == "]")) {
        inner = substr(value, 2, len - 2)
        if (!index(inner, "{") && !index(inner, "}") && !index(inner, "[") && !index(inner, "]") &&
            !index(inner, "\"") && !index(inner, SQ) && !index(inner, "#")) {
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
            if (char == "\"" || char == SQ) {
                quote = char
            } else if (char == "#" && (i == 1 || previous ~ /[[:space:]]/)) {
                break
            } else if (char == "{") {
                braces++
            } else if (char == "}") {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]") {
                brackets--
            }
        }
        return braces + brackets
    }
    cn = codec_slice_chunks_into(value, chunks, 0)
    previous = ""
    for (ci = 1; ci <= cn; ci++) {
        chunk = chunks[ci]
        clen = length(chunk)
        for (i = 1; i <= clen; i++) {
            char = substr(chunk, i, 1)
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
                        if (i < clen) {
                            i++
                        } else {
                            chunks[ci + 1] = substr(chunks[ci + 1], 2)
                        }
                        previous = SQ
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
                return braces + brackets
            } else if (char == "{") {
                braces++
            } else if (char == "}") {
                braces--
            } else if (char == "[") {
                brackets++
            } else if (char == "]") {
                brackets--
            }
            previous = char
        }
    }
    return braces + brackets
}

