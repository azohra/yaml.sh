function expression_evaluate_collections(kind, expression, input,    output, middle, single, node, resolved, child, i, j, k, collection, key, predicate, matched, argument_stream, argument, result_node, merge_free, count, entry_key, entry_val, existing, sort_nodes, sort_keys, sort_order, add_kind, add_type, add_num, add_str, add_first, add_seen, elem, share_ok, fast_arg, batch_in, item_expr) {
    output = expression_stream_new()
    if (kind == "map" || kind == "map_values") {
        share_ok = readonly_share_safe && !has_any_anchor
        item_expr = expression_left[expression]
        for (i = 1; i <= expression_stream_count[input]; i++) {
            resolved = expression_require_collection(expression_stream_node[input, i], kind)
            result_node = new_node(kind == "map" ? "sequence" : node_kind[resolved], 0, "", "", "")
            if (node_kind[resolved] == "sequence") {
                count = sequence_count[resolved]
                if (kind == "map" && count > 1 && expression_distributes(item_expr)) {
                    batch_in = expression_stream_new()
                    for (j = 1; j <= count; j++) {
                        expression_stream_node[batch_in, j] = sequence_child[resolved, j]
                    }
                    expression_stream_count[batch_in] = count
                    argument_stream = expression_evaluate(item_expr, batch_in)
                    matched = expression_stream_count[argument_stream]
                    if (share_ok) {
                        for (collection = 1; collection <= matched; collection++) {
                            sequence_child[result_node, collection] = resolve_alias(expression_stream_node[argument_stream, collection])
                        }
                        sequence_count[result_node] = matched
                    } else {
                        for (collection = 1; collection <= matched; collection++) {
                            add_sequence(result_node, expression_clone_node(expression_stream_node[argument_stream, collection]), 0)
                        }
                    }
                } else {
                    for (j = 1; j <= count; j++) {
                        single = expression_stream_single(sequence_child[resolved, j])
                        argument_stream = expression_evaluate(item_expr, single)
                        for (collection = 1; collection <= expression_stream_count[argument_stream]; collection++) {
                            if (share_ok) {
                                sequence_child[result_node, ++sequence_count[result_node]] = resolve_alias(expression_stream_node[argument_stream, collection])
                            } else {
                                add_sequence(result_node, expression_clone_node(expression_stream_node[argument_stream, collection]), 0)
                            }
                        }
                    }
                }
            } else {
                merge_free = !(resolved in mapping_has_merge)
                if (merge_free) {
                    count = mapping_count[resolved]
                } else {
                    collection = mapping_key_set(resolved)
                    count = collection_count[collection]
                }
                for (j = 1; j <= count; j++) {
                    key = merge_free ? mapping_key[resolved, j] : collection_key[collection, j]
                    single = expression_stream_single(merge_free ? mapping_child[resolved, j] : mapping_lookup(resolved, key))
                    argument_stream = expression_evaluate(item_expr, single)
                    if (kind == "map") {
                        for (matched = 1; matched <= expression_stream_count[argument_stream]; matched++) {
                            if (share_ok) {
                                sequence_child[result_node, ++sequence_count[result_node]] = resolve_alias(expression_stream_node[argument_stream, matched])
                            } else {
                                add_sequence(result_node, expression_clone_node(expression_stream_node[argument_stream, matched]), 0)
                            }
                        }
                    } else if (expression_stream_count[argument_stream]) {
                        add_mapping(result_node, key, share_ok ? resolve_alias(expression_stream_node[argument_stream, 1]) : expression_clone_node(expression_stream_node[argument_stream, 1]), 0, 0)
                    }
                }
            }
            expression_stream_push(output, result_node)
        }
        return output
    }
    if (kind == "to_entries" || kind == "from_entries" || kind == "with_entries") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = resolve_alias(expression_stream_node[input, i])
            if (kind == "to_entries") {
                result_node = new_node("sequence", 0, "", "", "")
                if (node_kind[node] == "mapping") {
                    merge_free = !(node in mapping_has_merge)
                    if (merge_free) {
                        count = mapping_count[node]
                    } else {
                        collection = mapping_key_set(node)
                        count = collection_count[collection]
                    }
                    for (j = 1; j <= count; j++) {
                        key = merge_free ? mapping_key[node, j] : collection_key[collection, j]
                        add_sequence(result_node, expression_entry(key, merge_free ? mapping_child[node, j] : mapping_lookup(node, key), "string"), 0)
                    }
                } else if (node_kind[node] == "sequence") {
                    for (j = 1; j <= sequence_count[node]; j++) {
                        add_sequence(result_node, expression_entry((j - 1) "", sequence_child[node, j], "int"), 0)
                    }
                } else {
                    fail("to_entries requires a mapping or sequence")
                }
                expression_stream_push(output, result_node)
                continue
            }
            if (kind == "with_entries") {
                node = expression_require_collection(node, "with_entries")
                middle = expression_stream_new()
                if (node_kind[node] == "mapping") {
                    merge_free = !(node in mapping_has_merge)
                    if (merge_free) {
                        count = mapping_count[node]
                    } else {
                        collection = mapping_key_set(node)
                        count = collection_count[collection]
                    }
                    for (j = 1; j <= count; j++) {
                        key = merge_free ? mapping_key[node, j] : collection_key[collection, j]
                        single = expression_stream_single(expression_entry(key, merge_free ? mapping_child[node, j] : mapping_lookup(node, key), "string"))
                        argument_stream = expression_evaluate(expression_left[expression], single)
                        expression_stream_append(middle, argument_stream)
                    }
                } else {
                    for (j = 1; j <= sequence_count[node]; j++) {
                        single = expression_stream_single(expression_entry((j - 1) "", sequence_child[node, j], "int"))
                        argument_stream = expression_evaluate(expression_left[expression], single)
                        expression_stream_append(middle, argument_stream)
                    }
                }
            } else {
                node = expression_require_sequence(node, "from_entries")
                middle = expression_stream_new()
                for (j = 1; j <= sequence_count[node]; j++) {
                    expression_stream_push(middle, sequence_child[node, j])
                }
            }
            result_node = new_node("mapping", 0, "", "", "")
            for (j = 1; j <= expression_stream_count[middle]; j++) {
                child = resolve_alias(expression_stream_node[middle, j])
                entry_key = node_kind[child] == "mapping" ? mapping_lookup(child, "key") : 0
                entry_val = entry_key ? mapping_lookup(child, "value") : 0
                if (!entry_key || !entry_val) {
                    fail(kind " requires entries containing key and value")
                }
                key = expression_string_value(entry_key)
                existing = mapping_lookup(result_node, key)
                if (existing) {
                    expression_replace_node(existing, entry_val)
                } else {
                    add_mapping(result_node, key, expression_clone_node(entry_val), 0, 0)
                }
            }
            expression_stream_push(output, result_node)
        }
        return output
    }
    if (kind == "array_to_map") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], "array_to_map")
            result_node = new_node("mapping", 0, "", "", "")
            for (j = 1; j <= sequence_count[node]; j++) {
                add_mapping(result_node, (j - 1) "", expression_clone_node(sequence_child[node, j]), 0, 0)
            }
            expression_stream_push(output, result_node)
        }
        return output
    }
    if (kind == "sort" || kind == "unique" || kind == "reverse" || kind == "flatten") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], kind)
            result_node = new_node("sequence", 0, "", "", "")
            if (kind == "flatten") {
                expression_flatten_into(node, result_node)
            } else if (kind == "reverse") {
                for (j = sequence_count[node]; j >= 1; j--) {
                    add_sequence(result_node, expression_clone_node(sequence_child[node, j]), 0)
                }
            } else if (kind == "unique") {
                middle = ++expression_sort_serial
                for (j = 1; j <= sequence_count[node]; j++) {
                    child = sequence_child[node, j]
                    key = middle SUBSEP expression_fingerprint(child)
                    if (!(key in expression_unique_seen)) {
                        expression_unique_seen[key] = 1
                        add_sequence(result_node, expression_clone_node(child), 0)
                    }
                }
            } else {
                count = sequence_count[node]
                for (j = 1; j <= count; j++) {
                    sort_keys[j] = sequence_child[node, j]
                }
                expression_sort_nodes(count, sort_keys, sort_order)
                for (j = 1; j <= count; j++) {
                    add_sequence(result_node, expression_clone_node(sort_keys[sort_order[j]]), 0)
                }
            }
            expression_stream_push(output, result_node)
        }
        return output
    }
    if (kind == "sort_keys") {
        matched = expression_kind[expression_left[expression]] == "recursive"
        if (matched) {
            if (inplace_mode && expression_stream_count[input]) {
                presentation_possible = 0
            }
            for (i = 1; i <= expression_stream_count[input]; i++) {
                expression_stream_push(output, expression_sort_keys_clone(expression_stream_node[input, i], 1))
            }
            return output
        }
        middle = expression_evaluate(expression_left[expression], input)
        for (i = 1; i <= expression_stream_count[middle]; i++) {
            expression_stream_push(output, expression_sort_keys_clone(expression_stream_node[middle, i], 0))
        }
        return output
    }
    if (kind == "min_by" || kind == "max_by") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], kind)
            child = 0
            argument = 0
            for (j = 1; j <= sequence_count[node]; j++) {
                result_node = sequence_child[node, j]
                fast_arg = expression_eval_single_fast(expression_left[expression], result_node)
                if (fast_arg > 0) {
                    key = fast_arg
                } else if (fast_arg == 0) {
                    key = expression_null()
                } else {
                    single = expression_stream_single(result_node)
                    argument_stream = expression_evaluate(expression_left[expression], single)
                    key = expression_stream_first_or_null(argument_stream)
                }
                if (!child || (kind == "min_by" && expression_sort_less(key, argument)) ||
                    (kind == "max_by" && expression_sort_less(argument, key))) {
                    child = result_node
                    argument = key
                }
            }
            if (child) {
                expression_stream_push(output, expression_clone_node(child))
            }
        }
        return output
    }
    if (kind == "sort_by" || kind == "group_by" || kind == "unique_by") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], kind)
            result_node = new_node("sequence", 0, "", "", "")
            middle = ++expression_sort_serial
            matched = 0
            for (j = 1; j <= sequence_count[node]; j++) {
                child = sequence_child[node, j]
                fast_arg = expression_eval_single_fast(expression_left[expression], child)
                if (fast_arg > 0) {
                    argument = fast_arg
                } else if (fast_arg == 0) {
                    argument = expression_null()
                } else {
                    single = expression_stream_single(child)
                    argument_stream = expression_evaluate(expression_left[expression], single)
                    argument = expression_stream_first_or_null(argument_stream)
                }
                if (kind == "unique_by") {
                    key = middle SUBSEP expression_fingerprint(argument)
                    if (!(key in expression_unique_seen)) {
                        expression_unique_seen[key] = 1
                        add_sequence(result_node, expression_clone_node(child), 0)
                    }
                } else if (kind == "group_by") {
                    key = middle SUBSEP expression_fingerprint(argument)
                    collection = expression_group_index[key]
                    if (!collection) {
                        collection = ++matched
                        expression_group_index[key] = collection
                        expression_sort_node[middle, collection] = new_node("sequence", 0, "", "", "")
                        add_sequence(result_node, expression_sort_node[middle, collection], 0)
                    }
                    add_sequence(expression_sort_node[middle, collection], expression_clone_node(child), 0)
                } else {
                    matched++
                    sort_keys[matched] = argument
                    sort_nodes[matched] = child
                }
            }
            if (kind == "sort_by") {
                expression_sort_nodes(matched, sort_keys, sort_order)
                for (j = 1; j <= matched; j++) {
                    add_sequence(result_node, expression_clone_node(sort_nodes[sort_order[j]]), 0)
                }
            }
            expression_stream_push(output, result_node)
        }
        return output
    }
    if (kind == "add") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], "add")
            if (!sequence_count[node]) {
                expression_stream_push(output, expression_null())
                continue
            }
            add_kind = ""
            add_type = ""
            add_num = 0
            add_str = ""
            add_first = 0
            add_seen = 0
            result_node = 0
            for (j = 1; j <= sequence_count[node]; j++) {
                elem = resolve_alias(sequence_child[node, j])
                if (node_type[elem] == "null") {
                    continue
                }
                add_seen++
                if (add_seen == 1) {
                    add_first = elem
                    if (node_type[elem] == "int" || node_type[elem] == "float") {
                        add_kind = "number"
                        add_type = node_type[elem]
                        add_num = expression_numeric(elem)
                    } else if (node_type[elem] == "string") {
                        add_kind = "string"
                        add_str = node_value[elem]
                    } else if (node_kind[elem] == "sequence") {
                        add_kind = "sequence"
                        result_node = expression_clone_node(elem)
                    } else if (node_kind[elem] == "mapping") {
                        add_kind = "mapping"
                        result_node = expression_clone_node(elem)
                    } else {
                        add_kind = "other"
                    }
                    continue
                }
                if (add_kind == "number") {
                    if (node_type[elem] != "int" && node_type[elem] != "float") {
                        fail("operator + does not support !!" add_type " and " expression_type_name(elem))
                    }
                    add_num += expression_numeric(elem)
                    if (node_type[elem] == "float") add_type = "float"
                } else if (add_kind == "string") {
                    if (node_type[elem] != "string") {
                        fail("operator + does not support !!str and " expression_type_name(elem))
                    }
                    add_str = add_str node_value[elem]
                } else if (add_kind == "sequence") {
                    if (node_kind[elem] != "sequence") {
                        fail("operator + does not support !!seq and " expression_type_name(elem))
                    }
                    for (k = 1; k <= sequence_count[elem]; k++) {
                        add_sequence(result_node, expression_clone_node(sequence_child[elem, k]), 0)
                    }
                } else if (add_kind == "mapping") {
                    if (node_kind[elem] != "mapping") {
                        fail("operator + does not support !!map and " expression_type_name(elem))
                    }
                    merge_free = !(elem in mapping_has_merge)
                    if (merge_free) {
                        count = mapping_count[elem]
                    } else {
                        collection = mapping_key_set(elem)
                        count = collection_count[collection]
                    }
                    for (k = 1; k <= count; k++) {
                        key = merge_free ? mapping_key[elem, k] : collection_key[collection, k]
                        child = merge_free ? mapping_child[elem, k] : mapping_lookup(elem, key)
                        existing = mapping_lookup(result_node, key)
                        if (existing) {
                            expression_replace_node(existing, child)
                        } else {
                            add_mapping(result_node, key, expression_clone_node(child), 0, 0)
                        }
                    }
                } else {
                    fail("operator + does not support " expression_type_name(add_first) " and " expression_type_name(elem))
                }
            }
            if (add_seen == 0) {
                expression_stream_push(output, expression_null())
            } else if (add_seen == 1 && add_kind != "sequence" && add_kind != "mapping") {
                expression_stream_push(output, expression_clone_node(add_first))
            } else if (add_kind == "number") {
                expression_stream_push(output, expression_arithmetic_number(add_num, add_type))
            } else if (add_kind == "string") {
                expression_stream_push(output, expression_scalar(add_str, "string"))
            } else {
                expression_stream_push(output, result_node)
            }
        }
        return output
    }
    if (kind == "min" || kind == "max" || kind == "any" || kind == "all" || kind == "any_c" || kind == "all_c") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_require_sequence(expression_stream_node[input, i], kind)
            if (kind == "min" || kind == "max") {
                if (!sequence_count[node]) {
                    continue
                }
                child = sequence_child[node, 1]
                for (j = 2; j <= sequence_count[node]; j++) {
                    argument = sequence_child[node, j]
                    if ((kind == "min" && expression_sort_less(argument, child)) ||
                        (kind == "max" && expression_sort_less(child, argument))) {
                        child = argument
                    }
                }
                expression_stream_push(output, expression_clone_node(child))
                continue
            }
            matched = kind == "all" || kind == "all_c"
            for (j = 1; j <= sequence_count[node]; j++) {
                child = sequence_child[node, j]
                if (kind == "any_c" || kind == "all_c") {
                    predicate = expression_predicate_matches(expression_left[expression], child)
                } else {
                    predicate = expression_truthy(child)
                }
                if ((kind == "any" || kind == "any_c") && predicate) {
                    matched = 1
                    break
                }
                if ((kind == "all" || kind == "all_c") && !predicate) {
                    matched = 0
                    break
                }
            }
            expression_stream_push(output, expression_boolean(matched))
        }
        return output
    }
    if (kind == "length" || kind == "keys" || kind == "kind" || kind == "type" || kind == "has") {
        for (i = 1; i <= expression_stream_count[input]; i++) {
            node = expression_stream_node[input, i]
            resolved = resolve_alias(node)
            if (kind == "length") {
                if (node_kind[resolved] == "mapping") {
                    matched = expression_mapping_length(resolved)
                } else if (node_kind[resolved] == "sequence") {
                    matched = sequence_count[resolved] + 0
                } else if (node_type[resolved] == "null") {
                    matched = 0
                } else {
                    matched = length(node_value[resolved])
                }
                expression_stream_push(output, expression_scalar(matched "", "int"))
            } else if (kind == "kind") {
                expression_stream_push(output, expression_scalar(expression_kind_name(resolved), "string"))
            } else if (kind == "type") {
                expression_stream_push(output, expression_scalar(expression_type_name(resolved), "string"))
            } else if (kind == "keys") {
                result_node = new_node("sequence", 0, "", "", "")
                if (node_kind[resolved] == "mapping") {
                    if (!(resolved in mapping_has_merge)) {
                        for (j = 1; j <= mapping_count[resolved]; j++) {
                            add_sequence(result_node, expression_scalar(mapping_key[resolved, j], "string"), 0)
                        }
                    } else {
                        collection = mapping_key_set(resolved)
                        for (j = 1; j <= collection_count[collection]; j++) {
                            add_sequence(result_node, expression_scalar(collection_key[collection, j], "string"), 0)
                        }
                    }
                } else if (node_kind[resolved] == "sequence") {
                    for (j = 0; j < sequence_count[resolved]; j++) {
                        add_sequence(result_node, expression_scalar(j "", "int"), 0)
                    }
                } else {
                    fail("keys requires a mapping or sequence")
                }
                expression_stream_push(output, result_node)
            } else {
                single = expression_stream_single(node)
                argument_stream = expression_evaluate(expression_left[expression], single)
                if (expression_stream_count[argument_stream] < 1) {
                    expression_stream_push(output, expression_boolean(0))
                    continue
                }
                argument = resolve_alias(expression_stream_node[argument_stream, 1])
                if (node_kind[argument] != "scalar") {
                    fail("has requires a scalar key or index")
                }
                if (node_kind[resolved] == "mapping") {
                    matched = mapping_lookup(resolved, node_value[argument]) != 0
                } else if (node_kind[resolved] == "sequence" && node_type[argument] == "int") {
                    collection = node_value[argument] + 0
                    matched = collection >= 0 && collection < sequence_count[resolved]
                } else {
                    matched = 0
                }
                expression_stream_push(output, expression_boolean(matched))
            }
        }
        return output
    }
    fail("expression kind reached the wrong evaluator family: " kind)
}

