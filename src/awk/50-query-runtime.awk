function explain_path(node,    depth, current, parent, edge, i, result, key, path_edge) {
    depth = 0
    current = node
    while (current) {
        if ((current in expression_missing_parent) && !expression_placeholder_attached[current]) {
            parent = expression_missing_parent[current]
            edge = (current in expression_missing_index) ? "index " expression_missing_index[current] : "key " expression_missing_key[current]
        } else if (current in node_parent) {
            parent = node_parent[current]
            edge = node_parent_edge[current]
        } else {
            break
        }
        path_edge[++depth] = edge
        current = parent
    }
    result = ""
    for (i = depth; i >= 1; i--) {
        edge = path_edge[i]
        if (substr(edge, 1, 6) == "index ") {
            result = result "[" substr(edge, 7) "]"
        } else {
            key = substr(edge, 5)
            if (key ~ /^[A-Za-z_][A-Za-z0-9_-]*$/) {
                result = result "." key
            } else {
                result = result "[" json_quote(key) "]"
            }
        }
    }
    return result == "" ? "." : result
}

function explain_record_mutation(kind, path, node,    file) {
    explain_mutation_count++
    file = expression_input_file(node)
    explain_mutation_file[explain_mutation_count] = file
    if (kind == "insert") {
        explain_insertion_count++
    } else if (kind == "delete") {
        explain_deletion_count++
    } else {
        explain_replacement_count++
    }
    if (explain_mode == 2 || explain_mutation_count <= 20) {
        explain_mutation_kind[explain_mutation_count] = kind
        explain_mutation_path[explain_mutation_count] = path
    }
}

function expression_effective_root(node,    current) {
    current = node
    while (current) {
        if ((current in expression_missing_parent) && !expression_placeholder_attached[current]) {
            current = expression_missing_parent[current]
        } else if (current in node_parent) {
            current = node_parent[current]
        } else {
            break
        }
    }
    return current
}

function expression_path(node,    result, depth, current, edge, i, path_edge) {
    result = new_node("sequence", 0, "", "", "")
    depth = 0
    current = expression_placed_node(node)
    while (current in node_parent) {
        path_edge[++depth] = node_parent_edge[current]
        current = expression_placed_node(node_parent[current])
    }
    for (i = depth; i >= 1; i--) {
        edge = path_edge[i]
        if (substr(edge, 1, 6) == "index ") {
            add_sequence(result, expression_scalar(substr(edge, 7), "int"), 0)
        } else {
            add_sequence(result, expression_scalar(substr(edge, 5), "string"), 0)
        }
    }
    return result
}

function expression_root(node,    current) {
    current = expression_placed_node(node)
    while (current in node_parent) current = expression_placed_node(node_parent[current])
    return current
}

function explain_input_target(node) {
    return (expression_effective_root(node) in root_document)
}

function expression_input_file(node,    current) {
    current = expression_effective_root(node)
    return (current in node_file_index) ? node_file_index[current] : input_file_index + 0
}

function expression_mark_changed(node,    file) {
    if (expression_detached_copy(node)) return
    file = expression_input_file(node)
    expression_file_changed[file] = 1
}

# Explain bookkeeping must capture the path before the mutation rewrites the
# node's ancestry, so these helpers own the mutation call itself.
function expression_apply_replace(target, source, was_missing,    input_target, mutation_path) {
    if (explain_mode) {
        input_target = explain_input_target(target)
        mutation_path = explain_path(target)
    }
    expression_replace_node(target, source)
    if (expression_last_replace_changed) {
        expression_mark_changed(target)
        if (explain_mode && input_target) {
            explain_record_mutation(was_missing ? "insert" : "replace", mutation_path, target)
        }
    }
}

function expression_apply_delete(target,    input_target, mutation_path) {
    if (explain_mode) {
        input_target = explain_input_target(target)
        mutation_path = explain_path(target)
    }
    expression_delete_node(target)
    if (expression_last_delete_changed) {
        expression_mark_changed(target)
        if (explain_mode && input_target) {
            explain_record_mutation("delete", mutation_path, target)
        }
    }
}

# Deletes targets last to first. Removing entries one at a time searches and
# shifts the container for each, so when every container's targets arrive in
# document order they are marked first and each container is compacted once.
function expression_apply_deletes(targets, target_count,    i, j, target, parent, parents, parent_count, limit, position, line_uses, line, previous, doomed, child, key, kept) {
    if (target_count > 1) {
        for (i = target_count; i >= 1; i--) {
            target = targets[i]
            parent = (target in node_parent) ? node_parent[target] : 0
            if (!parent || (parent in mapping_has_merge) ||
                ((target in expression_missing_parent) && !expression_placeholder_attached[target])) break
            if (!(parent in limit)) {
                parents[++parent_count] = parent
                limit[parent] = (node_kind[parent] == "mapping" ? mapping_count[parent] : sequence_count[parent]) + 1
                for (j = 1; j < limit[parent]; j++) {
                    child = node_kind[parent] == "mapping" ? mapping_child[parent, j] : sequence_child[parent, j]
                    position[parent, child] = j
                    if (inplace_mode && (child in node_line)) line_uses[parent, node_line[child]]++
                }
            }
            if (!((parent SUBSEP target) in position) || position[parent, target] >= limit[parent]) break
            limit[parent] = position[parent, target]
        }
    } else {
        i = target_count
    }
    if (i > 0) {
        for (i = target_count; i >= 1; i--) expression_apply_delete(targets[i])
        return
    }

    for (i = target_count; i >= 1; i--) {
        target = targets[i]
        parent = node_parent[target]
        if (inplace_mode) {
            j = position[parent, target] - 1
            previous = j < 1 ? 0 : (node_kind[parent] == "mapping" ? mapping_child[parent, j] : sequence_child[parent, j])
            line = (target in node_line) ? node_line[target] : 0
            presentation_track_delete(target, 1, previous, line && line_uses[parent, line] > 1)
            if (line) line_uses[parent, line]--
        }
        doomed[target] = 1
        expression_mark_changed(target)
        # Later siblings are the only entries gone so far, so paths still hold.
        if (explain_mode && explain_input_target(target)) {
            explain_record_mutation("delete", explain_path(target), target)
        }
    }
    for (i = 1; i <= parent_count; i++) {
        parent = parents[i]
        kept = 0
        if (node_kind[parent] == "mapping") {
            for (j = 1; j <= mapping_count[parent]; j++) {
                child = mapping_child[parent, j]
                key = mapping_key[parent, j]
                if (child in doomed) {
                    delete mapping_direct[parent SUBSEP key]
                } else if (++kept != j) {
                    mapping_key[parent, kept] = key
                    mapping_child[parent, kept] = child
                }
            }
            for (j = kept + 1; j <= mapping_count[parent]; j++) {
                delete mapping_key[parent, j]
                delete mapping_child[parent, j]
            }
            mapping_count[parent] = kept
            if (!kept) presentation_track_emptied(parent)
        } else {
            for (j = 1; j <= sequence_count[parent]; j++) {
                child = sequence_child[parent, j]
                if (!(child in doomed) && ++kept != j) {
                    sequence_child[parent, kept] = child
                    node_parent_edge[child] = "index " (kept - 1)
                }
            }
            for (j = kept + 1; j <= sequence_count[parent]; j++) delete sequence_child[parent, j]
            sequence_count[parent] = kept
            if (!kept) presentation_track_emptied(parent)
        }
    }
}

function expression_envsubst(value, options,    result, i, char, closing, name, start, body, suffix, replacement, is_set) {
    result = ""
    i = 1
    while (i <= length(value)) {
        char = substr(value, i, 1)
        if (char != "$") {
            result = result char
            i++
            continue
        }
        if (substr(value, i + 1, 1) == "{") {
            closing = index(substr(value, i + 2), "}")
            if (!closing) {
                result = result char
                i++
                continue
            }
            body = substr(value, i + 2, closing - 1)
            name = ""
            start = 1
            if (substr(body, start, 1) ~ /^[A-Za-z_]$/) {
                while (substr(body, start, 1) ~ /^[A-Za-z0-9_]$/) {
                    name = name substr(body, start, 1)
                    start++
                }
            }
            suffix = substr(body, start)
            is_set = name in ENVIRON
            if (name == "") {
                result = result substr(value, i, closing + 2)
            } else if (substr(suffix, 1, 2) == ":-") {
                replacement = substr(suffix, 3)
                if (!is_set || ENVIRON[name] == "") {
                    result = result replacement
                } else {
                    result = result ENVIRON[name]
                }
            } else if (substr(suffix, 1, 1) == "-") {
                replacement = substr(suffix, 2)
                if (is_set) {
                    result = result ENVIRON[name]
                } else {
                    result = result replacement
                }
            } else if (suffix != "") {
                result = result substr(value, i, closing + 2)
            } else {
                if (index(options, " nu ") && !is_set) {
                    fail("environment variable " name " is not set")
                }
                if (index(options, " ne ") && is_set && ENVIRON[name] == "") {
                    fail("environment variable " name " is empty")
                }
                result = result (is_set ? ENVIRON[name] : "")
            }
            i += closing + 2
            continue
        }
        start = i + 1
        name = ""
        if (substr(value, start, 1) ~ /^[A-Za-z_]$/) {
            while (substr(value, start, 1) ~ /^[A-Za-z0-9_]$/) {
                name = name substr(value, start, 1)
                start++
            }
        }
        if (name == "") {
            result = result char
            i++
        } else {
            if (index(options, " nu ") && !(name in ENVIRON)) {
                fail("environment variable " name " is not set")
            }
            if (index(options, " ne ") && (name in ENVIRON) && ENVIRON[name] == "") {
                fail("environment variable " name " is empty")
            }
            result = result ((name in ENVIRON) ? ENVIRON[name] : "")
            i = start
        }
    }
    return result
}

function expression_sort_strings(arr, count,    width, left, mid, right, i, j, k, tmp) {
    if (count <= 1) {
        return
    }
    for (width = 1; width < count; width *= 2) {
        for (left = 1; left <= count; left += 2 * width) {
            mid = left + width - 1
            if (mid >= count) {
                break
            }
            right = left + 2 * width - 1
            if (right > count) {
                right = count
            }
            i = left
            j = mid + 1
            k = left
            while (i <= mid && j <= right) {
                if ((arr[j] "") < (arr[i] "")) {
                    tmp[k++] = arr[j++]
                } else {
                    tmp[k++] = arr[i++]
                }
            }
            while (i <= mid) {
                tmp[k++] = arr[i++]
            }
            while (j <= right) {
                tmp[k++] = arr[j++]
            }
            for (i = left; i <= right; i++) {
                arr[i] = tmp[i]
            }
        }
    }
}

function expression_sort_nodes(count, keys, idx,    i, resolved, rank, key_val, tmp, width, left, mid, right, a, b, k, ra, rb, less) {
    for (i = 1; i <= count; i++) {
        resolved = resolve_alias(keys[i])
        rank[i] = expression_sort_rank(resolved)
        if (rank[i] == 0) {
            key_val[i] = 0
        } else if (rank[i] == 1) {
            key_val[i] = tolower(node_value[resolved])
        } else if (rank[i] == 2) {
            key_val[i] = expression_numeric(resolved)
        } else if (rank[i] == 3) {
            key_val[i] = node_value[resolved]
        } else {
            key_val[i] = expression_fingerprint(resolved)
        }
        idx[i] = i
    }
    if (count <= 1) {
        return
    }
    for (width = 1; width < count; width *= 2) {
        for (left = 1; left <= count; left += 2 * width) {
            mid = left + width - 1
            if (mid >= count) {
                break
            }
            right = left + 2 * width - 1
            if (right > count) {
                right = count
            }
            a = left
            b = mid + 1
            k = left
            while (a <= mid && b <= right) {
                ra = rank[idx[a]]
                rb = rank[idx[b]]
                if (rb != ra) {
                    less = rb < ra
                } else if (ra == 0) {
                    less = 0
                } else if (ra == 2) {
                    less = (key_val[idx[b]] + 0) < (key_val[idx[a]] + 0)
                } else {
                    less = (key_val[idx[b]] "") < (key_val[idx[a]] "")
                }
                if (less) {
                    tmp[k++] = idx[b++]
                } else {
                    tmp[k++] = idx[a++]
                }
            }
            while (a <= mid) {
                tmp[k++] = idx[a++]
            }
            while (b <= right) {
                tmp[k++] = idx[b++]
            }
            for (i = left; i <= right; i++) {
                idx[i] = tmp[i]
            }
        }
    }
}

# Sorts the mapping where it is, so aliases, merge keys, and comments stay with
# their entries.
function expression_sort_mapping(node,    count, i, position, sorted_key, children, merges, sorted, changed, mutation_path) {
    count = mapping_count[node]
    for (i = 1; i <= count; i++) {
        sorted_key[i] = mapping_key[node, i]
        position[sorted_key[i]] = i
    }
    expression_sort_strings(sorted_key, count)
    for (i = 1; i <= count; i++) {
        sorted[i] = position[sorted_key[i]]
        if (sorted[i] != i) changed = 1
    }
    if (!changed) return
    if (explain_mode && explain_input_target(node)) mutation_path = explain_path(node)
    if (inplace_mode) presentation_track_sort(node, sorted)
    for (i = 1; i <= count; i++) {
        sorted_key[i] = mapping_key[node, i]
        children[i] = mapping_child[node, i]
        if ((node SUBSEP i) in mapping_merge) merges[i] = 1
        delete mapping_merge[node, i]
    }
    for (i = 1; i <= count; i++) {
        mapping_key[node, i] = sorted_key[sorted[i]]
        mapping_child[node, i] = children[sorted[i]]
        if (sorted[i] in merges) mapping_merge[node, i] = 1
    }
    expression_mark_changed(node)
    if (explain_mode && explain_input_target(node)) explain_record_mutation("replace", mutation_path, node)
}

function expression_sort_keys(node, recursive,    i) {
    if (node_kind[node] == "mapping") {
        expression_sort_mapping(node)
        for (i = 1; recursive && i <= mapping_count[node]; i++) expression_sort_keys(mapping_child[node, i], 1)
    } else if (recursive && node_kind[node] == "sequence") {
        for (i = 1; i <= sequence_count[node]; i++) expression_sort_keys(sequence_child[node, i], 1)
    }
}

function expression_distributes(expr,    kind) {
    if (!expr) return 1
    kind = expression_kind[expr]
    if (kind == "identity" || kind == "empty" || kind == "literal" || kind == "variable" ||
        kind == "env" || kind == "strenv" || kind == "to_number" || kind == "envsubst" ||
        kind == "interpolate" || kind == "recursive" ||
        kind == "select" || kind == "compare" || kind == "and" || kind == "or" ||
        kind == "not" || kind == "alternative" || kind == "object" ||
        kind == "length" || kind == "keys" || kind == "kind" || kind == "type" || kind == "has" ||
        kind == "upcase" || kind == "downcase" || kind == "trim" || kind == "to_string" ||
        kind == "contains" || kind == "startswith" || kind == "endswith" || kind == "split" ||
        kind == "join" || kind == "regex_test" || kind == "regex_sub" ||
        kind == "filename" || kind == "fileindex" || kind == "documentindex" ||
        kind == "path" || kind == "parent" || kind == "root" ||
        kind == "first" || kind == "filter" || kind == "pick" || kind == "omit" || kind == "pivot" ||
        kind == "map" || kind == "map_values" || kind == "to_entries" || kind == "from_entries" ||
        kind == "with_entries" || kind == "array_to_map" || kind == "sort" || kind == "unique" ||
        kind == "reverse" || kind == "flatten" || kind == "min" || kind == "max" ||
        kind == "any" || kind == "all" || kind == "any_c" || kind == "all_c" ||
        kind == "min_by" || kind == "max_by" || kind == "sort_by" || kind == "group_by" ||
        kind == "unique_by" || kind == "add" ||
        (substr(kind, 1, 5) == "node_" && kind != "node_property")) {
        return 1
    }
    if (kind == "key" || kind == "index" || kind == "each" || kind == "slice" || kind == "dynamic" ||
        kind == "negate" || kind == "node_property") {
        return expression_distributes(expression_left[expr])
    }
    if (kind == "pipe") {
        return expression_distributes(expression_left[expr]) && expression_distributes(expression_right[expr])
    }
    if (kind == "array" || kind == "arithmetic") {
        return !(eval_all_mode && expr == eval_all_top_expression)
    }
    return 0
}

function expression_eval_single_fast(expr, node,    kind, base, resolved, idx) {
    kind = expression_kind[expr]
    if (kind == "identity") return node
    if (kind == "key" && !expression_optional[expr]) {
        base = expression_eval_single_fast(expression_left[expr], node)
        if (base <= 0) return base
        resolved = resolve_alias(base)
        return node_kind[resolved] == "mapping" ? mapping_lookup(resolved, expression_value[expr]) : 0
    }
    if (kind == "index" && !expression_optional[expr]) {
        base = expression_eval_single_fast(expression_left[expr], node)
        if (base <= 0) return base
        resolved = resolve_alias(base)
        if (node_kind[resolved] != "sequence") return 0
        idx = expression_value[expr] + 0
        if (idx < 0) idx = sequence_count[resolved] + idx
        return (idx >= 0 && idx < sequence_count[resolved]) ? sequence_child[resolved, idx + 1] : 0
    }
    if (kind == "pipe") {
        base = expression_eval_single_fast(expression_left[expr], node)
        if (base <= 0) return -1
        return expression_eval_single_fast(expression_right[expr], base)
    }
    return -1
}

function expression_predicate_matches(expression, node,    kind, fast, lhs, op, stream, result, i) {
    kind = expression_kind[expression]
    if (kind == "key" || kind == "index" || kind == "identity") {
        fast = expression_eval_single_fast(expression, node)
        if (fast >= 0) return fast ? expression_truthy(fast) : 0
    } else if (kind == "compare" && !explain_mode && expression_kind[expression_right[expression]] == "literal") {
        lhs = expression_eval_single_fast(expression_left[expression], node)
        if (lhs > 0) {
            op = expression_value[expression]
            if (!(expression in expression_cached_literal_node)) {
                expression_cached_literal_node[expression] = expression_scalar(expression_value[expression_right[expression]], expression_literal_type[expression_right[expression]])
            }
            return expression_compare(lhs, expression_cached_literal_node[expression], op)
        }
    } else if (kind == "and") {
        return expression_predicate_matches(expression_left[expression], node) && expression_predicate_matches(expression_right[expression], node)
    } else if (kind == "or") {
        return expression_predicate_matches(expression_left[expression], node) || expression_predicate_matches(expression_right[expression], node)
    }
    stream = expression_stream_single(node)
    result = expression_evaluate(expression, stream)
    for (i = 1; i <= expression_stream_count[result]; i++) {
        if (expression_truthy(expression_stream_node[result, i])) {
            return 1
        }
    }
    return 0
}

function expression_pick_or_omit(node, choices, omit_mode,    result, selected, i, j, choice, key, child, collection) {
    if (node_kind[node] != "mapping" && node_kind[node] != "sequence") {
        fail((omit_mode ? "omit" : "pick") " requires a mapping or sequence")
    }
    result = new_node(node_kind[node], 0, "", "", "")
    for (i = 1; i <= sequence_count[choices]; i++) {
        choice = resolve_alias(sequence_child[choices, i])
        if (node_kind[choice] != "scalar") {
            fail((omit_mode ? "omit" : "pick") " choices must be scalar keys or indexes")
        }
        if (node_kind[node] == "mapping") {
            key = node_value[choice]
            child = mapping_lookup(node, key)
            if (child && !(key in selected)) {
                selected[key] = 1
                if (!omit_mode) {
                    add_mapping(result, key, expression_clone_node(child), 0, 0)
                }
            }
        } else if (node_type[choice] == "int") {
            j = expression_numeric(choice)
            if (j >= 0 && j < sequence_count[node]) {
                selected[j] = 1
                if (!omit_mode) {
                    add_sequence(result, expression_clone_node(sequence_child[node, j + 1]), 0)
                }
            }
        }
    }
    if (omit_mode && node_kind[node] == "mapping") {
        collection = mapping_key_set(node)
        for (i = 1; i <= collection_count[collection]; i++) {
            key = collection_key[collection, i]
            if (!(key in selected)) {
                add_mapping(result, key, expression_clone_node(mapping_lookup(node, key)), 0, 0)
            }
        }
    } else if (omit_mode) {
        for (i = 0; i < sequence_count[node]; i++) {
            if (!(i in selected)) {
                add_sequence(result, expression_clone_node(sequence_child[node, i + 1]), 0)
            }
        }
    }
    return result
}

function expression_pivot(node,    result, first, mode, max_count, i, j, child, row, collection, key, seen, existing) {
    if (node_kind[node] != "sequence") {
        fail("pivot requires a sequence")
    }
    if (!sequence_count[node]) {
        return new_node("sequence", 0, "", "", "")
    }
    first = resolve_alias(sequence_child[node, 1])
    mode = node_kind[first]
    if (mode != "sequence" && mode != "mapping") {
        fail("pivot requires a sequence of sequences or mappings")
    }
    for (i = 1; i <= sequence_count[node]; i++) {
        child = resolve_alias(sequence_child[node, i])
        if (node_kind[child] != mode) {
            fail("pivot requires homogeneous collection kinds")
        }
        if (mode == "sequence" && sequence_count[child] > max_count) {
            max_count = sequence_count[child]
        }
    }
    if (mode == "sequence") {
        result = new_node("sequence", 0, "", "", "")
        for (j = 1; j <= max_count; j++) {
            row = new_node("sequence", 0, "", "", "")
            for (i = 1; i <= sequence_count[node]; i++) {
                child = resolve_alias(sequence_child[node, i])
                add_sequence(row, j <= sequence_count[child] ? expression_clone_node(sequence_child[child, j]) : expression_null(), 0)
            }
            add_sequence(result, row, 0)
        }
        return result
    }
    result = new_node("mapping", 0, "", "", "")
    for (i = 1; i <= sequence_count[node]; i++) {
        child = resolve_alias(sequence_child[node, i])
        collection = mapping_key_set(child)
        for (j = 1; j <= collection_count[collection]; j++) {
            key = collection_key[collection, j]
            if (!(key in seen)) {
                seen[key] = 1
                row = new_node("sequence", 0, "", "", "")
                add_mapping(result, key, row, 0, 0)
            }
        }
    }
    for (j = 1; j <= mapping_count[result]; j++) {
        key = mapping_key[result, j]
        row = mapping_child[result, j]
        for (i = 1; i <= sequence_count[node]; i++) {
            child = resolve_alias(sequence_child[node, i])
            existing = mapping_lookup(child, key)
            add_sequence(row, existing ? expression_clone_node(existing) : expression_null(), 0)
        }
    }
    return result
}

function collect_keys_from_source(source, collection,    resolved, i) {
    resolved = resolve_alias(source)
    if (node_kind[resolved] == "mapping") {
        collect_mapping_keys(resolved, collection)
    } else if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            collect_keys_from_source(sequence_child[resolved, i], collection)
        }
    }
}

function mapping_key_set(node,    resolved, collection, i) {
    resolved = resolve_alias(node)
    collection = ++collection_serial
    if (!(resolved in mapping_has_merge)) {
        for (i = 1; i <= mapping_count[resolved]; i++) {
            collection_key[collection, i] = mapping_key[resolved, i]
        }
        collection_count[collection] = mapping_count[resolved] + 0
        return collection
    }
    collect_mapping_keys(resolved, collection)
    return collection
}

function collect_mapping_keys(mapping, collection,    stack_key, seen_key, i, key) {
    mapping = resolve_alias(mapping)
    if (!(mapping in mapping_has_merge)) {
        for (i = 1; i <= mapping_count[mapping]; i++) {
            key = mapping_key[mapping, i]
            seen_key = collection SUBSEP key
            if (!(seen_key in collection_seen)) {
                collection_seen[seen_key] = 1
                collection_key[collection, ++collection_count[collection]] = key
            }
        }
        return
    }
    stack_key = collection SUBSEP mapping
    if (stack_key in collection_stack) {
        fail("recursive merge while collecting mapping keys")
    }
    collection_stack[stack_key] = 1

    for (i = 1; i <= mapping_count[mapping]; i++) {
        if ((mapping SUBSEP i) in mapping_merge) {
            collect_keys_from_source(mapping_child[mapping, i], collection)
        }
    }
    for (i = 1; i <= mapping_count[mapping]; i++) {
        if (!((mapping SUBSEP i) in mapping_merge)) {
            key = mapping_key[mapping, i]
            seen_key = collection SUBSEP key
            if (!(seen_key in collection_seen)) {
                collection_seen[seen_key] = 1
                collection_key[collection, ++collection_count[collection]] = key
            }
        }
    }
    delete collection_stack[stack_key]
}

function expression_stream_new() {
    return ++expression_stream_serial
}

function expression_stream_push(stream, node) {
    expression_stream_node[stream, ++expression_stream_count[stream]] = node
}

function expression_stream_single(node,    stream) {
    stream = expression_stream_new()
    expression_stream_push(stream, node)
    return stream
}

function expression_stream_append(target, source,    i) {
    for (i = 1; i <= expression_stream_count[source]; i++) {
        expression_stream_push(target, expression_stream_node[source, i])
    }
}

function expression_stream_first_or_null(stream) {
    return expression_stream_count[stream] ? expression_stream_node[stream, 1] : expression_null()
}

function expression_require_sequence(node, label,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence") fail(label " requires a sequence")
    return resolved
}

function expression_require_collection(node, label,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence" && node_kind[resolved] != "mapping") fail(label " requires a sequence or mapping")
    return resolved
}

function expression_scalar(value, value_type) {
    return new_node("scalar", 0, value, value_type, "")
}

function expression_boolean(value) {
    if (value) {
        return expression_scalar("true", "bool")
    }
    return expression_scalar("false", "bool")
}

function expression_null() {
    return expression_scalar("", "null")
}

function expression_truthy(node,    resolved, lowered) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "scalar") {
        return 1
    }
    if (node_type[resolved] == "null") {
        return 0
    }
    if (node_type[resolved] == "bool") {
        lowered = tolower(node_value[resolved])
        return lowered != "false"
    }
    return 1
}

function expression_numeric(node,    resolved, value) {
    resolved = resolve_alias(node)
    if (node_type[resolved] == "int") {
        return json_integer(node_value[resolved]) + 0
    }
    value = node_value[resolved]
    gsub(/_/, "", value)
    if (tolower(value) ~ /\.(inf|nan)$/) {
        fail("non-finite numbers cannot be compared")
    }
    return value + 0
}

function expression_nodes_equal(left, right,    left_node, right_node) {
    left_node = resolve_alias(left)
    right_node = resolve_alias(right)
    if (node_kind[left_node] != "scalar" || node_kind[right_node] != "scalar") {
        return 0
    }
    if (node_type[left_node] == "null" || node_type[right_node] == "null") {
        return node_type[left_node] == "null" && node_type[right_node] == "null"
    }
    if ((node_type[left_node] == "int" || node_type[left_node] == "float") &&
        (node_type[right_node] == "int" || node_type[right_node] == "float")) {
        return expression_numeric(left_node) == expression_numeric(right_node)
    }
    if (node_type[left_node] == "bool" && node_type[right_node] == "bool") {
        return tolower(node_value[left_node]) == tolower(node_value[right_node])
    }
    return node_type[left_node] == node_type[right_node] && node_value[left_node] == node_value[right_node]
}

# "*" matches any run of characters and "?" matches one. The pattern is walked
# directly so that every other character stays literal.
function expression_wildcard_match(value, pattern,    v, p, value_length, pattern_length, star, resume, char) {
    value_length = length(value)
    pattern_length = length(pattern)
    v = p = 1
    while (v <= value_length) {
        char = p <= pattern_length ? substr(pattern, p, 1) : ""
        if (char == "*") {
            star = p++
            resume = v
        } else if (char != "" && (char == "?" || char == substr(value, v, 1))) {
            p++
            v++
        } else if (star) {
            p = star + 1
            v = ++resume
        } else {
            return 0
        }
    }
    while (p <= pattern_length && substr(pattern, p, 1) == "*") p++
    return p > pattern_length
}

function expression_compare(left, right, operator,    left_node, right_node, left_value, right_value, equal) {
    equal = expression_nodes_equal(left, right)
    if (!equal && (operator == "==" || operator == "!=")) {
        left_node = resolve_alias(left)
        right_node = resolve_alias(right)
        if (node_kind[left_node] == "scalar" && node_kind[right_node] == "scalar" &&
            node_type[left_node] != "null" && node_type[right_node] == "string" && node_value[right_node] ~ /[*?]/) {
            equal = expression_wildcard_match(node_value[left_node], node_value[right_node])
        }
    }
    if (operator == "==") {
        return equal
    }
    if (operator == "!=") {
        return !equal
    }
    left_node = resolve_alias(left)
    right_node = resolve_alias(right)
    if (node_kind[left_node] != "scalar" || node_kind[right_node] != "scalar") {
        fail("ordering comparisons require scalar values")
    }
    if ((node_type[left_node] == "int" || node_type[left_node] == "float") &&
        (node_type[right_node] == "int" || node_type[right_node] == "float")) {
        left_value = expression_numeric(left_node)
        right_value = expression_numeric(right_node)
    } else if (node_type[left_node] == "string" && node_type[right_node] == "string") {
        left_value = node_value[left_node]
        right_value = node_value[right_node]
    } else {
        fail("ordering comparisons require two numbers or two strings")
    }
    if (operator == ">") {
        return left_value > right_value
    }
    if (operator == ">=") {
        return left_value >= right_value
    }
    if (operator == "<") {
        return left_value < right_value
    }
    return left_value <= right_value
}

function expression_mapping_length(node,    collection) {
    node = resolve_alias(node)
    if (!(node in mapping_has_merge)) {
        return mapping_count[node] + 0
    }
    collection = mapping_key_set(node)
    return collection_count[collection]
}

function expression_kind_name(node,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "mapping") {
        return "map"
    }
    if (node_kind[resolved] == "sequence") {
        return "seq"
    }
    return "scalar"
}

function expression_type_name(node,    resolved, tag) {
    resolved = resolve_alias(node)
    tag = node_tag_of(resolved)
    if (tag != "") {
        if (tag ~ /^tag:yaml.org,2002:/) {
            return "!!" substr(tag, length("tag:yaml.org,2002:") + 1)
        }
        return tag
    }
    if (node_kind[resolved] == "mapping") {
        return "!!map"
    }
    if (node_kind[resolved] == "sequence") {
        return "!!seq"
    }
    if (node_type[resolved] == "string") {
        return "!!str"
    }
    if (node_type[resolved] == "tagged") {
        return "!"
    }
    return "!!" node_type[resolved]
}

function expression_clone_shell(resolved,    clone) {
    clone = new_node(node_kind[resolved], 0, (resolved in node_value ? node_value[resolved] : ""), (resolved in node_type ? node_type[resolved] : ""), node_tag_of(resolved))
    if (inplace_mode || explain_mode || (resolved in node_origin)) {
        node_origin[clone] = (resolved in node_origin) ? node_origin[resolved] : resolved
    }
    if (has_any_style && (resolved in node_style)) {
        node_style[clone] = node_style[resolved]
    }
    if (has_any_comment) {
        if (resolved in node_line_comment) node_line_comment[clone] = node_line_comment[resolved]
        if (resolved in node_head_comment) node_head_comment[clone] = node_head_comment[resolved]
        if (resolved in node_foot_comment) node_foot_comment[clone] = node_foot_comment[resolved]
        if (resolved in node_key_head_comment) node_key_head_comment[clone] = node_key_head_comment[resolved]
        if (resolved in node_key_foot_comment) node_key_foot_comment[clone] = node_key_foot_comment[resolved]
        if (resolved in node_key_line_comment) node_key_line_comment[clone] = node_key_line_comment[resolved]
        if (resolved in node_line_comment_modified) node_line_comment_modified[clone] = 1
    }
    if (document_index != file_document_offset || (resolved in node_document)) {
        delete node_document[clone]
        if (resolved in node_document) node_document[clone] = node_document[resolved]
    }
    if (combined_files_mode) {
        delete node_file_index[clone]
        delete node_filename[clone]
        if (resolved in node_file_index) node_file_index[clone] = node_file_index[resolved]
        if (resolved in node_filename) node_filename[clone] = node_filename[resolved]
    }
    return clone
}

function expression_clone_node(source,    resolved, clone, i, collection, key, child) {
    resolved = resolve_alias(source)
    clone = expression_clone_shell(resolved)
    if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            add_sequence(clone, expression_clone_node(sequence_child[resolved, i]), 0)
        }
    } else if (node_kind[resolved] == "mapping") {
        if (!(resolved in mapping_has_merge)) {
            for (i = 1; i <= mapping_count[resolved]; i++) {
                add_mapping(clone, mapping_key[resolved, i], expression_clone_node(mapping_child[resolved, i]), 0, 0)
            }
        } else {
            collection = mapping_key_set(resolved)
            for (i = 1; i <= collection_count[collection]; i++) {
                key = collection_key[collection, i]
                child = mapping_lookup(resolved, key)
                add_mapping(clone, key, expression_clone_node(child), 0, 0)
            }
        }
    }
    return clone
}

function expression_clear_node(node,    i, key, has_merge) {
    if (node_kind[node] == "mapping") {
        has_merge = (node in mapping_has_merge)
        for (i = 1; i <= mapping_count[node]; i++) {
            key = mapping_key[node, i]
            delete mapping_direct[node SUBSEP key]
            delete mapping_key[node, i]
            delete mapping_child[node, i]
            if (has_merge) {
                delete mapping_merge[node, i]
                delete mapping_merge_seen[node SUBSEP key]
            }
        }
        if (has_merge) delete mapping_has_merge[node]
        mapping_count[node] = 0
    } else if (node_kind[node] == "sequence") {
        for (i = 1; i <= sequence_count[node]; i++) {
            delete sequence_child[node, i]
        }
        sequence_count[node] = 0
    }
    delete alias_target[node]
    if (has_any_anchor) delete node_anchor[node]
}

function expression_missing_item(parent, position,    node) {
    node = expression_null()
    expression_missing_parent[node] = parent
    expression_missing_index[node] = position
    return node
}

function expression_attach_missing(node,    parent, key, position, kind) {
    if (!(node in expression_missing_parent) || expression_placeholder_attached[node]) {
        return
    }
    parent = expression_missing_parent[node]
    key = expression_missing_key[node]
    kind = (node in expression_missing_index) ? "sequence" : "mapping"
    if (node_kind[parent] == "scalar" && node_type[parent] == "null") {
        node_kind[parent] = kind
        delete node_type[parent]
        delete node_value[parent]
        if (has_any_style) delete node_style[parent]
    }
    if (parent in expression_missing_parent) expression_attach_missing(parent)
    if (kind == "sequence") {
        position = expression_missing_index[node]
        if (node_kind[parent] != "sequence") {
            fail("cannot create index " position " below " expression_type_name(parent))
        }
        if (position < 0) {
            fail("index " (position - sequence_count[parent]) " is before the start of a sequence with " (sequence_count[parent] + 0) " items")
        }
        while (sequence_count[parent] + 0 < position) add_sequence(parent, expression_null(), 0)
        if (sequence_count[parent] + 0 > position) fail("index " position " was filled by the same update")
        add_sequence(parent, node, 0)
        expression_placeholder_attached[node] = 1
        return
    }
    if (node_kind[parent] != "mapping") {
        fail("cannot create key " key " below " expression_type_name(parent))
    }
    add_mapping(parent, key, node, 0, 0)
    expression_placeholder_attached[node] = 1
}

function expression_node_state_equal(left, right,    i) {
    if (node_kind[left] != node_kind[right] || node_tag_of(left) != node_tag_of(right) ||
        node_anchor_of(left) != node_anchor_of(right)) {
        return 0
    }
    if (node_kind[left] == "scalar") {
        return node_type[left] == node_type[right] && node_value[left] == node_value[right]
    }
    if (node_kind[left] == "alias") {
        return node_value[left] == node_value[right]
    }
    if (node_kind[left] == "sequence") {
        if (sequence_count[left] != sequence_count[right]) {
            return 0
        }
        for (i = 1; i <= sequence_count[left]; i++) {
            if (!expression_node_state_equal(sequence_child[left, i], sequence_child[right, i])) {
                return 0
            }
        }
    } else if (node_kind[left] == "mapping") {
        if (mapping_count[left] != mapping_count[right]) {
            return 0
        }
        for (i = 1; i <= mapping_count[left]; i++) {
            if (mapping_key[left, i] != mapping_key[right, i] ||
                (((left SUBSEP i) in mapping_merge) != ((right SUBSEP i) in mapping_merge)) ||
                !expression_node_state_equal(mapping_child[left, i], mapping_child[right, i])) {
                return 0
            }
        }
    }
    return 1
}

# "as" binds a value and "ref" binds a place. A bound value needs its own copy
# only when the rest of the query can change what it was taken from.
function expression_bound_value(expression, node,    i, kind) {
    if (expression in expression_by_reference) return node
    if (!(expression in expression_binding_copies)) {
        # The body was parsed between the bound expression and the binding.
        for (i = expression_left[expression] + 1; i < expression; i++) {
            kind = expression_kind[i]
            if (kind == "assign" || kind == "update" || kind == "compound" || kind == "del" || kind == "setpath" ||
                kind == "delpaths" || kind == "explode" || kind == "sort_keys" || kind == "apply_patch" || kind == "merge_patch" || kind == "eval") break
        }
        expression_binding_copies[expression] = i < expression
    }
    if (!expression_binding_copies[expression]) return node
    i = node_count
    node = expression_copy_value(node, i)
    # Let each binding copy up to one whole input beyond the query's node limit.
    i = node_count - i
    if (max_nodes > 0 && (expression_binding_allowance[expression] += i) <= parsed_node_count) max_nodes += i
    return node
}

# Unlike expression_clone_node, keep aliases, anchors, and merge keys, and
# remember the original so that line, key, and path still describe it. Nodes
# numbered above root belong to this copy.
function expression_copy_value(node, root,    copy, i) {
    copy = expression_clone_shell(node)
    expression_copied_from[copy] = node
    has_copied_values = 1
    expression_latest_copy[node] = copy
    if (node_anchor_of(node) != "") node_anchor[copy] = node_anchor[node]
    if (node_kind[node] == "alias") {
        # Anchors come before their aliases, so an anchor inside this value has
        # already been copied. Otherwise the alias keeps its original target.
        alias_target[copy] = alias_target[node]
        if (expression_latest_copy[alias_target[node]] > root) alias_target[copy] = expression_latest_copy[alias_target[node]]
    } else if (node_kind[node] == "sequence") {
        for (i = 1; i <= sequence_count[node]; i++) {
            add_sequence(copy, expression_copy_value(sequence_child[node, i], root), 0)
        }
    } else if (node_kind[node] == "mapping") {
        for (i = 1; i <= mapping_count[node]; i++) {
            add_mapping(copy, mapping_key[node, i], expression_copy_value(mapping_child[node, i], root), 0,
                (node in mapping_has_merge) && ((node SUBSEP i) in mapping_merge))
        }
    }
    return copy
}

function expression_placed_node(node) {
    return !(node in node_parent) && (node in expression_copied_from) ? expression_copied_from[node] : node
}

function expression_source_line(node) {
    if (!(node in node_line) && (node in expression_copied_from)) node = expression_copied_from[node]
    return (node in node_line) ? node_line[node] : 0
}

function expression_detached_copy(node) {
    return has_copied_values && (expression_effective_root(node) in expression_copied_from)
}

# A changed copy no longer stands for the source text it was taken from.
function expression_forget_origin(node) {
    while (node) {
        delete node_origin[node]
        if ((node in expression_missing_parent) && !expression_placeholder_attached[node]) node = expression_missing_parent[node]
        else node = (node in node_parent) ? node_parent[node] : 0
    }
}

function expression_is_within(node, ancestor) {
    while (node && node != ancestor) node = (node in node_parent) ? node_parent[node] : 0
    return node == ancestor
}

# Expanding a value removes its anchors, which aliases elsewhere may still need.
function expression_check_explode(target,    i, alias) {
    for (i = 1; i <= alias_node_count; i++) {
        alias = alias_nodes[i]
        if (node_kind[alias] == "alias" && expression_is_within(alias_target[alias], target) && !expression_is_within(alias, target) &&
            (expression_root(alias) in root_document)) {
            fail("cannot explode the anchor &" node_value[alias] " while an alias outside the selection uses it; explode a value that contains both")
        }
    }
}

function expression_stream_is_documents(stream,    i) {
    for (i = 1; i <= expression_stream_count[stream]; i++) {
        if (!(expression_stream_node[stream, i] in root_document)) return 0
    }
    return 1
}

# Work out every new value before writing any of them, so that no target sees
# another target's update. An empty right side changes nothing.
function expression_assign(kind, expression, input,    targets, sources, target_count, source_count, i, node, values) {
    sources = expression_evaluate(expression_right[expression], input)
    source_count = expression_stream_count[sources]
    if (!source_count) return
    targets = expression_evaluate(expression_left[expression], input)
    target_count = expression_stream_count[targets]
    for (i = 1; i <= target_count; i++) {
        if (kind == "compound") {
            values[i] = expression_arithmetic(expression_stream_node[targets, i], expression_stream_node[sources, source_count], expression_value[expression])
        } else {
            values[i] = expression_stream_node[sources, source_count == target_count ? i : 1]
            if (target_count > 1) values[i] = expression_clone_node(values[i])
        }
    }
    for (i = 1; i <= target_count; i++) {
        node = expression_stream_node[targets, i]
        expression_apply_replace(node, values[i], (node in expression_missing_parent) && !expression_placeholder_attached[node])
    }
}

function expression_replace_node(target, source, already_cloned,    clone, has_parent, saved_parent, has_edge, saved_edge, has_line, saved_line, has_document, saved_document, saved_anchor, i, key, child, clone_has_merge) {
    expression_last_replace_changed = 0
    if (resolve_alias(target) == resolve_alias(source) && !(target in expression_missing_parent)) {
        return target
    }
    if (!(target in expression_missing_parent) && expression_node_state_equal(target, resolve_alias(source))) {
        return target
    }
    clone = already_cloned ? source : expression_clone_node(source)
    presentation_track_replace(target, clone)
    has_parent = target in node_parent
    if (has_parent) saved_parent = node_parent[target]
    has_edge = target in node_parent_edge
    if (has_edge) saved_edge = node_parent_edge[target]
    has_line = target in node_line
    if (has_line) saved_line = node_line[target]
    has_document = target in node_document
    if (has_document) saved_document = node_document[target]
    saved_anchor = has_any_anchor ? node_anchor_of(target) : ""
    expression_clear_node(target)
    node_kind[target] = node_kind[clone]
    if (clone in node_value) node_value[target] = node_value[clone]
    else delete node_value[target]
    if (clone in node_type) node_type[target] = node_type[clone]
    else delete node_type[target]
    if (has_any_tag) {
        if (clone in node_tag) node_tag[target] = node_tag[clone]
        else delete node_tag[target]
    }
    # The anchor belongs to the place, so aliases follow it to the new value.
    if (saved_anchor != "" && node_kind[target] != "alias") node_anchor[target] = saved_anchor
    if (has_any_style && (node_style_of(target) == "literal" || node_style_of(target) == "folded") &&
        (node_kind[target] != "scalar" || node_type[target] != "string" || node_value[target] ~ /^[[:space:]]|^$/)) {
        delete node_style[target]
    }
    if (has_line) node_line[target] = saved_line
    if (has_document) node_document[target] = saved_document
    if (has_parent) node_parent[target] = saved_parent
    if (has_edge) node_parent_edge[target] = saved_edge
    if (node_kind[clone] == "sequence") {
        for (i = 1; i <= sequence_count[clone]; i++) {
            child = sequence_child[clone, i]
            add_sequence(target, child, 0)
        }
    } else if (node_kind[clone] == "mapping") {
        clone_has_merge = (clone in mapping_has_merge)
        for (i = 1; i <= mapping_count[clone]; i++) {
            key = mapping_key[clone, i]
            child = mapping_child[clone, i]
            add_mapping(target, key, child, 0, clone_has_merge && ((clone SUBSEP i) in mapping_merge))
        }
    }
    expression_attach_missing(target)
    expression_last_replace_changed = 1
    return target
}

function expression_delete_node(target,    parent, i, j, key, child, has_merge, still_has_merge) {
    expression_last_delete_changed = 0
    if (target in expression_missing_parent && !expression_placeholder_attached[target]) {
        return
    }
    if (inplace_mode) {
        presentation_track_delete(target)
    }
    parent = (target in node_parent) ? node_parent[target] : 0
    if (!parent) {
        expression_clear_node(target)
        node_kind[target] = "scalar"
        node_value[target] = ""
        node_type[target] = "null"
        if (has_any_tag) delete node_tag[target]
        expression_last_delete_changed = 1
        return
    }
    if (node_kind[parent] == "mapping") {
        has_merge = (parent in mapping_has_merge)
        for (i = 1; i <= mapping_count[parent]; i++) {
            if (mapping_child[parent, i] != target) {
                continue
            }
            key = mapping_key[parent, i]
            delete mapping_direct[parent SUBSEP key]
            if (has_merge) delete mapping_merge_seen[parent SUBSEP key]
            for (j = i; j < mapping_count[parent]; j++) {
                mapping_key[parent, j] = mapping_key[parent, j + 1]
                mapping_child[parent, j] = mapping_child[parent, j + 1]
                if (has_merge) {
                    if ((parent SUBSEP (j + 1)) in mapping_merge) {
                        mapping_merge[parent, j] = 1
                    } else {
                        delete mapping_merge[parent, j]
                    }
                }
                child = mapping_child[parent, j]
                node_parent_edge[child] = "key " mapping_key[parent, j]
            }
            delete mapping_key[parent, mapping_count[parent]]
            delete mapping_child[parent, mapping_count[parent]]
            if (has_merge) delete mapping_merge[parent, mapping_count[parent]]
            mapping_count[parent]--
            if (has_merge) {
                still_has_merge = 0
                for (j = 1; j <= mapping_count[parent]; j++) {
                    if ((parent SUBSEP j) in mapping_merge) {
                        still_has_merge = 1
                        break
                    }
                }
                if (!still_has_merge) delete mapping_has_merge[parent]
            }
            if (!mapping_count[parent]) presentation_track_emptied(parent)
            expression_last_delete_changed = 1
            return
        }
    } else if (node_kind[parent] == "sequence") {
        for (i = 1; i <= sequence_count[parent]; i++) {
            if (sequence_child[parent, i] != target) {
                continue
            }
            for (j = i; j < sequence_count[parent]; j++) {
                sequence_child[parent, j] = sequence_child[parent, j + 1]
                child = sequence_child[parent, j]
                node_parent_edge[child] = "index " (j - 1)
            }
            delete sequence_child[parent, sequence_count[parent]]
            sequence_count[parent]--
            if (!sequence_count[parent]) presentation_track_emptied(parent)
            expression_last_delete_changed = 1
            return
        }
    }
}

function expression_prepare_path_container(node, kind) {
    node = resolve_alias(node)
    if (node_kind[node] == kind) {
        return node
    }
    if (node_kind[node] != "scalar" || node_type[node] != "null") {
        fail("cannot traverse " expression_type_name(node) " as a " kind)
    }
    expression_clear_node(node)
    node_kind[node] = kind
    node_value[node] = ""
    node_type[node] = ""
    if (has_any_tag) delete node_tag[node]
    return node
}

function expression_follow_path(root, path_node, create,    path, current, segment, child, key, path_index, i) {
    expression_path_was_missing = 0
    path = resolve_alias(path_node)
    if (node_kind[path] != "sequence") {
        fail("path must be an array")
    }
    current = root
    for (i = 1; i <= sequence_count[path]; i++) {
        segment = resolve_alias(sequence_child[path, i])
        current = resolve_alias(current)
        if (node_kind[segment] != "scalar" || (node_type[segment] != "string" && node_type[segment] != "int")) {
            fail("path components must be strings or integers")
        }
        if (node_type[segment] == "string") {
            key = node_value[segment]
            if (node_kind[current] != "mapping") {
                if (!create) {
                    return 0
                }
                current = expression_prepare_path_container(current, "mapping")
            }
            child = mapping_lookup(current, key)
            if (!child) {
                if (!create) {
                    return 0
                }
                child = expression_null()
                add_mapping(current, key, child, 0, 0)
                expression_path_was_missing = 1
            }
        } else {
            path_index = expression_numeric(segment)
            if (path_index < 0) {
                fail("path indexes must be non-negative")
            }
            if (node_kind[current] != "sequence") {
                if (!create) {
                    return 0
                }
                current = expression_prepare_path_container(current, "sequence")
            }
            if (path_index >= sequence_count[current]) {
                if (!create) {
                    return 0
                }
                while (sequence_count[current] <= path_index) {
                    add_sequence(current, expression_null(), 0)
                }
                expression_path_was_missing = 1
            }
            child = sequence_child[current, path_index + 1]
        }
        current = child
    }
    return current
}

function expression_node_property_value(node, property,    value) {
    if (property == "style") {
        value = node_style_of(node)
        return value == "plain" ? "" : value
    }
    if (property == "line_comment") {
        return (has_any_comment && (node in node_line_comment)) ? node_line_comment[node] : ""
    }
    if (property == "head_comment") return (has_any_comment && (node in node_head_comment)) ? node_head_comment[node] : ""
    if (property == "foot_comment") return (has_any_comment && (node in node_foot_comment)) ? node_foot_comment[node] : ""
    if (property == "tag") {
        return expression_type_name(node)
    }
    if (property == "anchor") {
        return node_anchor_of(node)
    }
    return node_kind[node] == "alias" ? node_value[node] : ""
}

function expression_normalize_tag(value) {
    if (value == "") {
        return ""
    }
    if (substr(value, 1, 2) == "!!") {
        return "tag:yaml.org,2002:" substr(value, 3)
    }
    if (substr(value, 1, 2) == "!<" && substr(value, length(value), 1) == ">") {
        return substr(value, 3, length(value) - 3)
    }
    if (substr(value, 1, 1) == "!" || value ~ /^tag:/) {
        return value
    }
    fail("tag must be empty, a YAML tag such as !!str, or an absolute tag URI")
}

function expression_node_document(node,    current) {
    current = expression_root(node)
    return (current in root_document) ? root_document[current] : -1
}

function expression_anchor_references(node,    candidate, count) {
    count = 0
    for (candidate = 1; candidate <= node_count; candidate++) {
        if (node_kind[candidate] == "alias" && alias_target[candidate] == node) {
            count++
        }
    }
    return count
}

function expression_refresh_anchor_target(document, name,    candidate, best) {
    if (name == "") {
        return
    }
    delete anchor_target[document SUBSEP name]
    best = 0
    for (candidate = 1; candidate <= node_count; candidate++) {
        if (node_anchor_of(candidate) == name && expression_node_document(candidate) == document && candidate > best) {
            best = candidate
        }
    }
    if (best) {
        anchor_target[document SUBSEP name] = best
    }
}

function expression_set_anchor(node, value,    candidate, document, old_value) {
    if (node_kind[node] == "alias") {
        fail("anchor cannot be set on an alias")
    }
    if (value != "" && !valid_anchor_name(value)) {
        fail("invalid anchor name: " value)
    }
    if (value == "" && expression_anchor_references(node)) {
        fail("cannot remove an anchor while aliases still reference it")
    }
    document = expression_node_document(node)
    if (has_any_anchor && value != "") {
        for (candidate = 1; candidate <= node_count; candidate++) {
            if (candidate != node && node_anchor_of(candidate) == value &&
                expression_node_document(candidate) == document) {
                fail("duplicate anchor name: " value)
            }
        }
    }
    old_value = node_anchor_of(node)
    if (value == "") {
        delete node_anchor[node]
    } else {
        node_anchor[node] = value
        has_any_anchor = 1
    }
    if (old_value != value) {
        for (candidate = 1; candidate <= node_count; candidate++) {
            if (node_kind[candidate] == "alias" && alias_target[candidate] == node) {
                node_value[candidate] = value
            }
        }
        expression_refresh_anchor_target(document, old_value)
        expression_refresh_anchor_target(document, value)
    }
}

function expression_set_alias(node, value,    document, target, parent) {
    if (value == "") {
        fail("alias must name an anchor")
    }
    if (!valid_anchor_name(value)) {
        fail("invalid alias name: " value)
    }
    if (expression_anchor_references(node)) {
        fail("cannot replace an anchor while aliases still reference it")
    }
    document = expression_node_document(node)
    target = anchor_target[document SUBSEP value]
    if (!target) {
        fail("unknown anchor for alias: " value)
    }
    if (target >= node) {
        fail("forward alias is not supported: " value)
    }
    parent = node_parent_of(node)
    while (parent) {
        if (parent == target) {
            fail("recursive alias: " value)
        }
        parent = node_parent_of(parent)
    }
    expression_clear_node(node)
    node_kind[node] = "alias"
    node_value[node] = value
    node_type[node] = ""
    if (has_any_tag) delete node_tag[node]
    if (has_any_style) delete node_style[node]
    alias_target[node] = target
    has_any_alias = 1
}

function expression_set_node_property(node, property, value_node,    resolved, value, old_value, new_value, tag) {
    expression_last_property_changed = 0
    resolved = resolve_alias(value_node)
    if (node_kind[resolved] != "scalar" || node_type[resolved] != "string") {
        fail(property " must be set to a string")
    }
    value = node_value[resolved]
    if (node_key_reference[node] && (property == "line_comment" || property == "head_comment" || property == "foot_comment")) {
        node = node_origin[node]
        old_value = property == "line_comment" ? node_key_line_comment[node] : (property == "head_comment" ? node_key_head_comment[node] : node_key_foot_comment[node])
        if (value == old_value) return
        has_any_comment = 1
        if (property == "line_comment") {
            node_key_line_comment[node] = value
        } else if (property == "head_comment") {
            node_key_head_comment[node] = value
        } else {
            node_key_foot_comment[node] = value
        }
        if (inplace_mode && !presentation_track_comment(node, property, 1, value)) presentation_possible = 0
        expression_last_property_changed = 1
        return
    }
    old_value = expression_node_property_value(node, property)
    new_value = property == "style" && value == "plain" ? "" : value
    if (new_value == old_value) {
        return
    }
    if (property == "style") {
        if (node_kind[node] == "scalar") {
            if (value != "" && value != "plain" && value != "single" && value != "double" &&
                value != "literal" && value != "folded") {
                fail("scalar style must be plain, single, double, literal, or folded")
            }
            if (value == "plain" && node_type[node] == "string" && !presentation_plain_safe(node_value[node])) {
                fail("value cannot be represented safely in plain style")
            }
            if ((value == "literal" || value == "folded") && node_type[node] != "string") {
                fail(value " style requires a string scalar")
            }
            if (value == "") {
                delete node_style[node]
            } else {
                node_style[node] = value
                has_any_style = 1
            }
        } else if (node_kind[node] == "mapping" || node_kind[node] == "sequence") {
            if (value != "" && value != "flow") {
                fail("collection style must be flow or empty")
            }
            if (value == "") {
                delete node_style[node]
            } else {
                node_style[node] = value
                has_any_style = 1
            }
        } else {
            fail("style cannot be set on an alias")
        }
    } else if (property == "line_comment") {
        node_line_comment[node] = value
        node_line_comment_modified[node] = 1
        has_any_comment = 1
    } else if (property == "head_comment") {
        node_head_comment[node] = value
        has_any_comment = 1
    } else if (property == "foot_comment") {
        node_foot_comment[node] = value
        has_any_comment = 1
    } else if (property == "tag") {
        if (node_kind[node] == "alias") {
            fail("tag cannot be set on an alias")
        }
        tag = expression_normalize_tag(value)
        if (tag == "") delete node_tag[node]
        else { node_tag[node] = tag; has_any_tag = 1 }
        if (node_kind[node] == "scalar") {
            node_type[node] = scalar_type(node_value[node], tag, node_value[node])
        }
    } else if (property == "anchor") {
        expression_set_anchor(node, value)
    } else if (property == "alias") {
        expression_set_alias(node, value)
    }
    if (inplace_mode) {
        if (presentation_flow_owner(node) &&
            !(property == "style" && (node_kind[node] == "mapping" || node_kind[node] == "sequence") && old_value != "flow")) {
            presentation_track_replace(node, node)
        } else if ((property == "style" || property == "line_comment") && node_kind[node] == "scalar" &&
            node_style_of(node) != "literal" && node_style_of(node) != "folded") {
            presentation_track_replace(node, node)
        } else if (property == "line_comment" && node_kind[node] == "scalar" &&
            (node_style_of(node) == "literal" || node_style_of(node) == "folded")) {
            presentation_track_owned_span(node)
        } else if (property == "head_comment" || property == "foot_comment") {
            if (!presentation_track_comment(node, property, 0, value)) presentation_possible = 0
        } else {
            presentation_possible = 0
        }
    }
    expression_last_property_changed = 1
}

function expression_collect_recursive_all(node, stream,    seen) {
    expression_collect_recursive(node, stream, seen)
}

function expression_collect_recursive(node, stream, seen,    resolved, i, collection, key) {
    resolved = resolve_alias(node)
    if (resolved in seen) {
        return
    }
    seen[resolved] = 1
    expression_stream_push(stream, resolved)
    if (node_kind[resolved] == "sequence") {
        for (i = 1; i <= sequence_count[resolved]; i++) {
            expression_collect_recursive(sequence_child[resolved, i], stream, seen)
        }
    } else if (node_kind[resolved] == "mapping") {
        if (!(resolved in mapping_has_merge)) {
            for (i = 1; i <= mapping_count[resolved]; i++) {
                expression_collect_recursive(mapping_child[resolved, i], stream, seen)
            }
        } else {
            collection = mapping_key_set(resolved)
            for (i = 1; i <= collection_count[collection]; i++) {
                key = collection_key[collection, i]
                expression_collect_recursive(mapping_lookup(resolved, key), stream, seen)
            }
        }
    }
}

function expression_arithmetic_number(value, value_type,    rendered) {
    rendered = sprintf("%.15g", value)
    if (value_type == "float" && rendered !~ /[.eE]/) {
        rendered = rendered ".0"
    }
    return expression_scalar(rendered, value_type)
}

function expression_deep_merge(left, right, flags,    left_node, right_node, result, i, child, existing, merged, only_existing, only_new, append_arrays, deep_arrays) {
    left_node = resolve_alias(left)
    right_node = resolve_alias(right)
    only_existing = index(flags, "?") > 0
    only_new = index(flags, "n") > 0
    append_arrays = index(flags, "+") > 0
    deep_arrays = index(flags, "d") > 0
    if (node_kind[left_node] == "sequence" && node_kind[right_node] == "sequence") {
        result = expression_clone_node(left_node)
        if (append_arrays) {
            if (only_new) {
                return result
            }
            for (i = 1; i <= sequence_count[right_node]; i++) {
                add_sequence(result, expression_clone_node(sequence_child[right_node, i]), 0)
            }
            return result
        }
        if (deep_arrays) {
            for (i = 1; i <= sequence_count[right_node]; i++) {
                child = sequence_child[right_node, i]
                if (i <= sequence_count[result]) {
                    existing = sequence_child[result, i]
                    if (only_new &&
                        !((node_kind[resolve_alias(existing)] == "mapping" && node_kind[resolve_alias(child)] == "mapping") ||
                          (node_kind[resolve_alias(existing)] == "sequence" && node_kind[resolve_alias(child)] == "sequence"))) {
                        continue
                    }
                    merged = expression_deep_merge(existing, child, flags)
                    expression_replace_node(existing, merged, 1)
                } else if (!only_existing) {
                    add_sequence(result, expression_clone_node(child), 0)
                }
            }
            return result
        }
        return only_new ? result : expression_clone_node(right_node)
    }
    if (node_kind[left_node] != "mapping" || node_kind[right_node] != "mapping") {
        return only_new ? expression_clone_node(left_node) : expression_clone_node(right_node)
    }
    result = expression_clone_node(left_node)
    expression_merge_entries(result, right_node, flags, 0)
    return result
}

# Merge the entries of source into target. The caller owns target: nothing else
# can reach it. When it owns source too, entries move across instead of being cloned.
function expression_merge_entries(target, source, flags, owns_source,    collection, count, merge_free, i, key, child, existing, existing_kind, child_kind, only_new, merge_arrays) {
    only_new = index(flags, "n") > 0
    merge_arrays = index(flags, "d") > 0 || (index(flags, "+") > 0 && !only_new)
    merge_free = !(source in mapping_has_merge)
    if (merge_free) {
        count = mapping_count[source]
    } else {
        collection = mapping_key_set(source)
        count = collection_count[collection]
    }
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[source, i] : collection_key[collection, i]
        child = merge_free ? mapping_child[source, i] : mapping_lookup(source, key)
        existing = mapping_lookup(target, key)
        if (!existing) {
            if (index(flags, "?") == 0) {
                add_mapping(target, key, owns_source ? child : expression_clone_node(child), 0, 0)
            }
            continue
        }
        existing_kind = node_kind[resolve_alias(existing)]
        child_kind = node_kind[resolve_alias(child)]
        if (existing_kind == "mapping" && child_kind == "mapping" && !inplace_mode) {
            expression_merge_entries(existing, resolve_alias(child), flags, owns_source)
        } else if (existing_kind == "mapping" && child_kind == "mapping") {
            # Source edits learn about a nested change from the replacement.
            expression_replace_node(existing, expression_deep_merge(existing, child, flags), 1)
        } else if (merge_arrays && existing_kind == "sequence" && child_kind == "sequence") {
            expression_replace_node(existing, expression_deep_merge(existing, child, flags), 1)
        } else if (!only_new) {
            expression_replace_node(existing, child, owns_source)
        }
    }
}

# Add the items or entries of source to target, under the same ownership rules.
function expression_add_entries(target, source, owns_source,    collection, count, merge_free, i, key, child, existing) {
    if (node_kind[source] == "sequence") {
        count = sequence_count[source]
        for (i = 1; i <= count; i++) {
            child = sequence_child[source, i]
            add_sequence(target, owns_source ? child : expression_clone_node(child), 0)
        }
        return
    }
    merge_free = !(source in mapping_has_merge)
    if (merge_free) {
        count = mapping_count[source]
    } else {
        collection = mapping_key_set(source)
        count = collection_count[collection]
    }
    for (i = 1; i <= count; i++) {
        key = merge_free ? mapping_key[source, i] : collection_key[collection, i]
        child = merge_free ? mapping_child[source, i] : mapping_lookup(source, key)
        existing = mapping_lookup(target, key)
        if (existing) {
            expression_replace_node(existing, child, owns_source)
        } else {
            add_mapping(target, key, owns_source ? child : expression_clone_node(child), 0, 0)
        }
    }
}

# Run one reducer step. A body such as ". + [$x]" or ". * {...}" rebuilds the whole
# accumulator, so once an earlier step has produced a private one, extend it in place.
function expression_reduce_step(body, accumulator,    operator, single, right_stream, right, kind, result, was_owned, i) {
    was_owned = expression_accumulator_owned
    single = expression_stream_single(accumulator)
    operator = expression_kind[body] == "arithmetic" ? substr(expression_value[body], 1, 1) : ""
    if ((operator != "+" && operator != "*") || expression_kind[expression_left[body]] != "identity") {
        result = expression_stream_first_or_null(expression_evaluate(body, single))
        expression_accumulator_owned = 0
        return result
    }
    right_stream = expression_evaluate(expression_right[body], single)
    # A nested reducer on the right side leaves its own answer behind.
    expression_accumulator_owned = 0
    if (expression_stream_count[right_stream] != 1) {
        result = 0
        for (i = 1; i <= expression_stream_count[right_stream]; i++) {
            right = expression_arithmetic(accumulator, expression_stream_node[right_stream, i], expression_value[body])
            if (i == 1) result = right
        }
        return result ? result : expression_null()
    }
    right = resolve_alias(expression_stream_node[right_stream, 1])
    accumulator = resolve_alias(accumulator)
    kind = node_kind[accumulator]
    if (node_kind[right] != kind || !(kind == "mapping" || (kind == "sequence" && operator == "+"))) {
        return expression_arithmetic(accumulator, right, expression_value[body])
    }
    if (was_owned) {
        # Array and object constructors already return nodes nothing else holds.
        if (expression_kind[expression_right[body]] != "array" && expression_kind[expression_right[body]] != "object") {
            right = expression_clone_node(right)
        }
        if (operator == "+") expression_add_entries(accumulator, right, 1)
        else expression_merge_entries(accumulator, right, substr(expression_value[body], 2), 1)
        result = accumulator
    } else {
        result = expression_arithmetic(accumulator, right, expression_value[body])
    }
    expression_accumulator_owned = 1
    return result
}

function expression_arithmetic(left, right, operator,    left_node, right_node, left_type, right_type, result_type, value, result) {
    left_node = resolve_alias(left)
    right_node = resolve_alias(right)
    left_type = node_kind[left_node] == "scalar" ? node_type[left_node] : ""
    right_type = node_kind[right_node] == "scalar" ? node_type[right_node] : ""

    if (operator == "+" && left_type == "null") {
        return expression_clone_node(right_node)
    }
    if (operator == "+" && right_type == "null") {
        return expression_clone_node(left_node)
    }
    if ((left_type == "int" || left_type == "float") && (right_type == "int" || right_type == "float")) {
        if (operator == "/" && expression_numeric(right_node) == 0) {
            fail("division by zero")
        }
        if (operator == "%" && expression_numeric(right_node) == 0) {
            fail("modulo by zero")
        }
        if (operator == "+") {
            value = expression_numeric(left_node) + expression_numeric(right_node)
        } else if (operator == "-") {
            value = expression_numeric(left_node) - expression_numeric(right_node)
        } else if (operator == "*") {
            value = expression_numeric(left_node) * expression_numeric(right_node)
        } else if (operator == "/") {
            value = expression_numeric(left_node) / expression_numeric(right_node)
        } else {
            value = expression_numeric(left_node) % expression_numeric(right_node)
        }
        result_type = (operator == "/" || left_type == "float" || right_type == "float") ? "float" : "int"
        return expression_arithmetic_number(value, result_type)
    }
    if (operator == "+" && left_type == "string" && right_type == "string") {
        return expression_scalar(node_value[left_node] node_value[right_node], "string")
    }
    if (operator == "+" && node_kind[left_node] == "sequence" && node_kind[right_node] == "sequence") {
        result = new_node("sequence", 0, "", "", "")
        expression_add_entries(result, left_node, 0)
        expression_add_entries(result, right_node, 0)
        return result
    }
    if (operator == "+" && node_kind[left_node] == "mapping" && node_kind[right_node] == "mapping") {
        result = expression_clone_node(left_node)
        expression_add_entries(result, right_node, 0)
        return result
    }
    if (substr(operator, 1, 1) == "*" &&
        ((node_kind[left_node] == "mapping" && node_kind[right_node] == "mapping") ||
         (node_kind[left_node] == "sequence" && node_kind[right_node] == "sequence"))) {
        return expression_deep_merge(left_node, right_node, substr(operator, 2))
    }
    fail("operator " operator " does not support " expression_type_name(left_node) " and " expression_type_name(right_node))
}

function expression_fingerprint(node,    resolved, result, i, count, collection, key, child, value, type_name, sorted_key, num_text) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        type_name = node_type[resolved]
        if (type_name == "null") {
            return "s4:null0:"
        }
        if (type_name == "bool") {
            value = tolower(node_value[resolved])
            return "s4:bool" length(value) ":" value
        }
        if (type_name == "int" || type_name == "float") {
            value = node_value[resolved]
            if (tolower(value) ~ /\.(inf|nan)$/) {
                num_text = tolower(value)
                if (num_text == "+.inf") num_text = ".inf"
                if (num_text == "+.nan" || num_text == "-.nan") num_text = ".nan"
            } else {
                num_text = sprintf("%.15g", expression_numeric(resolved) + 0)
                if (num_text == "-0") num_text = "0"
            }
            return "s3:num" length(num_text) ":" num_text
        }
        value = node_value[resolved]
        return "s" length(type_name) ":" type_name length(value) ":" value
    }
    if (node_kind[resolved] == "sequence") {
        result = "q" sequence_count[resolved] ":"
        for (i = 1; i <= sequence_count[resolved]; i++) {
            value = expression_fingerprint(sequence_child[resolved, i])
            result = result length(value) ":" value
        }
        return result
    }
    if (!(resolved in mapping_has_merge)) {
        count = mapping_count[resolved]
        for (i = 1; i <= count; i++) {
            sorted_key[i] = mapping_key[resolved, i]
        }
    } else {
        collection = mapping_key_set(resolved)
        count = collection_count[collection]
        for (i = 1; i <= count; i++) {
            sorted_key[i] = collection_key[collection, i]
        }
    }
    expression_sort_strings(sorted_key, count)
    result = "m" count ":"
    for (i = 1; i <= count; i++) {
        key = sorted_key[i]
        child = mapping_lookup(resolved, key)
        value = expression_fingerprint(child)
        result = result length(key) ":" key length(value) ":" value
    }
    return result
}

function expression_sort_rank(node) {
    if (node_type[node] == "null") {
        return 0
    }
    if (node_type[node] == "bool") {
        return 1
    }
    if (node_type[node] == "int" || node_type[node] == "float") {
        return 2
    }
    if (node_kind[node] == "scalar") {
        return 3
    }
    if (node_kind[node] == "sequence") {
        return 4
    }
    return 5
}

function expression_sort_less(left, right,    left_node, right_node, left_rank, right_rank, left_value, right_value) {
    left_node = resolve_alias(left)
    right_node = resolve_alias(right)
    left_rank = expression_sort_rank(left_node)
    right_rank = expression_sort_rank(right_node)
    if (left_rank != right_rank) {
        return left_rank < right_rank
    }
    if (left_rank == 0) {
        return 0
    }
    if (left_rank == 1) {
        left_value = tolower(node_value[left_node])
        right_value = tolower(node_value[right_node])
        return left_value < right_value
    }
    if (left_rank == 2) {
        return expression_numeric(left_node) < expression_numeric(right_node)
    }
    if (left_rank == 3) {
        return node_value[left_node] < node_value[right_node]
    }
    return expression_fingerprint(left_node) < expression_fingerprint(right_node)
}

function expression_flatten_into(node, target,    resolved, i) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "sequence") {
        add_sequence(target, expression_clone_node(resolved), 0)
        return
    }
    for (i = 1; i <= sequence_count[resolved]; i++) {
        expression_flatten_into(sequence_child[resolved, i], target)
    }
}

function expression_string_value(node,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "scalar") {
        fail("string operation requires scalar values")
    }
    if (node_type[resolved] == "null") {
        return ""
    }
    return node_value[resolved]
}

function expression_to_string(node,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        return node_type[resolved] == "null" && node_value[resolved] == "" ? "null" : node_value[resolved]
    }
    return yaml_node_text(node, 0, yaml_indent)
}

function expression_interpolation_text(node,    resolved) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] != "scalar") {
        return json_compact_text(resolved)
    }
    if (node_type[resolved] == "null") {
        return "null"
    }
    return node_value[resolved]
}

function expression_split_string(value, delimiter, result,    position, count, parts, re, i, char) {
    if (delimiter == "") {
        for (position = 1; position <= length(value); position++) {
            add_sequence(result, expression_scalar(substr(value, position, 1), "string"), 0)
        }
        return
    }
    if (value == "") {
        add_sequence(result, expression_scalar("", "string"), 0)
        return
    }
    re = ""
    for (i = 1; i <= length(delimiter); i++) {
        char = substr(delimiter, i, 1)
        if (char == " ") {
            re = re "[ ]"
        } else if (char == "\\") {
            re = re "\\\\"
        } else if (index("^$.[]|()*+?{}", char)) {
            re = re "\\" char
        } else {
            re = re char
        }
    }
    count = split(value, parts, re)
    for (i = 1; i <= count; i++) {
        add_sequence(result, expression_scalar(parts[i], "string"), 0)
    }
}

function expression_regex_replace_all(value, pattern, replacement,    tag, open_marker, close_marker, copy, result, pos, end, open_len, close_len, prefix, matched, previous_nonempty) {
    tag = ""
    open_marker = SUBSEP "YSH_O" tag SUBSEP
    close_marker = SUBSEP "YSH_C" tag SUBSEP
    while (index(value, open_marker) || index(value, close_marker)) {
        tag = tag "_"
        open_marker = SUBSEP "YSH_O" tag SUBSEP
        close_marker = SUBSEP "YSH_C" tag SUBSEP
    }
    copy = value
    gsub(pattern, open_marker "&" close_marker, copy)
    open_len = length(open_marker)
    close_len = length(close_marker)
    result = ""
    previous_nonempty = 0
    while ((pos = index(copy, open_marker))) {
        prefix = substr(copy, 1, pos - 1)
        result = result prefix
        copy = substr(copy, pos + open_len)
        end = index(copy, close_marker)
        matched = substr(copy, 1, end - 1)
        copy = substr(copy, end + close_len)
        if (length(matched) > 0) {
            result = result replacement
            previous_nonempty = 1
        } else {
            if (!previous_nonempty || length(prefix) > 0) {
                result = result replacement
            }
            previous_nonempty = 0
        }
    }
    return result copy
}

function expression_entry(key, value, key_type,    entry) {
    entry = new_node("mapping", 0, "", "", "")
    add_mapping(entry, "key", expression_scalar(key, key_type), 0, 0)
    add_mapping(entry, "value", expression_clone_node(value), 0, 0)
    return entry
}

function expression_evaluate_context(kind, expression, input,    output, middle, i, node, resolved, key, result_node) {
    output = expression_stream_new()
    if (kind == "filename" || kind == "fileindex" || kind == "documentindex") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = resolve_alias(expression_stream_node[input, i])
            if (kind == "filename") {
                key = (node in node_filename) ? node_filename[node] : input_filename
                expression_stream_push(output, expression_scalar(key, "string"))
            } else if (kind == "fileindex") {
                key = (node in node_file_index) ? node_file_index[node] : input_file_index + 0
                expression_stream_push(output, expression_scalar(key "", "int"))
            } else {
                expression_stream_push(output, expression_scalar(((node in node_document) ? node_document[node] + 0 : 0) "", "int"))
            }
        }
        return output
    }
    if (kind == "path" || kind == "parent" || kind == "root") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_stream_node[input, i]
            if (kind == "path") {
                expression_stream_push(output, expression_path(node))
            } else if (kind == "root") {
                expression_stream_push(output, expression_root(node))
            } else if (expression_placed_node(node) in node_parent) {
                expression_stream_push(output, node_parent[expression_placed_node(node)])
            }
        }
        return output
    }
    if (kind == "node_property") {
        middle = expression_evaluate(expression_left[expression], input)
        for (i = 1; i <= expression_stream_count[middle]; i++) {
            node = expression_stream_node[middle, i]
            expression_stream_push(output, expression_scalar(expression_node_property_value(node, expression_value[expression]), "string"))
        }
        return output
    }
    for (i = 1; i <= expression_stream_count[input]; i++) {
        node = expression_stream_node[input, i]
        resolved = resolve_alias(node)
        if (kind == "node_line") {
            expression_stream_push(output, expression_scalar(expression_source_line(node) "", "int"))
        } else if (kind == "node_column") {
            if (node in expression_copied_from) node = expression_copied_from[node]
            expression_stream_push(output, expression_scalar(((node in node_column) ? node_column[node] : 0) "", "int"))
        } else if (kind == "node_tag") {
            expression_stream_push(output, expression_scalar(expression_type_name(resolved), "string"))
        } else if (kind == "node_anchor") {
            expression_stream_push(output, expression_scalar(node_anchor_of(node), "string"))
        } else if (kind == "node_alias") {
            expression_stream_push(output, expression_scalar(node_kind[node] == "alias" ? node_value[node] : "", "string"))
        } else if (kind == "node_style") {
            key = node_style_of(node)
            expression_stream_push(output, expression_scalar(key == "plain" ? "" : key, "string"))
        } else if (kind == "node_line_comment") {
            expression_stream_push(output, expression_scalar((has_any_comment && (node in node_line_comment)) ? node_line_comment[node] : "", "string"))
        } else if (kind == "node_head_comment") {
            expression_stream_push(output, expression_scalar((has_any_comment && (node in node_head_comment)) ? node_head_comment[node] : "", "string"))
        } else if (kind == "node_foot_comment") {
            expression_stream_push(output, expression_scalar((has_any_comment && (node in node_foot_comment)) ? node_foot_comment[node] : "", "string"))
        } else if (kind == "node_key" && (expression_placed_node(node) in node_parent)) {
            if (node in expression_copied_from) node = expression_copied_from[node]
            key = (node in node_parent_edge) ? node_parent_edge[node] : ""
            result_node = substr(key, 1, 6) == "index " ? expression_scalar(substr(key, 7), "int") : expression_scalar(substr(key, 5), "string")
            node_origin[result_node] = node
            if (substr(key, 1, 4) == "key ") node_key_reference[result_node] = 1
            node_line[result_node] = substr(key, 1, 4) == "key " && (node in node_key_line) ? node_key_line[node] : ((node in node_line) ? node_line[node] : 0)
            node_column[result_node] = substr(key, 1, 4) == "key " ? ((node in node_key_column) ? node_key_column[node] : ((node in node_indent) ? node_indent[node] : 0) + 1) : ((node in node_column) ? node_column[node] : 0)
            if (has_any_comment) {
                if (substr(key, 1, 4) == "key ") {
                    if (node in node_key_head_comment) node_head_comment[result_node] = node_key_head_comment[node]
                    if (node in node_key_foot_comment) node_foot_comment[result_node] = node_key_foot_comment[node]
                    if (node in node_key_line_comment) node_line_comment[result_node] = node_key_line_comment[node]
                } else {
                    if (node in node_head_comment) node_head_comment[result_node] = node_head_comment[node]
                    if (node in node_foot_comment) node_foot_comment[result_node] = node_foot_comment[node]
                    if (node in node_line_comment) node_line_comment[result_node] = node_line_comment[node]
                }
            }
            expression_stream_push(output, result_node)
        }
    }
    return output
}

function expression_evaluate_string(kind, expression, input,    output, i, j, node, key, single, argument_stream, argument, right_stream, child, result_node) {
    output = expression_stream_new()
    if (kind == "upcase" || kind == "downcase" || kind == "trim" || kind == "to_string") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = resolve_alias(expression_stream_node[input, i])
            if (kind == "to_string") {
                expression_stream_push(output, expression_scalar(expression_to_string(node), "string"))
                continue
            }
            if (node_kind[node] != "scalar" || node_type[node] != "string") fail(kind " requires a string")
            key = node_value[node]
            if (kind == "trim") {
                sub(/^[[:space:]]+/, "", key)
                sub(/[[:space:]]+$/, "", key)
            } else {
                key = kind == "upcase" ? toupper(key) : tolower(key)
            }
            expression_stream_push(output, expression_scalar(key, "string"))
        }
        return output
    }
    if (kind == "regex_test" || kind == "regex_sub") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = resolve_alias(expression_stream_node[input, i])
            if (node_kind[node] != "scalar" || node_type[node] != "string") fail((kind == "regex_test" ? "test" : "sub") " requires a string")
            single = expression_stream_single(node)
            argument_stream = expression_evaluate(expression_left[expression], single)
            if (!expression_stream_count[argument_stream]) fail("regular expression requires a pattern")
            argument = expression_string_value(expression_stream_node[argument_stream, 1])
            key = node_value[node]
            if (kind == "regex_test") {
                expression_stream_push(output, expression_boolean(key ~ argument))
                continue
            }
            right_stream = expression_evaluate(expression_right[expression], single)
            if (!expression_stream_count[right_stream]) fail("regular expression replacement requires a string")
            child = expression_string_value(expression_stream_node[right_stream, 1])
            expression_stream_push(output, expression_scalar(expression_regex_replace_all(key, argument, child), "string"))
        }
        return output
    }
    for (i = 1; i <= expression_stream_count[input]; i++) {
        node = resolve_alias(expression_stream_node[input, i])
        single = expression_stream_single(node)
        argument_stream = expression_evaluate(expression_left[expression], single)
        if (!expression_stream_count[argument_stream]) fail(kind " requires an argument")
        argument = expression_string_value(expression_stream_node[argument_stream, 1])
        if (kind == "join") {
            node = expression_require_sequence(node, "join")
            key = ""
            for (j = 1; j <= sequence_count[node]; j++) key = key (j > 1 ? argument : "") expression_string_value(sequence_child[node, j])
            expression_stream_push(output, expression_scalar(key, "string"))
            continue
        }
        if (node_kind[node] != "scalar" || node_type[node] != "string") fail(kind " requires a string")
        key = node_value[node]
        if (kind == "contains") expression_stream_push(output, expression_boolean(index(key, argument) > 0))
        else if (kind == "startswith") expression_stream_push(output, expression_boolean(substr(key, 1, length(argument)) == argument))
        else if (kind == "endswith") expression_stream_push(output, expression_boolean(substr(key, length(key) - length(argument) + 1) == argument))
        else {
            result_node = new_node("sequence", 0, "", "", "")
            expression_split_string(key, argument, result_node)
            expression_stream_push(output, result_node)
        }
    }
    return output
}

function expression_utility_indent(expression, single, fallback, allow_zero,    stream, node, value) {
    if (!expression_left[expression]) return fallback
    stream = expression_evaluate(expression_left[expression], single)
    if (expression_stream_count[stream] != 1) fail(expression_kind[expression] " requires one indentation value")
    node = resolve_alias(expression_stream_node[stream, 1])
    if (node_kind[node] != "scalar" || node_type[node] != "int") fail(expression_kind[expression] " indentation must be an integer")
    value = expression_numeric(node)
    if (value < (allow_zero ? 0 : 1) || value > 9) fail(expression_kind[expression] " indentation must be " (allow_zero ? "0 through 9" : "1 through 9"))
    return value
}

function expression_shuffle(node,    resolved, result, count, i, j, swap, shuffle_index) {
    resolved = expression_require_sequence(node, "shuffle")
    result = new_node("sequence", 0, "", "", "")
    count = sequence_count[resolved]
    for (i = 1; i <= count; i++) shuffle_index[i] = i
    for (i = count; i > 1; i--) {
        j = (codec_random_next() % i) + 1
        swap = shuffle_index[i]
        shuffle_index[i] = shuffle_index[j]
        shuffle_index[j] = swap
    }
    for (i = 1; i <= count; i++) {
        add_sequence(result, expression_clone_node(sequence_child[resolved, shuffle_index[i]]), 0)
    }
    return result
}

function expression_evaluate_patch(kind, expression, input,    output, i, node, single, argument_stream, argument, value, result) {
    output = expression_stream_new()
    for (i = 1; i <= expression_stream_count[input]; i++) {
        node = expression_stream_node[input, i]
        single = expression_stream_single(node)
        argument_stream = expression_evaluate(expression_left[expression], single)
        if (expression_stream_count[argument_stream] != 1) fail(kind " requires exactly one argument value")
        argument = expression_stream_node[argument_stream, 1]
        if (kind == "pointer") {
            value = expression_string_value(argument)
            result = patch_pointer_find(node, value, 0)
            if (!result) fail("JSON Pointer path does not exist: " value)
            expression_stream_push(output, result)
        } else if (kind == "apply_patch") {
            patch_apply(node, argument)
            expression_stream_push(output, node)
        } else if (kind == "merge_patch") {
            merge_patch_apply(node, argument)
            expression_stream_push(output, node)
        } else {
            result = new_node("sequence", 0, "", "", "")
            patch_diff_into(node, argument, "", result)
            expression_stream_push(output, result)
        }
    }
    return output
}

function expression_evaluate_schema(kind, expression, input,    output, i, node, single, argument_stream, schema, errors, first, path, message) {
    output = expression_stream_new()
    for (i = 1; i <= expression_stream_count[input]; i++) {
        node = expression_stream_node[input, i]
        single = expression_stream_single(node)
        argument_stream = expression_evaluate(expression_left[expression], single)
        if (expression_stream_count[argument_stream] != 1) fail(kind " requires exactly one schema")
        schema = expression_stream_node[argument_stream, 1]
        errors = schema_errors(node, schema)
        if (kind == "schema_errors") {
            expression_stream_push(output, errors)
        } else if (kind == "schema_valid") {
            expression_stream_push(output, expression_boolean(sequence_count[errors] == 0))
        } else if (!sequence_count[errors]) {
            expression_stream_push(output, node)
        } else {
            first = sequence_child[errors, 1]
            path = node_value[resolve_alias(mapping_lookup(first, "instancePath"))]
            message = node_value[resolve_alias(mapping_lookup(first, "message"))]
            fail("schema validation failed at " (path == "" ? "/" : path) ": " message)
        }
    }
    return output
}

function expression_evaluate_utility(kind, expression, input,    output, i, j, node, resolved, single, argument_stream, value, result_node, dynamic_expression, dynamic_results, step) {
    output = expression_stream_new()
    if (kind == "eval") {
        if (disable_eval) fail("dynamic eval is disabled")
        if (++dynamic_eval_depth > 32) fail("dynamic eval depth limit exceeded")
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_stream_node[input, i]
            single = expression_stream_single(node)
            argument_stream = expression_evaluate(expression_left[expression], single)
            for (j = 1; j <= expression_stream_count[argument_stream]; j++) {
                value = expression_string_value(expression_stream_node[argument_stream, j])
                if (value in dynamic_expression_cache) dynamic_expression = dynamic_expression_cache[value]
                else {
                    dynamic_expression = expression_parse_fragment(value)
                    dynamic_expression_cache[value] = dynamic_expression
                }
                dynamic_results = expression_evaluate(dynamic_expression, single)
                expression_stream_append(output, dynamic_results)
            }
        }
        dynamic_eval_depth--
        return output
    }
    if (kind == "load" || kind == "load_str" || kind == "load_base64" || kind == "load_props") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            single = expression_stream_single(expression_stream_node[input, i])
            argument_stream = expression_evaluate(expression_left[expression], single)
            for (j = 1; j <= expression_stream_count[argument_stream]; j++) {
                value = codec_read_file(expression_string_value(expression_stream_node[argument_stream, j]))
                if (kind == "load") result_node = codec_yaml_decode(value)
                else if (kind == "load_base64") result_node = expression_scalar(codec_base64_decode(value), "string")
                else if (kind == "load_props") result_node = codec_props_decode(value)
                else result_node = expression_scalar(value, "string")
                expression_stream_push(output, result_node)
            }
        }
        return output
    }
    for (i = 1; i <= expression_stream_count[input]; i++) {
        node = expression_stream_node[input, i]
        resolved = resolve_alias(node)
        single = expression_stream_single(node)
        if (kind == "to_json") {
            step = expression_value[expression] == "compact" ? 0 : expression_utility_indent(expression, single, 2, 1)
            value = json_pretty_text(node, step, 0)
            if (step > 0) value = value "\n"
            result_node = expression_scalar(value, "string")
        } else if (kind == "to_yaml") {
            step = expression_utility_indent(expression, single, 2, 0)
            result_node = expression_scalar(yaml_node_text(node, 0, step) "\n", "string")
        } else if (kind == "from_json" || kind == "from_yaml") {
            value = expression_string_value(node)
            result_node = kind == "from_json" ? codec_json_decode(value) : codec_yaml_decode(value)
        } else if (kind == "to_props") {
            result_node = expression_scalar(codec_props_walk(node, ""), "string")
        } else if (kind == "from_props") {
            result_node = codec_props_decode(expression_string_value(node))
        } else if (kind == "to_csv" || kind == "to_tsv") {
            result_node = expression_scalar(codec_delimited_encode(node, kind == "to_csv" ? "," : "\t"), "string")
        } else if (kind == "from_csv" || kind == "from_tsv") {
            result_node = codec_delimited_decode(expression_string_value(node), kind == "from_csv" ? "," : "\t")
        } else if (kind == "to_toml") {
            result_node = expression_scalar(codec_toml_encode(node), "string")
        } else if (kind == "from_toml") {
            result_node = codec_toml_decode(expression_string_value(node))
        } else if (kind == "to_ini") {
            result_node = expression_scalar(codec_ini_encode(node), "string")
        } else if (kind == "from_ini") {
            result_node = codec_ini_decode(expression_string_value(node))
        } else if (kind == "to_xml") {
            result_node = expression_scalar(codec_xml_encode(node), "string")
        } else if (kind == "from_xml") {
            result_node = codec_xml_decode(expression_string_value(node))
        } else if (kind == "codec_base64" || kind == "codec_base64d" || kind == "codec_uri" || kind == "codec_urid" || kind == "codec_sh") {
            if (node_kind[resolved] != "scalar" || node_type[resolved] != "string") fail(substr(kind, 7) " codec requires a string")
            value = node_value[resolved]
            if (kind == "codec_base64") value = codec_base64_encode(value)
            else if (kind == "codec_base64d") value = codec_base64_decode(value)
            else if (kind == "codec_uri") value = codec_uri_encode(value)
            else if (kind == "codec_urid") value = codec_uri_decode(value)
            else value = codec_shell_encode(value)
            result_node = expression_scalar(value, "string")
        } else if (kind == "shuffle") {
            result_node = expression_shuffle(node)
        } else {
            fail("unsupported utility kind: " kind)
        }
        expression_stream_push(output, result_node)
    }
    return output
}

function expression_dispatch_register(family, kinds,    item, count, i) {
    count = split(kinds, item, /[[:space:]]+/)
    for (i = 1; i <= count; i++) expression_dispatch_family[item[i]] = family
}

function expression_dispatch_initialize() {
    expression_dispatch_register("patch", "pointer apply_patch merge_patch diff_patch")
    expression_dispatch_register("schema", "validate schema_valid schema_errors")
    expression_dispatch_register("utility",
        "eval load load_str load_base64 load_props to_json from_json to_yaml from_yaml " \
        "to_props from_props to_csv from_csv to_tsv from_tsv to_toml from_toml " \
        "to_ini from_ini to_xml from_xml codec_base64 codec_base64d codec_uri codec_urid codec_sh shuffle")
    expression_dispatch_register("context",
        "filename fileindex documentindex path parent root node_property node_line node_column node_key " \
        "node_tag node_anchor node_alias node_style node_line_comment node_head_comment node_foot_comment")
    expression_dispatch_register("base",
        "identity split_doc empty error env strenv to_number envsubst literal interpolate variable array object " \
        "recursive negate arithmetic pipe bind reduce with explode")
    expression_dispatch_register("navigation",
        "first filter pick omit pivot comma slice key index each dynamic setpath delpaths compound assign update del " \
        "select compare and or not alternative")
    expression_dispatch_register("collections",
        "map map_values to_entries from_entries with_entries array_to_map sort unique reverse flatten sort_keys " \
        "min_by max_by sort_by group_by unique_by add min max any all any_c all_c length keys kind type has")
    expression_dispatch_register("string",
        "upcase downcase trim to_string regex_test regex_sub contains startswith endswith split join")
}

function expression_evaluate(expression, input,    kind, family, middle, output, i, node, resolved, child, key) {
    kind = expression_kind[expression]
    if (kind == "pipe") {
        middle = expression_evaluate(expression_left[expression], input)
        return expression_evaluate(expression_right[expression], middle)
    }
    if (kind == "identity") {
        if (expression_stream_count[input]) return input
        return expression_stream_new()
    }
    if (kind == "key") {
        middle = expression_kind[expression_left[expression]] == "identity" ? input : expression_evaluate(expression_left[expression], input)
        output = expression_stream_new()
        key = expression_value[expression]
        for (i = 1; i <= expression_stream_count[middle]; i++) {
            node = expression_stream_node[middle, i]
            resolved = has_any_alias ? resolve_alias(node) : node
            if (node_kind[resolved] == "mapping") {
                if ((resolved SUBSEP key) in mapping_direct) child = mapping_direct[resolved, key]
                else if (has_any_merge && (resolved in mapping_has_merge)) child = mapping_lookup(resolved, key)
                else child = 0
            } else {
                child = 0
            }
            if (child) {
                expression_stream_node[output, ++expression_stream_count[output]] = child
            } else if (node_kind[resolved] == "mapping" || !expression_optional[expression]) {
                child = expression_null()
                expression_missing_parent[child] = resolved
                expression_missing_key[child] = key
                expression_stream_node[output, ++expression_stream_count[output]] = child
            }
        }
        return output
    }
    family = expression_dispatch_family[kind]

    if (family == "navigation") return expression_evaluate_navigation(kind, expression, input)
    if (family == "collections") return expression_evaluate_collections(kind, expression, input)
    if (family == "base") return expression_evaluate_base(kind, expression, input)
    if (family == "string") return expression_evaluate_string(kind, expression, input)
    if (family == "context") return expression_evaluate_context(kind, expression, input)
    if (family == "utility") return expression_evaluate_utility(kind, expression, input)
    if (family == "schema") return expression_evaluate_schema(kind, expression, input)
    if (family == "patch") return expression_evaluate_patch(kind, expression, input)

    fail("cannot evaluate expression kind " kind)
}
