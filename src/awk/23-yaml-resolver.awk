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

