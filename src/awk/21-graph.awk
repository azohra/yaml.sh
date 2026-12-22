function node_parent_of(node) {
    return (node in node_parent) ? node_parent[node] : 0
}

function node_tag_of(node) {
    return (has_any_tag && (node in node_tag)) ? node_tag[node] : ""
}

function node_anchor_of(node) {
    return (has_any_anchor && (node in node_anchor)) ? node_anchor[node] : ""
}

function node_style_of(node) {
    return (has_any_style && (node in node_style)) ? node_style[node] : ""
}

function new_node(kind, source_line, value, value_type, tag,    node) {
    if (max_nodes > 0 && node_count >= max_nodes) {
        fail("node limit exceeded (max " max_nodes ")")
    }
    node = ++node_count
    node_kind[node] = kind
    if (source_line) {
        node_line[node] = source_line
    }
    if (value != "") {
        node_value[node] = value
    }
    if (value_type != "") {
        node_type[node] = value_type
    }
    if (tag != "") {
        node_tag[node] = tag
        has_any_tag = 1
    }
    if (kind == "mapping" || kind == "sequence" || kind == "pending") {
        node_depth[node] = 0
    }
    if (kind == "pending") {
        pending_nodes[++pending_node_count] = node
    }
    if (document_index != file_document_offset) {
        node_document[node] = document_index - file_document_offset
    }
    if (combined_files_mode) {
        node_file_index[node] = current_input_file_index
        node_filename[node] = current_input_filename
    }
    return node
}

function set_document_root(root) {
    document_root[document_index] = root
    root_document[root] = document_index
    document_file_index[document_index] = current_input_file_index
    document_filename[document_index] = current_input_filename
    document_has_content[document_index] = 1
    if (!codec_yaml_embedded) {
        if (!(current_input_file_index in file_first_document) || document_index < file_first_document[current_input_file_index]) {
            file_first_document[current_input_file_index] = document_index
        }
        if (!(current_input_file_index in file_last_document) || document_index > file_last_document[current_input_file_index]) {
            file_last_document[current_input_file_index] = document_index
        }
    }
    parser_record_content(root, 0)
    return root
}

function bind_anchor(name, node,    key, anchor_index) {
    if (name == "") {
        return
    }
    key = document_index SUBSEP name
    anchor_target[key] = node
    node_anchor[node] = name
    has_any_anchor = 1
    anchor_index = ++document_anchor_count[document_index]
    document_anchor_name[document_index, anchor_index] = name
}

function ensure_container(node, kind, source_line) {
    if (node_kind[node] == "pending") {
        node_kind[node] = kind
        delete node_type[node]
        if (has_any_comment && (node in node_line_comment) &&
            (node in node_parent_edge) && substr(node_parent_edge[node], 1, 4) == "key ") {
            node_key_line_comment[node] = node_line_comment[node]
            delete node_line_comment[node]
        }
        return node
    }
    if (node_kind[node] != kind) {
        fail("cannot add " kind " content to " node_kind[node] " node on line " source_line)
    }
    return node
}

function ensure_root(kind, source_line) {
    if (!(document_index in document_root)) {
        return set_document_root(new_node(kind, source_line, "", "", ""))
    }
    return ensure_container(document_root[document_index], kind, source_line)
}

function create_empty_document(source_line) {
    if (document_index in document_root) {
        return document_root[document_index]
    }
    return set_document_root(new_node("scalar", source_line, "", "null", ""))
}

function add_mapping(parent, key, child, source_line, is_merge,    seen_key, entry, depth) {
    ensure_container(parent, "mapping", source_line)
    seen_key = parent SUBSEP key
    if ((seen_key in mapping_direct) || (has_any_merge && (parent in mapping_has_merge) && (seen_key in mapping_merge_seen))) {
        fail("duplicate mapping key " key " on line " source_line)
    }
    entry = ++mapping_count[parent]
    mapping_key[parent, entry] = key
    mapping_child[parent, entry] = child
    if (is_merge) {
        mapping_merge[parent, entry] = 1
        mapping_merge_seen[seen_key] = 1
        has_any_merge = 1
        if (!(parent in mapping_has_merge)) {
            mapping_has_merge[parent] = 1
            merge_mappings[++merge_mapping_count] = parent
        }
    } else {
        mapping_direct[seen_key] = child
    }
    if (need_scalar_parent || node_kind[child] != "scalar") {
        node_parent[child] = parent
    }
    if (need_parent_edge || has_any_comment) {
        node_parent_edge[child] = "key " key
    }
    depth = node_depth[parent] + 1
    if (node_kind[child] != "scalar") {
        node_depth[child] = depth
    }
    if (max_depth > 0 && depth > max_depth) {
        fail("collection depth limit exceeded (max " max_depth ")")
    }
}

function add_sequence(parent, child, source_line,    entry, depth) {
    ensure_container(parent, "sequence", source_line)
    entry = ++sequence_count[parent]
    sequence_child[parent, entry] = child
    if (need_scalar_parent || node_kind[child] != "scalar") {
        node_parent[child] = parent
    }
    if (need_parent_edge) {
        node_parent_edge[child] = "index " (entry - 1)
    }
    depth = node_depth[parent] + 1
    if (node_kind[child] != "scalar") {
        node_depth[child] = depth
    }
    if (max_depth > 0 && depth > max_depth) {
        fail("collection depth limit exceeded (max " max_depth ")")
    }
}

function alias_node(name, source_line,    key, node) {
    key = document_index SUBSEP name
    if (!(key in anchor_target)) {
        fail("undefined or forward alias *" name " on line " source_line)
    }
    node = new_node("alias", source_line, name, "", "")
    alias_target[node] = anchor_target[key]
    alias_nodes[++alias_node_count] = node
    has_any_alias = 1
    return node
}

function parse_scalar_key(value, source_line,    remainder, tag, anchor, node, resolved, first, last, alias_name, alias_key) {
    remainder = parse_properties(strip_inline_comment(trim(value)), source_line)
    tag = parsed_tag
    anchor = parsed_anchor
    first = substr(remainder, 1, 1)
    if (first == "[" || first == "{") {
        fail("collection-valued mapping keys are not supported on line " source_line)
    }
    if (index(remainder, "\n")) {
        fail("implicit mapping keys must fit on one line " source_line)
    }
    if (anchor == "") {
        if (first == "*" && valid_anchor_name(substr(remainder, 2))) {
            if (tag != "") {
                fail("aliases cannot carry a tag or anchor on line " source_line)
            }
            alias_name = substr(remainder, 2)
            alias_key = document_index SUBSEP alias_name
            if (!(alias_key in anchor_target)) {
                fail("undefined or forward alias *" alias_name " on line " source_line)
            }
            resolved = resolve_alias(anchor_target[alias_key])
            if (node_kind[resolved] != "scalar") {
                fail("collection-valued mapping keys are not supported on line " source_line)
            }
            parsed_key_is_merge = 0
            key_alias_node[++key_alias_count] = resolved
            key_alias_name[key_alias_count] = alias_name
            return key_alias_value[key_alias_count] = node_value[resolved]
        }
        last = substr(remainder, length(remainder), 1)
        if ((first == "\"" && last != "\"") || (first == SQ && last != SQ)) {
            fail("trailing content after quoted scalar on line " source_line)
        }
        parsed_key_is_merge = remainder == "<<" && tag == ""
        return (first == "\"" || first == SQ) ? scalar_value(remainder) : remainder
    }
    node = parse_core(remainder, source_line, tag, anchor)
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "scalar") {
        fail("collection-valued mapping keys are not supported on line " source_line)
    }
    parsed_key_is_merge = remainder == "<<" && tag == ""
    return node_value[resolved]
}
