function finalize_nodes(start_pending,    i, node) {
    if (!start_pending) {
        start_pending = 1
    }
    for (i = start_pending; i <= pending_node_count; i++) {
        node = pending_nodes[i]
        if (node_kind[node] == "pending") {
            node_kind[node] = "scalar"
            node_type[node] = node_tag_of(node) == "tag:yaml.org,2002:str" ? "string" : "null"
        }
        delete pending_nodes[i]
    }
    pending_node_count = start_pending - 1
}

function resolve_alias(node,    hops) {
    if (!has_any_alias) {
        return node
    }
    while (node_kind[node] == "alias") {
        if (++hops > node_count) {
            fail("recursive alias chain at node " node)
        }
        node = alias_target[node]
    }
    return node
}

function validate_aliases(start_alias,    i, node, parent) {
    if (!start_alias) {
        start_alias = 1
    }
    for (i = start_alias; i <= alias_node_count; i++) {
        node = alias_nodes[i]
        if (node_kind[node] != "alias") {
            continue
        }
        parent = node_parent_of(node)
        while (parent) {
            if (parent == alias_target[node]) {
                fail("recursive alias *" node_value[node] " on line " ((node in node_line) ? node_line[node] : 0))
            }
            parent = node_parent_of(parent)
        }
    }
}

# An edit can remove an anchor, or move it below an alias that needs it.
function validate_written_aliases(file_filter,    document, i, node) {
    if (!alias_node_count && !key_alias_count) return
    for (document = 0; document <= document_index; document++) {
        if (!(document in document_root) || (file_filter != "" && document_file_index[document] != file_filter)) continue
        split("", written_anchor)
        validate_written_node(document_root[document])
    }
    # Preserved source still spells these keys as aliases.
    for (i = 1; i <= key_alias_count && presentation_possible; i++) {
        node = key_alias_node[i]
        if (!node_parent_of(node) && !(node in root_document) && !(node_line[node] in presentation_deleted_line)) continue
        if (file_filter != "" && expression_input_file(node) != file_filter) continue
        if (!(node in written_node) && (node in written_copy)) node = written_copy[node]
        if (!(node in written_node) || node_value[node] != key_alias_value[i]) {
            fail("this edit changes &" key_alias_name[i] " while the key *" key_alias_name[i] " still uses it; update or delete the key too")
        }
    }
}

function validate_written_node(node,    i, copy) {
    if (node_kind[node] == "alias") {
        # Edits such as += rebuild a collection from copies of its entries. An
        # alias follows its value to an unchanged copy.
        copy = written_copy[alias_target[node]]
        if (!(alias_target[node] in written_node) && copy && (node_anchor_of(copy) == "" || node_anchor_of(copy) == node_value[node]) &&
            json_compact_text(alias_target[node]) == json_compact_text(copy)) {
            node_anchor[copy] = node_value[node]
            if (!(node_value[node] in written_anchor)) written_anchor[node_value[node]] = copy
            alias_target[node] = copy
        }
        # An anchor on a mapping key is outside the graph, and stays in the
        # source for as long as the source is preserved.
        if (presentation_possible && !(alias_target[node] in written_node) && !node_parent_of(alias_target[node]) &&
            !(node_line[alias_target[node]] in presentation_deleted_line)) return
        # A name can be reused, and an alias means the latest anchor above it.
        if (written_anchor[node_value[node]] != alias_target[node]) {
            fail("this edit removes the anchor &" node_value[node] ", or moves it below *" node_value[node] ", which still uses it; update or delete the alias too")
        }
        return
    }
    written_node[node] = 1
    if (has_any_anchor && node_anchor_of(node) != "") written_anchor[node_anchor_of(node)] = node
    if ((node in node_origin) && !(node_origin[node] in written_copy)) written_copy[node_origin[node]] = node
    if (node_kind[node] == "mapping") {
        for (i = 1; i <= mapping_count[node]; i++) {
            validate_written_node(mapping_child[node, i])
            if ((node SUBSEP i) in mapping_merge) validate_merge_source(mapping_child[node, i], node_line[mapping_child[node, i]] + 0)
        }
    } else if (node_kind[node] == "sequence") {
        for (i = 1; i <= sequence_count[node]; i++) validate_written_node(sequence_child[node, i])
    }
}

function validate_merge_source(node, source_line,    resolved, i) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "mapping") {
        return
    }
    if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            if (node_kind[resolve_alias(sequence_child[resolved, i])] != "mapping") {
                fail("merge sequence contains a non-mapping source on line " source_line)
            }
        }
        return
    }
    fail("merge source is not a mapping or sequence of mappings on line " source_line)
}

function validate_merges(start_merge,    m, node, i) {
    if (!start_merge) {
        start_merge = 1
    }
    for (m = start_merge; m <= merge_mapping_count; m++) {
        node = merge_mappings[m]
        if (node_kind[node] != "mapping" || !(node in mapping_has_merge)) {
            continue
        }
        for (i = 1; i <= mapping_count[node]; i++) {
            if ((node SUBSEP i) in mapping_merge) {
                validate_merge_source(mapping_child[node, i], (mapping_child[node, i] in node_line) ? node_line[mapping_child[node, i]] : 0)
            }
        }
    }
}

function mapping_lookup_from_source(source, key, serial,    resolved, i, result) {
    resolved = resolve_alias(source)
    if (node_kind[resolved] == "mapping") {
        return mapping_lookup_internal(resolved, key, serial)
    }
    if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            result = mapping_lookup_from_source(sequence_child[resolved, i], key, serial)
            if (result) {
                return result
            }
        }
    }
    return 0
}

function mapping_lookup_internal(mapping, key, serial,    visit_key, dk, i, result) {
    mapping = resolve_alias(mapping)
    visit_key = serial SUBSEP mapping SUBSEP key
    if (visit_key in lookup_seen) {
        fail("recursive merge while resolving key " key)
    }
    dk = mapping SUBSEP key
    if (dk in mapping_direct) {
        return mapping_direct[dk]
    }
    if (!(mapping in mapping_has_merge)) {
        return 0
    }
    lookup_seen[visit_key] = 1
    for (i = 1; i <= mapping_count[mapping]; i++) {
        if ((mapping SUBSEP i) in mapping_merge) {
            result = mapping_lookup_from_source(mapping_child[mapping, i], key, serial)
            if (result) {
                delete lookup_seen[visit_key]
                return result
            }
        }
    }
    delete lookup_seen[visit_key]
    return 0
}

function mapping_lookup(mapping, key,    dk) {
    mapping = resolve_alias(mapping)
    dk = mapping SUBSEP key
    if (dk in mapping_direct) {
        return mapping_direct[dk]
    }
    if (!(mapping in mapping_has_merge)) {
        return 0
    }
    return mapping_lookup_internal(mapping, key, ++lookup_serial)
}

