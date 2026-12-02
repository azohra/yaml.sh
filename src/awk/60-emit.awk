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
        if (!(resolved in mapping_has_merge)) {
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

function json_compact_text(node,    resolved, stack_key, result, i, collection, key) {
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
        result = "["
        for (i = 1; i <= sequence_count[resolved]; i++) {
            if (i > 1) {
                result = result ","
            }
            result = result json_compact_text(sequence_child[resolved, i])
        }
        delete json_stack[stack_key]
        return result "]"
    }
    result = "{"
    if (!(resolved in mapping_has_merge)) {
        for (i = 1; i <= mapping_count[resolved]; i++) {
            if (i > 1) {
                result = result ","
            }
            result = result json_quote(mapping_key[resolved, i]) ":" json_compact_text(mapping_child[resolved, i])
        }
    } else {
        collection = mapping_key_set(resolved)
        for (i = 1; i <= collection_count[collection]; i++) {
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

function json_pretty_text(node, step, level,    resolved, stack_key, result, i, collection, key, child_indent, prefix) {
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
        if (!sequence_count[resolved]) {
            delete json_stack[stack_key]
            return "[]"
        }
        result = "[\n"
        for (i = 1; i <= sequence_count[resolved]; i++) {
            if (i > 1) result = result ",\n"
            result = result child_indent json_pretty_text(sequence_child[resolved, i], step, level + 1)
        }
        delete json_stack[stack_key]
        return result "\n" prefix "]"
    }
    if (!(resolved in mapping_has_merge)) {
        if (!mapping_count[resolved]) {
            delete json_stack[stack_key]
            return "{}"
        }
        result = "{\n"
        for (i = 1; i <= mapping_count[resolved]; i++) {
            if (i > 1) result = result ",\n"
            result = result child_indent json_quote(mapping_key[resolved, i]) ": " json_pretty_text(mapping_child[resolved, i], step, level + 1)
        }
        delete json_stack[stack_key]
        return result "\n" prefix "}"
    }
    collection = mapping_key_set(resolved)
    if (!collection_count[collection]) {
        delete json_stack[stack_key]
        return "{}"
    }
    result = "{\n"
    for (i = 1; i <= collection_count[collection]; i++) {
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

function yaml_properties(node,    result, tag) {
    result = ""
    tag = node_tag[node]
    if (tag != "") {
        if (tag ~ /^tag:yaml.org,2002:/) {
            tag = "!!" substr(tag, length("tag:yaml.org,2002:") + 1)
        } else if (substr(tag, 1, 1) != "!") {
            tag = "!<" tag ">"
        }
        result = tag
    }
    if (node_anchor[node] != "") {
        if (result != "") {
            result = result " "
        }
        result = result "&" node_anchor[node]
    }
    return result
}

function yaml_key_text(key) {
    return presentation_plain_safe(key) ? key : json_quote(key)
}

function yaml_scalar_text(node,    value, properties, lowered, quote) {
    if (node_kind[node] == "alias") {
        return "*" node_value[node]
    }
    properties = yaml_properties(node)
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
    if (node_style[node] == "single") {
        quote = SQ
        gsub(quote, quote quote, value)
        return properties quote value quote
    }
    if ((node_style[node] == "plain" || node_style[node] == "") && presentation_plain_safe(value)) {
        return properties value
    }
    return properties json_quote(value)
}

function yaml_block_indicator(node,    value, trailing) {
    value = node_value[node]
    trailing = 0
    while (length(value) > trailing && substr(value, length(value) - trailing, 1) == "\n") {
        trailing++
    }
    return (node_style[node] == "folded" ? ">" : "|") (trailing == 0 ? "-" : (trailing == 1 ? "" : "+"))
}

function emit_yaml_block_scalar(node, indent,    value, folded, prefix, count, lines, i) {
    value = node_value[node]
    folded = node_style[node] == "folded"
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
    folded = node_style[node] == "folded"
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

function yaml_flow_node(node,    result, i, key, has_merge) {
    if (node_kind[node] == "scalar" || node_kind[node] == "alias") {
        return yaml_scalar_text(node)
    }
    if (node_kind[node] == "sequence") {
        result = "["
        for (i = 1; i <= sequence_count[node]; i++) {
            if (i > 1) result = result ", "
            result = result yaml_flow_node(sequence_child[node, i])
        }
        return result "]"
    }
    has_merge = (node in mapping_has_merge)
    result = "{"
    for (i = 1; i <= mapping_count[node]; i++) {
        if (i > 1) result = result ", "
        key = mapping_key[node, i]
        result = result (has_merge && ((node SUBSEP i) in mapping_merge) ? "<<" : yaml_key_text(key)) ": " yaml_flow_node(mapping_child[node, i])
    }
    return result "}"
}

function yaml_line_comment(node) {
    return (node in node_line_comment) && node_line_comment[node] != "" ? " # " node_line_comment[node] : ""
}

function yaml_mapping_line_comment(node) {
    return (node in node_key_line_comment) && node_key_line_comment[node] != "" ? " # " node_key_line_comment[node] : yaml_line_comment(node)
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
    properties = yaml_properties(node)
    if (properties != "") {
        properties = properties " "
    }
    if (node_kind[node] == "mapping" && mapping_count[node] == 0) {
        return properties "{}"
    }
    if (node_kind[node] == "sequence" && sequence_count[node] == 0) {
        return properties "[]"
    }
    if (node_style[node] == "flow") {
        return properties yaml_flow_node(node)
    }
    return ""
}

function yaml_collection_text(node, indent, step,    i, child, inline, properties, key, prefix, result, has_merge, body) {
    prefix = yaml_spaces(indent)
    result = ""
    if (node_kind[node] == "mapping") {
        has_merge = (node in mapping_has_merge)
        for (i = 1; i <= mapping_count[node]; i++) {
            key = mapping_key[node, i]
            child = mapping_child[node, i]
            if (result != "") result = result "\n"
            key = (has_merge && ((node SUBSEP i) in mapping_merge)) ? "<<" : yaml_key_text(key)
            if (node_kind[child] == "scalar" && (node_style[child] == "literal" || node_style[child] == "folded")) {
                properties = yaml_properties(child)
                body = yaml_block_scalar_text(child, indent + step)
                result = result prefix key ": " (properties == "" ? "" : properties " ") yaml_block_indicator(child) (body == "" ? "" : "\n" body)
                continue
            }
            inline = yaml_inline_node(child)
            if (inline != "") {
                result = result prefix key ": " inline
            } else {
                properties = yaml_properties(child)
                result = result prefix key ":" (properties == "" ? "" : " " properties) "\n" yaml_collection_text(child, indent + step, step)
            }
        }
        return result
    }
    for (i = 1; i <= sequence_count[node]; i++) {
        child = sequence_child[node, i]
        if (result != "") result = result "\n"
        if (node_kind[child] == "scalar" && (node_style[child] == "literal" || node_style[child] == "folded")) {
            properties = yaml_properties(child)
            body = yaml_block_scalar_text(child, indent + step)
            result = result prefix "- " (properties == "" ? "" : properties " ") yaml_block_indicator(child) (body == "" ? "" : "\n" body)
            continue
        }
        inline = yaml_inline_node(child)
        if (inline != "") {
            result = result prefix "- " inline
        } else {
            properties = yaml_properties(child)
            result = result prefix "-" (properties == "" ? "" : " " properties) "\n" yaml_collection_text(child, indent + step, step)
        }
    }
    return result
}

function yaml_node_text(node, indent, step,    inline, properties, body) {
    if (step == "") step = yaml_indent
    if (node_kind[node] == "scalar" && (node_style[node] == "literal" || node_style[node] == "folded")) {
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

function emit_yaml_collection(node, indent,    i, child, inline, properties, key, has_merge, prefix) {
    prefix = yaml_spaces(indent)
    if (node_kind[node] == "mapping") {
        has_merge = (node in mapping_has_merge)
        for (i = 1; i <= mapping_count[node]; i++) {
            key = mapping_key[node, i]
            child = mapping_child[node, i]
            if (child in node_key_head_comment) emit_yaml_comment(node_key_head_comment[child], indent)
            if (has_merge && ((node SUBSEP i) in mapping_merge)) {
                printf "%s<<:", prefix
            } else {
                printf "%s%s:", prefix, yaml_key_text(key)
            }
            if (node_kind[child] == "scalar" && (node_style[child] == "literal" || node_style[child] == "folded")) {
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
        child = sequence_child[node, i]
        if (child in node_head_comment) emit_yaml_comment(node_head_comment[child], indent)
        printf "%s-", prefix
        if (node_kind[child] == "scalar" && (node_style[child] == "literal" || node_style[child] == "folded")) {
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
            if (properties != "") {
                printf " %s", properties
            }
            printf "%s\n", yaml_line_comment(child)
            emit_yaml_collection(child, indent + yaml_indent)
        }
        if (child in node_foot_comment) emit_yaml_comment(node_foot_comment[child], indent)
    }
}

function emit_yaml(node,    inline, properties) {
    if (node in node_head_comment) emit_yaml_comment(node_head_comment[node], 0)
    if (node_kind[node] == "scalar" && (node_style[node] == "literal" || node_style[node] == "folded")) {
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

