function json_integer(value,    sign, body) {
    gsub(/_/, "", value)
    sign = ""
    if (substr(value, 1, 1) == "-" || substr(value, 1, 1) == "+") {
        sign = substr(value, 1, 1)
        value = substr(value, 2)
    }
    if (sign == "+") {
        sign = ""
    }
    if (substr(value, 1, 2) == "0b") {
        body = base_integer(substr(value, 3), 2)
    } else if (substr(value, 1, 2) == "0o") {
        body = base_integer(substr(value, 3), 8)
    } else if (substr(value, 1, 2) == "0x") {
        body = base_integer(substr(value, 3), 16)
    } else {
        body = value
    }
    return sign body
}

function json_float(value,    lowered) {
    gsub(/_/, "", value)
    lowered = tolower(value)
    if (lowered ~ /\.(inf|nan)$/) {
        return json_quote(value)
    }
    if (substr(value, 1, 1) == "+") {
        value = substr(value, 2)
    }
    if (substr(value, 1, 1) == ".") {
        value = "0" value
    } else if (substr(value, 1, 2) == "-.") {
        value = "-0" substr(value, 2)
    }
    if (value ~ /\.$/) {
        value = value "0"
    }
    if (value !~ /[eE]/ && value ~ /\.([0-9_]*00)$/) {
        sub(/0+$/, "", value)
        sub(/\.$/, "", value)
    }
    return value
}

function json_scalar_text(resolved,    lowered) {
    if (node_type[resolved] == "null") {
        return "null"
    }
    if (node_type[resolved] == "bool") {
        lowered = tolower(node_value[resolved])
        if (lowered == "true" || lowered == "false") {
            return lowered
        }
        return json_quote(node_value[resolved])
    }
    if (node_type[resolved] == "int" && node_value[resolved] ~ /^[-+]?(0|[1-9][0-9_]*|0b[01_]+|0o[0-7_]+|0x[0-9a-fA-F_]+)$/) {
        return json_integer(node_value[resolved])
    }
    if (node_type[resolved] == "float") {
        return json_float(node_value[resolved])
    }
    return json_quote(node_value[resolved])
}

function emit_json(node,    resolved, stack_key, i, collection, key, child) {
    resolved = resolve_alias(node)
    stack_key = resolved
    if ((node_kind[resolved] == "mapping" || node_kind[resolved] == "sequence") && (stack_key in json_stack)) {
        fail("cyclic graph cannot be emitted as JSON")
    }

    if (node_kind[resolved] == "scalar") {
        printf "%s", json_scalar_text(resolved)
        return
    }

    json_stack[stack_key] = 1
    if (node_kind[resolved] == "sequence") {
        printf "["
        for (i = 1; i <= sequence_count[resolved]; i++) {
            if (i > 1) {
                printf ","
            }
            emit_json(sequence_child[resolved, i])
        }
        printf "]"
    } else if (node_kind[resolved] == "mapping") {
        printf "{"
        if (!has_any_merge || !(resolved in mapping_has_merge)) {
            for (i = 1; i <= mapping_count[resolved]; i++) {
                if (i > 1) {
                    printf ","
                }
                printf "%s:", json_quote(mapping_key[resolved, i])
                emit_json(mapping_child[resolved, i])
            }
        } else {
            collection = mapping_key_set(resolved)
            for (i = 1; i <= collection_count[collection]; i++) {
                if (i > 1) {
                    printf ","
                }
                key = collection_key[collection, i]
                child = mapping_lookup(resolved, key)
                printf "%s:", json_quote(key)
                emit_json(child)
            }
        }
        printf "}"
    } else {
        fail("cannot emit node kind " node_kind[resolved])
    }
    delete json_stack[stack_key]
}

function json_compact_text(node,    resolved, stack_key, result, i, collection, key, chunks, cc) {
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") {
        return json_scalar_text(resolved)
    }
    stack_key = resolved
    if (stack_key in json_stack) {
        fail("cyclic graph cannot be emitted as JSON")
    }
    json_stack[stack_key] = 1
    if (node_kind[resolved] == "sequence") {
        cc = sequence_count[resolved]
        if (cc > 64) {
            for (i = 1; i <= cc; i++) {
                chunks[i] = (i > 1 ? "," : "") json_compact_text(sequence_child[resolved, i])
            }
            delete json_stack[stack_key]
            return "[" codec_join_chunks(chunks, cc) "]"
        }
        result = "["
        for (i = 1; i <= cc; i++) {
            if (i > 1) {
                result = result ","
            }
            result = result json_compact_text(sequence_child[resolved, i])
        }
        delete json_stack[stack_key]
        return result "]"
    }
    if (!has_any_merge || !(resolved in mapping_has_merge)) {
        cc = mapping_count[resolved]
        if (cc > 64) {
            for (i = 1; i <= cc; i++) {
                chunks[i] = (i > 1 ? "," : "") json_quote(mapping_key[resolved, i]) ":" json_compact_text(mapping_child[resolved, i])
            }
            delete json_stack[stack_key]
            return "{" codec_join_chunks(chunks, cc) "}"
        }
        result = "{"
        for (i = 1; i <= cc; i++) {
            if (i > 1) {
                result = result ","
            }
            result = result json_quote(mapping_key[resolved, i]) ":" json_compact_text(mapping_child[resolved, i])
        }
    } else {
        collection = mapping_key_set(resolved)
        cc = collection_count[collection]
        if (cc > 64) {
            for (i = 1; i <= cc; i++) {
                key = collection_key[collection, i]
                chunks[i] = (i > 1 ? "," : "") json_quote(key) ":" json_compact_text(mapping_lookup(resolved, key))
            }
            delete json_stack[stack_key]
            return "{" codec_join_chunks(chunks, cc) "}"
        }
        result = "{"
        for (i = 1; i <= cc; i++) {
            key = collection_key[collection, i]
            if (i > 1) {
                result = result ","
            }
            result = result json_quote(key) ":" json_compact_text(mapping_lookup(resolved, key))
        }
    }
    delete json_stack[stack_key]
    return result "}"
}

function json_pretty_text(node, step, level,    resolved, stack_key, result, i, collection, key, child_indent, prefix, chunks, cc) {
    if (step <= 0) return json_compact_text(node)
    resolved = resolve_alias(node)
    if (node_kind[resolved] == "scalar") return json_scalar_text(resolved)
    stack_key = resolved
    if (stack_key in json_stack) {
        fail("cyclic graph cannot be emitted as JSON")
    }
    json_stack[stack_key] = 1
    child_indent = yaml_spaces((level + 1) * step)
    prefix = yaml_spaces(level * step)
    if (node_kind[resolved] == "sequence") {
        cc = sequence_count[resolved]
        if (!cc) {
            delete json_stack[stack_key]
            return "[]"
        }
        if (cc > 64) {
            for (i = 1; i <= cc; i++) {
                chunks[i] = (i > 1 ? ",\n" : "") child_indent json_pretty_text(sequence_child[resolved, i], step, level + 1)
            }
            delete json_stack[stack_key]
            return "[\n" codec_join_chunks(chunks, cc) "\n" prefix "]"
        }
        result = "[\n"
        for (i = 1; i <= cc; i++) {
            if (i > 1) result = result ",\n"
            result = result child_indent json_pretty_text(sequence_child[resolved, i], step, level + 1)
        }
        delete json_stack[stack_key]
        return result "\n" prefix "]"
    }
    if (!has_any_merge || !(resolved in mapping_has_merge)) {
        cc = mapping_count[resolved]
        if (!cc) {
            delete json_stack[stack_key]
            return "{}"
        }
        if (cc > 64) {
            for (i = 1; i <= cc; i++) {
                chunks[i] = (i > 1 ? ",\n" : "") child_indent json_quote(mapping_key[resolved, i]) ": " json_pretty_text(mapping_child[resolved, i], step, level + 1)
            }
            delete json_stack[stack_key]
            return "{\n" codec_join_chunks(chunks, cc) "\n" prefix "}"
        }
        result = "{\n"
        for (i = 1; i <= cc; i++) {
            if (i > 1) result = result ",\n"
            result = result child_indent json_quote(mapping_key[resolved, i]) ": " json_pretty_text(mapping_child[resolved, i], step, level + 1)
        }
        delete json_stack[stack_key]
        return result "\n" prefix "}"
    }
    collection = mapping_key_set(resolved)
    cc = collection_count[collection]
    if (!cc) {
        delete json_stack[stack_key]
        return "{}"
    }
    if (cc > 64) {
        for (i = 1; i <= cc; i++) {
            key = collection_key[collection, i]
            chunks[i] = (i > 1 ? ",\n" : "") child_indent json_quote(key) ": " json_pretty_text(mapping_lookup(resolved, key), step, level + 1)
        }
        delete json_stack[stack_key]
        return "{\n" codec_join_chunks(chunks, cc) "\n" prefix "}"
    }
    result = "{\n"
    for (i = 1; i <= cc; i++) {
        key = collection_key[collection, i]
        if (i > 1) result = result ",\n"
        result = result child_indent json_quote(key) ": " json_pretty_text(mapping_lookup(resolved, key), step, level + 1)
    }
    delete json_stack[stack_key]
    return result "\n" prefix "}"
}

function yaml_spaces(indent,    result, n) {
    if (indent <= 0) {
        return ""
    }
    if (indent <= 64) {
        return substr(YAML_SPACES_64, 1, indent)
    }
    if (indent in yaml_space_cache) {
        return yaml_space_cache[indent]
    }
    result = ""
    n = indent
    while (n >= 64) {
        result = result YAML_SPACES_64
        n -= 64
    }
    if (n > 0) {
        result = result substr(YAML_SPACES_64, 1, n)
    }
    yaml_space_cache[indent] = result
    return result
}

function yaml_properties(node,    result, tag, anchor) {
    result = ""
    tag = node_tag_of(node)
    if (tag != "") {
        if (tag ~ /^tag:yaml.org,2002:/) {
            tag = "!!" substr(tag, length("tag:yaml.org,2002:") + 1)
        } else if (substr(tag, 1, 1) != "!") {
            tag = "!<" tag ">"
        }
        result = tag
    }
    anchor = node_anchor_of(node)
    if (anchor != "") {
        if (result != "") {
            result = result " "
        }
        result = result "&" anchor
    }
    return result
}

function yaml_key_text(key) {
    return presentation_plain_safe(key) ? key : json_quote(key)
}

function yaml_scalar_text(node,    value, properties, lowered, quote, style) {
    if (node_kind[node] == "alias") {
        return "*" node_value[node]
    }
    properties = (has_any_tag || has_any_anchor) ? yaml_properties(node) : ""
    if (properties != "") {
        properties = properties " "
    }
    value = node_value[node]
    if (node_type[node] == "null") {
        return properties "null"
    }
    if (node_type[node] == "bool") {
        lowered = tolower(value)
        if (lowered == "true" || lowered == "false") {
            return properties lowered
        }
    }
    if (node_type[node] == "int" || node_type[node] == "float" || node_type[node] == "timestamp") {
        return properties value
    }
    style = node_style_of(node)
    if (style == "single" && !index(value, "\n")) {
        quote = SQ
        gsub(quote, quote quote, value)
        return properties quote value quote
    }
    if ((style == "plain" || style == "") && presentation_plain_safe(value)) {
        return properties value
    }
    return properties json_quote(value)
}

# A block scalar cannot hold only blank text, and folding would change lines
# that start with a space. Those values are quoted instead.
function yaml_is_block(node,    style, value) {
    if (!has_any_style || node_kind[node] != "scalar") return 0
    style = node_style_of(node)
    if (style != "literal" && style != "folded") return 0
    value = node_value[node]
    if (value ~ /^[[:space:]]*$/) return 0
    return style == "literal" || value !~ /(^|\n)[[:space:]]/
}

function yaml_block_indicator(node,    value, trailing) {
    value = node_value[node]
    trailing = 0
    while (length(value) > trailing && substr(value, length(value) - trailing, 1) == "\n") {
        trailing++
    }
    # Text that starts with spaces has to say where its indentation ends.
    return (node_style_of(node) == "folded" ? ">" : "|") (value ~ /^\n*[ ]/ ? yaml_indent : "") (trailing == 0 ? "-" : (trailing == 1 ? "" : "+"))
}

function emit_yaml_block_scalar(node, indent,    value, folded, prefix, count, lines, i) {
    value = node_value[node]
    folded = node_style_of(node) == "folded"
    prefix = yaml_spaces(indent)
    count = split(value, lines, "\n")
    for (i = 1; i < count; i++) {
        print prefix lines[i]
        if (folded) {
            print ""
        }
    }
    if (count > 0 && lines[count] != "") {
        print prefix lines[count]
    }
}

function yaml_block_scalar_text(node, indent,    value, folded, prefix, count, lines, i, result) {
    value = node_value[node]
    folded = node_style_of(node) == "folded"
    prefix = yaml_spaces(indent)
    count = split(value, lines, "\n")
    result = ""
    for (i = 1; i < count; i++) {
        if (result != "") result = result "\n"
        result = result prefix lines[i]
        if (folded) result = result "\n"
    }
    if (count > 0 && lines[count] != "") {
        if (result != "") result = result "\n"
        result = result prefix lines[count]
    }
    return result
}

function yaml_flow_entry(node,    properties) {
    properties = node_kind[node] == "mapping" || node_kind[node] == "sequence" ? yaml_properties(node) : ""
    return (properties == "" ? "" : properties " ") yaml_flow_node(node)
}

function yaml_flow_node(node,    result, i, key, has_merge) {
    if (node_kind[node] == "scalar" || node_kind[node] == "alias") {
        return yaml_scalar_text(node)
    }
    if (node_kind[node] == "sequence") {
        result = "["
        for (i = 1; i <= sequence_count[node]; i++) {
            if (i > 1) result = result ", "
            result = result yaml_flow_entry(sequence_child[node, i])
        }
        return result "]"
    }
    has_merge = has_any_merge && (node in mapping_has_merge)
    result = "{"
    for (i = 1; i <= mapping_count[node]; i++) {
        if (i > 1) result = result ", "
        key = mapping_key[node, i]
        result = result (has_merge && ((node SUBSEP i) in mapping_merge) ? "<<" : yaml_key_text(key)) ": " yaml_flow_entry(mapping_child[node, i])
    }
    return result "}"
}

function yaml_line_comment(node) {
    return (has_any_comment && (node in node_line_comment) && node_line_comment[node] != "") ? " # " node_line_comment[node] : ""
}

function yaml_mapping_line_comment(node) {
    return (has_any_comment && (node in node_key_line_comment) && node_key_line_comment[node] != "") ? " # " node_key_line_comment[node] : yaml_line_comment(node)
}

function emit_yaml_comment(value, indent,    count, i, lines, separator) {
    if (value == "") return
    count = split(value, lines, /\n/)
    for (i = 1; i <= count; i++) {
        separator = lines[i] == "" ? "" : " "
        printf "%s#%s%s\n", yaml_spaces(indent), separator, lines[i]
        delete lines[i]
    }
}

function yaml_inline_node(node,    properties) {
    if (node_kind[node] == "scalar" || node_kind[node] == "alias") {
        return yaml_scalar_text(node)
    }
    properties = (has_any_tag || has_any_anchor) ? yaml_properties(node) : ""
    if (properties != "") {
        properties = properties " "
    }
    if (node_kind[node] == "mapping" && mapping_count[node] == 0) {
        return properties "{}"
    }
    if (node_kind[node] == "sequence" && sequence_count[node] == 0) {
        return properties "[]"
    }
    if (node_style_of(node) == "flow") {
        return properties yaml_flow_node(node)
    }
    return ""
}

function yaml_collection_text(node, indent, step,    i, child, inline, properties, key, prefix, result, has_merge, body, chunks, cc) {
    prefix = yaml_spaces(indent)
    cc = 0
    if (node_kind[node] == "mapping") {
        has_merge = has_any_merge && (node in mapping_has_merge)
        for (i = 1; i <= mapping_count[node]; i++) {
            key = mapping_key[node, i]
            child = mapping_child[node, i]
            key = (has_merge && ((node SUBSEP i) in mapping_merge)) ? "<<" : yaml_key_text(key)
            if (yaml_is_block(child)) {
                properties = yaml_properties(child)
                body = yaml_block_scalar_text(child, indent + step)
                chunks[++cc] = (i > 1 ? "\n" : "") prefix key ": " (properties == "" ? "" : properties " ") yaml_block_indicator(child) (body == "" ? "" : "\n" body)
                continue
            }
            inline = yaml_inline_node(child)
            if (inline != "") {
                chunks[++cc] = (i > 1 ? "\n" : "") prefix key ": " inline
            } else {
                properties = yaml_properties(child)
                chunks[++cc] = (i > 1 ? "\n" : "") prefix key ":" (properties == "" ? "" : " " properties) "\n" yaml_collection_text(child, indent + step, step)
            }
        }
        return codec_join_chunks(chunks, cc)
    }
    for (i = 1; i <= sequence_count[node]; i++) {
        child = sequence_child[node, i]
        if (yaml_is_block(child)) {
            properties = yaml_properties(child)
            body = yaml_block_scalar_text(child, indent + step)
            chunks[++cc] = (i > 1 ? "\n" : "") prefix "- " (properties == "" ? "" : properties " ") yaml_block_indicator(child) (body == "" ? "" : "\n" body)
            continue
        }
        inline = yaml_inline_node(child)
        if (inline != "") {
            chunks[++cc] = (i > 1 ? "\n" : "") prefix "- " inline
        } else {
            properties = yaml_properties(child)
            if (properties == "") {
                chunks[++cc] = (i > 1 ? "\n" : "") prefix "- " substr(yaml_collection_text(child, indent + 2, step), indent + 3)
            } else {
                chunks[++cc] = (i > 1 ? "\n" : "") prefix "- " properties "\n" yaml_collection_text(child, indent + step, step)
            }
        }
    }
    return codec_join_chunks(chunks, cc)
}

function yaml_node_text(node, indent, step,    inline, properties, body) {
    if (step == "") step = yaml_indent
    if (yaml_is_block(node)) {
        properties = yaml_properties(node)
        body = yaml_block_scalar_text(node, indent + step)
        return (properties == "" ? "" : properties " ") yaml_block_indicator(node) (body == "" ? "" : "\n" body)
    }
    inline = yaml_inline_node(node)
    if (inline != "") {
        return inline
    }
    properties = yaml_properties(node)
    body = yaml_collection_text(node, indent, step)
    return properties == "" ? body : properties "\n" body
}

# A collection can start on its parent's "- " line unless a tag, anchor, or
# comment has to come between them.
function yaml_starts_inline(node, properties,    first) {
    if (properties != "" || yaml_line_comment(node) != "") return 0
    if (node_kind[node] == "mapping") return !(mapping_child[node, 1] in node_key_head_comment)
    return !(sequence_child[node, 1] in node_head_comment)
}

# continued means the caller already printed the first entry's indentation.
function emit_yaml_collection(node, indent, continued,    i, child, inline, properties, key, has_merge, prefix) {
    prefix = continued ? "" : yaml_spaces(indent)
    if (node_kind[node] == "mapping") {
        has_merge = has_any_merge && (node in mapping_has_merge)
        for (i = 1; i <= mapping_count[node]; i++) {
            if (i == 2) prefix = yaml_spaces(indent)
            key = mapping_key[node, i]
            child = mapping_child[node, i]
            if (child in node_key_head_comment) emit_yaml_comment(node_key_head_comment[child], indent)
            if (has_merge && ((node SUBSEP i) in mapping_merge)) {
                printf "%s<<:", prefix
            } else {
                printf "%s%s:", prefix, yaml_key_text(key)
            }
            if (yaml_is_block(child)) {
                properties = yaml_properties(child)
                printf " %s%s%s\n", (properties == "" ? "" : properties " "), yaml_block_indicator(child), yaml_mapping_line_comment(child)
                emit_yaml_block_scalar(child, indent + yaml_indent)
                if (child in node_foot_comment) emit_yaml_comment(node_foot_comment[child], indent)
                if (child in node_head_comment) emit_yaml_comment(node_head_comment[child], indent)
                if (child in node_key_foot_comment) emit_yaml_comment(node_key_foot_comment[child], indent)
                continue
            }
            inline = yaml_inline_node(child)
            if (inline != "") {
                printf " %s%s\n", inline, yaml_mapping_line_comment(child)
            } else {
                properties = yaml_properties(child)
                if (properties != "") {
                    printf " %s", properties
                }
                printf "%s\n", yaml_mapping_line_comment(child)
                emit_yaml_collection(child, indent + yaml_indent)
            }
            if (child in node_foot_comment) emit_yaml_comment(node_foot_comment[child], indent)
            if (child in node_head_comment) emit_yaml_comment(node_head_comment[child], indent)
            if (child in node_key_foot_comment) emit_yaml_comment(node_key_foot_comment[child], indent)
        }
        return
    }
    for (i = 1; i <= sequence_count[node]; i++) {
        if (i == 2) prefix = yaml_spaces(indent)
        child = sequence_child[node, i]
        if (child in node_head_comment) emit_yaml_comment(node_head_comment[child], indent)
        printf "%s-", prefix
        if (yaml_is_block(child)) {
            properties = yaml_properties(child)
            printf " %s%s%s\n", (properties == "" ? "" : properties " "), yaml_block_indicator(child), yaml_line_comment(child)
            emit_yaml_block_scalar(child, indent + yaml_indent)
            if (child in node_foot_comment) emit_yaml_comment(node_foot_comment[child], indent)
            continue
        }
        inline = yaml_inline_node(child)
        if (inline != "") {
            printf " %s%s\n", inline, yaml_line_comment(child)
        } else {
            properties = yaml_properties(child)
            if (yaml_starts_inline(child, properties)) {
                printf " "
                emit_yaml_collection(child, indent + 2, 1)
            } else {
                printf "%s%s\n", (properties == "" ? "" : " " properties), yaml_line_comment(child)
                emit_yaml_collection(child, indent + yaml_indent)
            }
        }
        if (child in node_foot_comment) emit_yaml_comment(node_foot_comment[child], indent)
    }
}

function emit_yaml(node,    inline, properties) {
    if (node in node_head_comment) emit_yaml_comment(node_head_comment[node], 0)
    if (yaml_is_block(node)) {
        properties = yaml_properties(node)
        print (properties == "" ? "" : properties " ") yaml_block_indicator(node) yaml_line_comment(node)
        emit_yaml_block_scalar(node, yaml_indent)
        if (node in node_foot_comment) emit_yaml_comment(node_foot_comment[node], 0)
        return
    }
    inline = yaml_inline_node(node)
    if (inline != "") {
        print inline yaml_line_comment(node)
        if (node in node_foot_comment) emit_yaml_comment(node_foot_comment[node], 0)
        return
    }
    properties = yaml_properties(node)
    if (properties != "") {
        print properties
    }
    emit_yaml_collection(node, 0)
    if (node in node_foot_comment) emit_yaml_comment(node_foot_comment[node], 0)
}

