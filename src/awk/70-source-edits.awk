function presentation_plain_safe(value,    lowered) {
    lowered = tolower(value)
    if (value == "" || value ~ /^[[:space:]]/ || value ~ /[[:space:]]$/) {
        return 0
    }
    if (value ~ /^["'%]/ || value == "-" || value == "?" || value ~ /^[-?][[:space:]]/) {
        return 0
    }
    if (value == "<<" || value == "---" || value == "..." || value ~ /^(---|\.\.\.)[[:space:]]/) {
        return 0
    }
    if (value ~ /[]#:{},&*!|>@`[]/ || value ~ JSON_CTRL_RE || (has_nul_char && index(value, CHR_NUL))) {
        return 0
    }
    if (lowered == "null" || lowered == "true" || lowered == "false" || value == "~") {
        return 0
    }
    if (scalar_type(value, "", value) != "string") {
        return 0
    }
    return 1
}

function presentation_scalar_text(node, original,    quote, value, properties, remainder, space, rendered) {
    value = node_value[node]
    original = trim(original)
    properties = yaml_properties(node)
    remainder = original
    while (substr(remainder, 1, 1) == "&" || substr(remainder, 1, 1) == "!") {
        space = match(remainder, /[[:space:]]/)
        if (!space) {
            break
        }
        remainder = trim(substr(remainder, space + 1))
    }
    original = remainder
    if (node_type[node] != "string") {
        return yaml_scalar_text(node)
    }
    quote = SQ
    if (node_style_of(node) == "single" && !index(value, "\n")) {
        gsub(quote, quote quote, value)
        rendered = quote value quote
    } else if (node_style_of(node) == "double") {
        rendered = json_quote(value)
    } else if (node_style_of(node) == "plain" && presentation_plain_safe(value)) {
        rendered = value
    } else if (substr(original, 1, 1) == quote && substr(original, length(original), 1) == quote && !index(value, "\n")) {
        gsub(quote, quote quote, value)
        rendered = quote value quote
    } else if (substr(original, 1, 1) == "\"") {
        rendered = json_quote(value)
    } else if (presentation_plain_safe(value)) {
        rendered = value
    } else {
        rendered = json_quote(value)
    }
    return properties == "" ? rendered : properties " " rendered
}

# Lines inside a block scalar may continue with tabs, unlike YAML indentation.
function presentation_spaces(raw,    pos) {
    pos = match(raw, /[^ ]/)
    return pos ? pos - 1 : length(raw)
}

# Explicit keys put "?" and ":" on lines of their own, and a key without a value
# can be followed by nothing at all.
function presentation_explicit_entry(line,    text) {
    text = raw_input_line[line]
    sub(/^[[:space:]]*(-[[:space:]]+)*/, "", text)
    return text == "" || text ~ /^[?:]([[:space:]]|$)/
}

# A value can start or continue below the line that introduces it.
function presentation_continues(target,    line, end) {
    end = presentation_span_end(target)
    for (line = node_line[target] + 1; line <= end; line++) {
        if (trim(raw_input_line[line]) !~ /^(#.*)?$/) return 1
    }
    return 0
}

# Sequence dashes can share a line with what they contain, as in "- - a: 1".
# A node starts after the dashes of the sequences around it.
function presentation_indent(node, line,    raw, indent, parent, dashes, width) {
    raw = raw_input_line[line]
    indent = presentation_spaces(raw)
    if (substr(raw, indent + 1, 1) != "-") return indent
    parent = node_parent_of(node)
    if (node_kind[parent] == "mapping") {
        dashes = -1
    } else {
        dashes = 0
        while (parent && node_line[parent] == line && node_kind[node_parent_of(parent)] == "sequence") {
            dashes++
            parent = node_parent_of(parent)
        }
    }
    while (dashes-- != 0 && match(substr(raw, indent + 1), /^-[[:space:]]+/)) {
        width = RLENGTH
        if (node_kind[node_parent_of(node)] == "sequence" && substr(raw, indent + width + 1, 1) != "-") break
        indent += width
    }
    return indent
}

# A collection that lost its last entry has to say that it is empty.
function presentation_track_emptied(node,    line, raw, i, end) {
    if (!inplace_mode || !presentation_possible || presentation_flow_owner(node)) return
    line = node_line[node]
    raw = raw_input_line[line]
    sub(/\r$/, "", raw)
    if (!node_parent_of(node) || line < 1 || line in presentation_line_node || line in presentation_deleted_line ||
        raw !~ /:[[:space:]]*(#.*)?$/ || find_top_level_colon(trim(raw), 1) == 0) {
        presentation_possible = 0
        return
    }
    end = presentation_span_end(node)
    for (i = line + 1; i <= end; i++) {
        if (!(i in presentation_deleted_line) && trim(raw_input_line[i]) !~ /^(#.*)?$/) {
            presentation_possible = 0
            return
        }
    }
    presentation_line_node[line] = node
}

function presentation_attached_start(child, lower_bound,    line, raw, indent) {
    line = node_line[child]
    indent = presentation_spaces(raw_input_line[line])
    while (line > lower_bound) {
        raw = raw_input_line[line - 1]
        # Longer blank lines can be the last text of a block scalar above.
        if (trim(raw) == "" && length(raw) <= indent) {
            line--
            continue
        }
        if (trim(raw) ~ /^#/ && presentation_spaces(raw) >= indent) {
            line--
            continue
        }
        break
    }
    return line
}

function presentation_has_flow_collection(value,    i, char, previous, quote, escaped, has_lbracket, has_rbracket, has_lbrace, has_rbrace) {
    if (!index(value, "[") && !index(value, "{")) {
        return 0
    }
    quote = ""
    escaped = 0
    has_lbracket = 0
    has_rbracket = 0
    has_lbrace = 0
    has_rbrace = 0
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        previous = i > 1 ? substr(value, i - 1, 1) : ""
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
        if ((char == "\"" || char == SQ) && (i == 1 || previous ~ /[[:space:]:,\[{]/)) {
            quote = char
        } else if (char == "#" && (i == 1 || previous ~ /[[:space:]]/)) {
            break
        } else if (char == "[") {
            has_lbracket = 1
        } else if (char == "]") {
            has_rbracket = 1
        } else if (char == "{") {
            has_lbrace = 1
        } else if (char == "}") {
            has_rbrace = 1
        }
    }
    return (has_lbracket && has_rbracket) || (has_lbrace && has_rbrace)
}

function presentation_flow_owner(target,    current, parent, owner, line) {
    current = target
    if ((current in expression_missing_parent) && !expression_placeholder_attached[current]) {
        current = expression_missing_parent[current]
    }
    line = (current in node_line) ? node_line[current] : 0
    while (current) {
        if (node_style_of(current) == "flow") {
            owner = current
        }
        if (!(current in node_parent)) {
            break
        }
        parent = node_parent[current]
        if (!parent || (line && ((parent in node_line) ? node_line[parent] : 0) != line && node_style_of(parent) != "flow")) {
            break
        }
        current = parent
    }
    return owner
}

function presentation_queue_comment_before(line, value, indent,    item) {
    item = ++presentation_comment_before_count[line]
    presentation_comment_before_value[line, item] = value
    presentation_comment_before_indent[line, item] = indent
}

function presentation_queue_comment_after(line, value, indent,    item) {
    item = ++presentation_comment_after_count[line]
    presentation_comment_after_value[line, item] = value
    presentation_comment_after_indent[line, item] = indent
}

function presentation_track_comment(node, property, as_key, value,    source, start, end, line, indent, parent, i) {
    if (!inplace_mode || !presentation_possible) return 0
    if (expression_detached_copy(node)) {
        expression_forget_origin(node)
        return 1
    }
    source = (node in node_origin) ? node_origin[node] : node
    if (presentation_flow_owner(source)) return 0

    if (as_key) {
        start = property == "head_comment" ? node_key_head_comment_start[source] : node_key_foot_comment_start[source]
        end = property == "head_comment" ? node_key_head_comment_end[source] : node_key_foot_comment_end[source]
    } else {
        start = property == "head_comment" ? node_head_comment_start[source] : node_foot_comment_start[source]
        end = property == "head_comment" ? node_head_comment_end[source] : node_foot_comment_end[source]
    }
    if (start) {
        if (!end) end = start
        for (i = start; i <= end; i++) {
            if (trim(raw_input_line[i]) !~ /^#/ || i in presentation_line_node || i in presentation_deleted_line) return 0
        }
        indent = presentation_spaces(raw_input_line[start])
        for (i = start; i <= end; i++) presentation_deleted_line[i] = 1
        if (value != "") presentation_queue_comment_before(start, value, indent)
        return 1
    }

    line = (as_key && (source in node_key_line) && node_key_line[source]) ? node_key_line[source] : ((source in node_line) ? node_line[source] : 0)
    if (line < 1) return 0
    indent = presentation_spaces(raw_input_line[line])
    if (as_key && property == "head_comment") {
        presentation_queue_comment_before(line, value, indent)
        return 1
    }
    if (property == "foot_comment") {
        line = presentation_span_end(source)
        presentation_queue_comment_after(line, value, indent)
        return 1
    }
    parent = node_parent_of(source)
    if (!parent) {
        presentation_queue_comment_before(line, value, indent)
    } else if (node_kind[parent] == "sequence") {
        presentation_queue_comment_before(line, value, indent)
    } else if (node_kind[source] == "mapping" || node_kind[source] == "sequence") {
        presentation_queue_comment_after(line, value, indent + yaml_indent)
    } else {
        presentation_queue_comment_after(presentation_span_end(source), value, indent)
    }
    return 1
}

function presentation_track_owned_span(node,    line, end, i) {
    line = node_line[node]
    if (line < 1 || ((line in presentation_line_node) && presentation_line_node[line] != node)) {
        presentation_possible = 0
        return 0
    }
    end = line
    if (line in source_multiline_flow_end) {
        end = source_multiline_flow_end[line]
        for (i = line; i < end; i++) {
            if (strip_flow_line_comment(raw_input_line[i]) != trim(raw_input_line[i])) {
                presentation_possible = 0
                return 0
            }
        }
    } else if (line in source_multiline_scalar_end) {
        end = source_multiline_scalar_end[line]
    } else if (node_style_of(node) == "literal" || node_style_of(node) == "folded") {
        end = presentation_span_end(node)
    }
    presentation_line_node[line] = node
    presentation_line_end[line] = end
    return 1
}

function presentation_track_collection_reorder(target, source, kind,    parent, header, raw, text, target_end, serial, count, i, child, origin, found, previous_end, key, origin_index, seen) {
    if (node_kind[target] != kind || node_kind[source] != kind) {
        return 0
    }
    count = kind == "mapping" ? mapping_count[target] : sequence_count[target]
    if (count == 0 || count != (kind == "mapping" ? mapping_count[source] : sequence_count[source])) {
        return 0
    }
    parent = node_parent_of(target)
    header = node_line[target]
    if (!parent || node_kind[parent] != "mapping" || header < 1 || header in presentation_line_node ||
        header in presentation_deleted_line || header in presentation_reorder_count) {
        return 0
    }
    raw = raw_input_line[header]
    text = substr(raw, presentation_spaces(raw) + 1)
    if (!find_mapping_separator(text, 1) || presentation_has_flow_collection(text)) {
        return 0
    }

    serial = ++presentation_reorder_serial
    previous_end = header
    for (i = 1; i <= count; i++) {
        child = kind == "mapping" ? mapping_child[target, i] : sequence_child[target, i]
        if (node_line[child] <= header || presentation_explicit_entry(node_line[child])) {
            return 0
        }
        presentation_original_start[serial, child] = presentation_attached_start(child, previous_end + 1)
        origin_index[child] = i
        previous_end = presentation_span_end(child)
    }
    target_end = presentation_span_end(target)
    for (i = 1; i <= count; i++) {
        child = kind == "mapping" ? mapping_child[source, i] : sequence_child[source, i]
        origin = (child in node_origin) ? node_origin[child] : 0
        key = kind == "mapping" ? mapping_key[source, i] : ""
        found = (origin in origin_index) ? origin_index[origin] : 0
        if (!found || (kind == "mapping" && mapping_key[target, found] != key) || (origin in seen)) {
            return 0
        }
        seen[origin] = 1
        presentation_reorder_start[header, i] = presentation_original_start[serial, origin]
        if (found < count) {
            presentation_reorder_end[header, i] = presentation_original_start[serial, kind == "mapping" ? mapping_child[target, found + 1] : sequence_child[target, found + 1]] - 1
        } else {
            presentation_reorder_end[header, i] = target_end
        }
    }
    presentation_reorder_count[header] = count
    for (i = header + 1; i <= target_end; i++) {
        presentation_deleted_line[i] = 1
        presentation_reorder_owned_line[i] = header
    }
    return 1
}

function presentation_track_sequence_append(target, source,    parent, header, first, after, raw, indent, i, child, origin, item) {
    if (node_kind[target] != "sequence" || node_kind[source] != "sequence" ||
        sequence_count[target] == 0 || sequence_count[source] <= sequence_count[target]) {
        return 0
    }
    parent = node_parent_of(target)
    header = node_line[target]
    if (parent) {
        # Nested sequences hang off a mapping key line that must still be
        # source-owned; document-root sequences have no header line at all.
        if (node_kind[parent] != "mapping" || header < 1 || header in presentation_line_node ||
            header in presentation_deleted_line || header in presentation_reorder_count) {
            return 0
        }
        raw = raw_input_line[header]
        if (presentation_has_flow_collection(raw)) {
            return 0
        }
    }
    for (i = 1; i <= sequence_count[target]; i++) {
        child = sequence_child[source, i]
        origin = (child in node_origin) ? node_origin[child] : 0
        if (origin != sequence_child[target, i]) {
            return 0
        }
    }
    first = node_line[sequence_child[target, 1]]
    if (first < 1 || (parent && first <= header)) {
        return 0
    }
    raw = raw_input_line[first]
    indent = presentation_indent(sequence_child[target, 1], first)
    if (substr(trim(raw), 1, 1) != "-") {
        return 0
    }
    after = presentation_span_end(target)
    for (i = sequence_count[target] + 1; i <= sequence_count[source]; i++) {
        item = ++presentation_sequence_insert_count[after]
        presentation_sequence_insert_node[after, item] = sequence_child[source, i]
        presentation_sequence_insert_indent[after, item] = indent
    }
    return 1
}

function presentation_track_mapping_append(target, source,    first, after, end, raw, indent, i, child, origin, item, key) {
    if (node_kind[target] != "mapping" || node_kind[source] != "mapping" ||
        mapping_count[target] == 0 || mapping_count[source] <= mapping_count[target]) {
        return 0
    }
    for (i = 1; i <= mapping_count[target]; i++) {
        if (mapping_key[source, i] != mapping_key[target, i] ||
            (((source SUBSEP i) in mapping_merge) != ((target SUBSEP i) in mapping_merge))) {
            return 0
        }
        child = mapping_child[source, i]
        origin = (child in node_origin) ? node_origin[child] : 0
        if (origin != mapping_child[target, i]) {
            return 0
        }
    }
    first = node_line[mapping_child[target, 1]]
    if (first < 1 || presentation_explicit_entry(first) || presentation_explicit_entry(node_line[mapping_child[target, mapping_count[target]]])) {
        return 0
    }
    raw = raw_input_line[first]
    if (presentation_has_flow_collection(raw)) {
        return 0
    }
    indent = presentation_indent(mapping_child[target, 1], first)
    after = 0
    for (i = 1; i <= mapping_count[target]; i++) {
        child = mapping_child[target, i]
        end = node_line[child] > 0 ? presentation_span_end(child) : 0
        if (end > after) after = end
    }
    for (i = mapping_count[target] + 1; i <= mapping_count[source]; i++) {
        item = ++presentation_insert_count[after]
        key = mapping_key[source, i]
        presentation_insert_node[after, item] = mapping_child[source, i]
        presentation_insert_key[after, item] = key
        presentation_insert_indent[after, item] = indent
    }
    return 1
}

function presentation_track_sort(target, sorted,    source, i, position) {
    source = new_node("mapping", 0, "", "", "")
    for (i = 1; i <= mapping_count[target]; i++) {
        position = sorted[i]
        add_mapping(source, mapping_key[target, position], expression_clone_shell(mapping_child[target, position]), 0,
            (target SUBSEP position) in mapping_merge)
    }
    presentation_track_replace(target, source)
}

function presentation_track_replace(target, source,    line, raw, resolved_source, flow_owner) {
    if (!inplace_mode || !presentation_possible) {
        return
    }
    if (expression_detached_copy(target)) {
        expression_forget_origin(target)
        return
    }
    resolved_source = resolve_alias(source)
    flow_owner = presentation_flow_owner(target)
    if (flow_owner) {
        presentation_track_owned_span(flow_owner)
        return
    }
    if (node_kind[target] == "sequence" && node_kind[resolved_source] == "sequence") {
        if (presentation_track_collection_reorder(target, resolved_source, "sequence")) {
            return
        }
        if (presentation_track_sequence_append(target, resolved_source)) {
            return
        }
        presentation_possible = 0
        return
    }
    if (node_kind[target] == "mapping" && node_kind[resolved_source] == "mapping") {
        if (presentation_track_collection_reorder(target, resolved_source, "mapping")) {
            return
        }
        if (presentation_track_mapping_append(target, resolved_source)) {
            return
        }
        presentation_possible = 0
        return
    }
    if ((target in expression_missing_parent) && !expression_placeholder_attached[target]) {
        presentation_track_insert(target)
        return
    }
    line = node_line[target]
    raw = raw_input_line[line]
    if (node_kind[target] == "scalar" && node_kind[resolved_source] == "scalar" &&
        (node_style_of(target) == "literal" || node_style_of(target) == "folded" ||
         line in source_multiline_scalar_end)) {
        presentation_track_owned_span(target)
        return
    }
    if (line < 1 || node_kind[target] != "scalar" || node_kind[resolved_source] != "scalar" ||
        raw ~ /(^|:[[:space:]]*)[|>][+-]?[[:space:]]*(#|$)/ || presentation_has_flow_collection(raw) || raw ~ /:[[:space:]]*[!&]/) {
        presentation_possible = 0
        return
    }
    if (((line in presentation_line_node) && presentation_line_node[line] != target) ||
        presentation_explicit_entry(line) || presentation_continues(target)) {
        presentation_possible = 0
        return
    }
    presentation_line_node[line] = target
}

function presentation_track_insert(target,    parent, key, i, child, first_line, after, end, indent, raw) {
    parent = expression_missing_parent[target]
    key = expression_missing_key[target]
    if (!parent || (parent in expression_missing_parent) || node_kind[parent] != "mapping" || mapping_count[parent] == 0) {
        presentation_possible = 0
        return
    }
    first_line = 0
    after = 0
    for (i = 1; i <= mapping_count[parent]; i++) {
        child = mapping_child[parent, i]
        if (node_line[child] < 1) {
            continue
        }
        if (presentation_explicit_entry(node_line[child])) {
            presentation_possible = 0
            return
        }
        if (!first_line) {
            first_line = node_line[child]
        }
        end = presentation_span_end(child)
        if (end > after) {
            after = end
        }
    }
    if (!first_line || !after) {
        presentation_possible = 0
        return
    }
    raw = raw_input_line[first_line]
    if (presentation_has_flow_collection(raw)) {
        presentation_possible = 0
        return
    }
    indent = presentation_indent(mapping_child[parent, 1], first_line)
    i = ++presentation_insert_count[after]
    presentation_insert_node[after, i] = target
    presentation_insert_key[after, i] = key
    presentation_insert_indent[after, i] = indent
}

function presentation_span_end(target,    is_item, keep_blank, keep_indent, start, start_indent, line, raw, raw_indent, end, text, lookahead, following, following_indent, file, max_line) {
    start = node_line[target]
    is_item = node_kind[node_parent_of(target)] == "sequence"
    start_indent = presentation_indent(target, start)
    file = expression_input_file(target)
    max_line = (combined_files_mode && (file in input_file_end_line)) ? input_file_end_line[file] : NR
    # "|+" and ">+" own the blank lines after their text.
    keep_blank = raw_input_line[start] ~ /[|>][1-9]?[+][1-9]?[[:space:]]*(#.*)?$/
    keep_indent = start_indent
    end = (start in source_multiline_flow_end) ? source_multiline_flow_end[start] : start
    for (line = end + 1; line <= max_line; line++) {
        raw = raw_input_line[line]
        sub(/\r$/, "", raw)
        if (trim(raw) == "") {
            if (keep_blank || length(raw) > start_indent + 1) end = line
            continue
        }
        raw_indent = presentation_spaces(raw)
        text = trim(raw)
        if (keep_blank && raw_indent <= keep_indent) keep_blank = 0
        if (!keep_blank && raw ~ /[|>][1-9]?[+][1-9]?[[:space:]]*(#.*)?$/) {
            keep_blank = 1
            keep_indent = raw_indent
        }
        if (!is_item && node_kind[target] == "sequence" && raw_indent == start_indent) {
            if (text == "-" || text ~ /^-[[:space:]]/) {
                end = line
                continue
            }
            if (text ~ /^#/) {
                lookahead = line + 1
                while (lookahead <= max_line && (trim(raw_input_line[lookahead]) == "" || trim(raw_input_line[lookahead]) ~ /^#/)) {
                    lookahead++
                }
                if (lookahead <= max_line) {
                    following = raw_input_line[lookahead]
                    following_indent = presentation_spaces(following)
                    following = trim(following)
                    if (following_indent == start_indent && (following == "-" || following ~ /^-[[:space:]]/)) {
                        end = line
                        continue
                    }
                }
            }
        }
        if (trim(raw) ~ /^#/ && raw_indent <= start_indent) {
            break
        }
        if (raw_indent <= start_indent || trim(raw) == "---" || trim(raw) == "...") {
            break
        }
        end = line
    }
    return end
}

# Batched deletes pass the previous sibling and whether another sibling shares
# the target's line; otherwise both are found by scanning the container.
function presentation_track_delete(target, located, previous, shares_line,    parent, line, end, raw, indent, text, i, count, sibling, flow_owner, lower) {
    if (!inplace_mode || !presentation_possible) {
        return
    }
    if (expression_detached_copy(target)) {
        expression_forget_origin(target)
        return
    }
    # Deleting from inside a flow collection rewrites that collection. Deleting
    # the outermost one removes its lines, like any other value.
    flow_owner = presentation_flow_owner(target)
    if (flow_owner && flow_owner != target) {
        presentation_track_owned_span(flow_owner)
        return
    }
    parent = node_parent_of(target)
    line = node_line[target]
    if (!parent || line < 1 || line in presentation_line_node) {
        presentation_possible = 0
        return
    }
    raw = raw_input_line[line]
    indent = presentation_spaces(raw)
    text = substr(raw, indent + 1)
    if (!flow_owner && presentation_has_flow_collection(text)) {
        presentation_possible = 0
        return
    }
    if (node_kind[parent] != "mapping" && node_kind[parent] != "sequence") {
        presentation_possible = 0
        return
    }
    if (!located) {
        count = node_kind[parent] == "mapping" ? mapping_count[parent] : sequence_count[parent]
        for (i = 1; i <= count; i++) {
            sibling = node_kind[parent] == "mapping" ? mapping_child[parent, i] : sequence_child[parent, i]
            if (sibling == target) {
                if (i > 1) previous = node_kind[parent] == "mapping" ? mapping_child[parent, i - 1] : sequence_child[parent, i - 1]
            } else if (node_line[sibling] == line) {
                shares_line = 1
            }
        }
    }
    if (shares_line || presentation_indent(target, line) != indent || presentation_explicit_entry(line)) {
        presentation_possible = 0
        return
    }
    lower = (previous ? presentation_span_end(previous) : node_line[parent]) + 1
    end = presentation_span_end(target)
    line = presentation_attached_start(target, lower)
    for (i = line; i <= end; i++) {
        # An addition waiting here may belong to the deleted value.
        if ((i in presentation_insert_count) || (i in presentation_sequence_insert_count)) {
            presentation_possible = 0
            return
        }
        presentation_deleted_line[i] = 1
    }
}

function emit_presented_line(line, node,    raw, indent, text, separator, rest, prefix, leading, comment_at, token, suffix, body, trailing, rendered, content_indent, end, span_text, source_line) {
    raw = raw_input_line[line]
    sub(/\r$/, "", raw)
    indent = presentation_indent(node, line)
    text = substr(raw, indent + 1)
    separator = find_top_level_colon(text, 1)
    if (separator) {
        prefix = substr(raw, 1, indent + separator)
        rest = substr(text, separator + 1)
    } else if (text == "-" || text ~ /^-[[:space:]]/) {
        prefix = substr(raw, 1, indent + 1)
        rest = substr(text, 2)
    } else {
        prefix = substr(raw, 1, indent)
        rest = text
    }
    leading = rest
    sub(/[^ ].*$/, "", leading)
    if (leading == "" && length(rest) < length(text)) leading = " "
    comment_at = presentation_comment_position(rest)
    if (comment_at) {
        token = trim(substr(rest, 1, comment_at - 1))
        body = substr(rest, length(leading) + 1, comment_at - length(leading) - 1)
        trailing = body
        sub(/^.*[^ ]/, "", trailing)
        if (trailing == "") {
            trailing = " "
        }
        suffix = trailing substr(rest, comment_at)
    } else {
        token = trim(rest)
        suffix = ""
    }
    if (node_line_comment_modified[node]) {
        suffix = node_line_comment[node] == "" ? "" : " # " node_line_comment[node]
    }
    end = presentation_line_end[line]
    if (end > line && suffix == "" && token !~ /^([&!][^[:space:]]*[[:space:]]+)*[|>]/) {
        span_text = raw
        for (source_line = line + 1; source_line <= end; source_line++) {
            span_text = span_text "\n" raw_input_line[source_line]
        }
        comment_at = presentation_comment_position(span_text)
        if (comment_at && !index(substr(span_text, comment_at), "\n")) {
            suffix = " " substr(span_text, comment_at)
        }
    }
    if (node_kind[node] == "mapping" || node_kind[node] == "sequence") {
        rendered = yaml_inline_node(node)
        if (rendered == "") {
            presentation_possible = 0
            return
        }
        print prefix leading rendered suffix
        return
    }
    if (yaml_is_block(node)) {
        rendered = yaml_properties(node)
        if (rendered != "") {
            rendered = rendered " "
        }
        print prefix leading rendered yaml_block_indicator(node) suffix
        content_indent = indent + yaml_indent
        if (end > line && trim(raw_input_line[line + 1]) != "") {
            content_indent = presentation_spaces(raw_input_line[line + 1])
        }
        emit_yaml_block_scalar(node, content_indent)
        return
    }
    print prefix leading presentation_scalar_text(node, token) suffix
}

function emit_presented_insert(key, node, indent,    inline, properties) {
    printf "%s%s:", yaml_spaces(indent), yaml_key_text(key)
    inline = yaml_inline_node(node)
    if (inline != "") {
        printf " %s\n", inline
        return
    }
    properties = yaml_properties(node)
    if (properties != "") {
        printf " %s", properties
    }
    printf "\n"
    emit_yaml_collection(node, indent + yaml_indent)
}

function emit_presented_sequence_insert(node, indent,    inline, properties) {
    printf "%s-", yaml_spaces(indent)
    if (yaml_is_block(node)) {
        properties = yaml_properties(node)
        printf " %s%s%s\n", (properties == "" ? "" : properties " "), yaml_block_indicator(node), yaml_line_comment(node)
        emit_yaml_block_scalar(node, indent + yaml_indent)
        return
    }
    inline = yaml_inline_node(node)
    if (inline != "") {
        printf " %s%s\n", inline, yaml_line_comment(node)
        return
    }
    properties = yaml_properties(node)
    if (properties != "") {
        printf " %s", properties
    }
    printf "%s\n", yaml_line_comment(node)
    emit_yaml_collection(node, indent + yaml_indent)
}

function emit_presented_reorder(line,    item, source_line, start, end, replacement_end) {
    for (item = 1; item <= presentation_reorder_count[line]; item++) {
        start = presentation_reorder_start[line, item]
        end = presentation_reorder_end[line, item]
        for (source_line = start; source_line <= end; source_line++) {
            if (source_line in presentation_line_node) {
                emit_presented_line(source_line, presentation_line_node[source_line])
                replacement_end = presentation_line_end[source_line]
                if (replacement_end > source_line) {
                    source_line = replacement_end
                }
            } else {
                print raw_input_line[source_line]
            }
        }
    }
}

function emit_preserved_input(start_line, end_line,    line, i, replacement_end) {
    if (!start_line) {
        start_line = 1
    }
    if (!end_line) {
        end_line = NR
    }
    for (line = start_line; line <= end_line; line++) {
        if (line in presentation_comment_before_count) {
            for (i = 1; i <= presentation_comment_before_count[line]; i++) {
                emit_yaml_comment(presentation_comment_before_value[line, i], presentation_comment_before_indent[line, i])
            }
        }
        if (line in presentation_deleted_line) {
        } else if (line in presentation_line_node) {
            emit_presented_line(line, presentation_line_node[line])
            replacement_end = presentation_line_end[line]
            if (replacement_end > line) {
                line = replacement_end
            }
        } else {
            print raw_input_line[line]
        }
        if (line in presentation_reorder_count) {
            emit_presented_reorder(line)
        }
        if (line in presentation_sequence_insert_count) {
            for (i = 1; i <= presentation_sequence_insert_count[line]; i++) {
                emit_presented_sequence_insert(presentation_sequence_insert_node[line, i], presentation_sequence_insert_indent[line, i])
            }
        }
        if (line in presentation_insert_count) {
            for (i = 1; i <= presentation_insert_count[line]; i++) {
                emit_presented_insert(presentation_insert_key[line, i], presentation_insert_node[line, i], presentation_insert_indent[line, i])
            }
        }
        if (line in presentation_comment_after_count) {
            for (i = 1; i <= presentation_comment_after_count[line]; i++) {
                emit_yaml_comment(presentation_comment_after_value[line, i], presentation_comment_after_indent[line, i])
            }
        }
    }
}

function source_edit_abort(file) {
    source_edit_file_count[file] = 0
    return 0
}

function source_edit_add(kind, start, end,    edit) {
    edit = ++source_edit_count
    source_edit_kind[edit] = kind
    source_edit_start[edit] = start
    source_edit_end[edit] = end
}

function source_edit_compile(start_line, end_line, file,    line, run_start, run_end, replacement_end, i, last_end, comment_replace) {
    if (!presentation_possible) {
        return source_edit_abort(file)
    }
    if (!start_line) {
        start_line = 1
    }
    if (!end_line) {
        end_line = NR
    }
    source_edit_count = 0
    for (line = start_line; line <= end_line; line++) {
        if (line in presentation_line_node) {
            replacement_end = presentation_line_end[line]
            if (!replacement_end) {
                replacement_end = line
            }
            if (line in presentation_reorder_owned_line) {
                for (i = line; i <= replacement_end; i++) {
                    if (presentation_reorder_owned_line[i] != presentation_reorder_owned_line[line]) {
                        presentation_possible = 0
                        return source_edit_abort(file)
                    }
                }
                source_edit_add("nested-replace", line, replacement_end)
                line = replacement_end
                continue
            }
            for (i = line; i <= replacement_end; i++) {
                if ((i != line && i in presentation_line_node) ||
                    i in presentation_deleted_line || i in presentation_reorder_count ||
                    (((i in presentation_sequence_insert_count) || (i in presentation_insert_count)) && i != replacement_end)) {
                    presentation_possible = 0
                    return source_edit_abort(file)
                }
            }
            source_edit_add("replace", line, replacement_end)
            line = replacement_end
            continue
        }
        if (line in presentation_deleted_line) {
            if (line in presentation_reorder_owned_line) {
                continue
            }
            run_start = line
            run_end = line
            while (run_end + 1 <= end_line && (run_end + 1) in presentation_deleted_line &&
                !((run_end + 1) in presentation_reorder_owned_line)) {
                run_end++
            }
            comment_replace = 0
            for (i = run_start; i <= run_end; i++) {
                if ((i in presentation_comment_before_count) || (i in presentation_comment_after_count) ||
                    (i in presentation_sequence_insert_count) || (i in presentation_insert_count)) comment_replace = 1
            }
            source_edit_add(comment_replace ? "replace" : "delete", run_start, run_end)
            line = run_end
            continue
        }
        if (line in presentation_reorder_count) {
            source_edit_add("reorder", line, line)
        }
        if ((line in presentation_sequence_insert_count) || (line in presentation_insert_count)) {
            source_edit_add("insert", line, line)
        }
        if ((line in presentation_comment_before_count) || (line in presentation_comment_after_count)) {
            source_edit_add("insert", line, line)
        }
    }
    last_end = 0
    for (i = 1; i <= source_edit_count; i++) {
        if (source_edit_kind[i] != "insert" && source_edit_start[i] <= last_end) {
            presentation_possible = 0
            return source_edit_abort(file)
        }
        if (source_edit_kind[i] != "insert") {
            last_end = source_edit_end[i]
        }
    }
    source_edit_file_count[file] = source_edit_count
    return source_edit_count
}

