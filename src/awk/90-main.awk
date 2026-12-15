BEGIN {
    SQ = sprintf("%c", 39)
    document_index = 0
    codec_initialize()
    expression_dispatch_initialize()
    expression_single_token["."] = "dot"
    expression_single_token["|"] = "pipe"
    expression_single_token["("] = "left_parenthesis"
    expression_single_token[")"] = "right_parenthesis"
    expression_single_token["["] = "left_bracket"
    expression_single_token["]"] = "right_bracket"
    expression_single_token[","] = "comma"
    expression_single_token["{"] = "left_brace"
    expression_single_token["}"] = "right_brace"
    expression_single_token[":"] = "colon"
    expression_single_token["?"] = "question"
    expression_single_token[";"] = "semicolon"
    expression_single_token[">"] = "compare"
    expression_single_token["<"] = "compare"
    expression_single_token["="] = "assign"
    for (single_token_char in expression_single_token) {
        if (expression_single_token[single_token_char] != "compare") {
            expression_token_literal[expression_single_token[single_token_char]] = single_token_char
        }
    }
    expression_codec_kind["@json"] = "to_json"
    expression_codec_kind["@jsond"] = "from_json"
    expression_codec_kind["@yaml"] = "to_yaml"
    expression_codec_kind["@yamld"] = "from_yaml"
    expression_codec_kind["@props"] = "to_props"
    expression_codec_kind["@propsd"] = "from_props"
    expression_codec_kind["@csv"] = "to_csv"
    expression_codec_kind["@csvd"] = "from_csv"
    expression_codec_kind["@tsv"] = "to_tsv"
    expression_codec_kind["@tsvd"] = "from_tsv"
    expression_codec_kind["@toml"] = "to_toml"
    expression_codec_kind["@tomld"] = "from_toml"
    expression_codec_kind["@ini"] = "to_ini"
    expression_codec_kind["@inid"] = "from_ini"
    expression_codec_kind["@xml"] = "to_xml"
    expression_codec_kind["@xmld"] = "from_xml"
    expression_codec_kind["@base64"] = "codec_base64"
    expression_codec_kind["@base64d"] = "codec_base64d"
    expression_codec_kind["@uri"] = "codec_uri"
    expression_codec_kind["@urid"] = "codec_urid"
    expression_codec_kind["@sh"] = "codec_sh"
    parser_table_count = split("length keys kind type to_entries from_entries sort unique flatten reverse " \
        "upcase downcase trim to_string array_to_map split_doc shuffle min max any all add path " \
        "parent root to_number documentindex fileindex filename empty pivot", parser_table_names, " ")
    for (parser_table_index = 1; parser_table_index <= parser_table_count; parser_table_index++) {
        expression_context_kind[parser_table_names[parser_table_index]] = parser_table_names[parser_table_index]
    }
    parser_table_count = split("line column key tag anchor alias style line_comment head_comment foot_comment", parser_table_names, " ")
    for (parser_table_index = 1; parser_table_index <= parser_table_count; parser_table_index++) {
        expression_context_kind[parser_table_names[parser_table_index]] = "node_" parser_table_names[parser_table_index]
    }
    query = ENVIRON["YSH_QUERY_TEXT"]
    if (query == "") {
        query = "."
    }
    if (output_mode == "") {
        output_mode = "value"
    }
    if (input_format == "" || input_format == "auto") input_format = "yaml"
    if (selected_document == "") {
        selected_document = 0
    }
    if (yaml_indent == "") {
        yaml_indent = 2
    }
    if (unwrap_scalar_mode == "") {
        unwrap_scalar_mode = 1
    }
    query_lower = tolower(query)
    need_positions = inplace_mode || explain_mode || output_mode == "line" || output_mode == "ast" || output_mode == "events" || (query_lower ~ /(line|column|key|eval)/)
    need_style = !unwrap_scalar_mode || inplace_mode || explain_mode || output_mode == "yaml" || output_mode == "ast" || output_mode == "events" || (query_lower ~ /(style|yaml|to_string|eval)/)
    need_parent_edge = inplace_mode || explain_mode || (query_lower ~ /(path|key|eval)/)
    readonly_share_safe = !inplace_mode && !explain_mode && !need_positions && !need_parent_edge && \
        patch_file == "" && merge_patch_file == "" && \
        query_lower !~ /(^|[^=!<>])=($|[^=])/ && \
        query_lower !~ /\.\./ && \
        query_lower !~ /(^|[^a-z0-9_])(del|delpaths|setpath|parent|root|path|key|eval|apply_patch|merge_patch|with|anchor|alias|style|comment)([^a-z0-9_]|$)/
    need_scalar_parent = !readonly_share_safe || eval_all_mode
    presentation_possible = 1
    current_input_file_index = input_file_index + 0
    current_input_filename = input_filename
    file_document_offset = 0
    if (combined_files_mode) {
        logical_name_env = ENVIRON["YSH_LOGICAL_FILENAMES"]
        logical_name_count = 0
        if (logical_input_list == "" && logical_name_env != "") {
            logical_name_count = split(logical_name_env, logical_names, "\n")
        }
        for (argument_index = 1; argument_index < ARGC; argument_index++) {
            if (ARGV[argument_index] == "") {
                continue
            }
            declared_file_index = input_file_index + declared_input_file_count
            input_physical_name[declared_file_index] = ARGV[argument_index]
            if (logical_input_list != "") {
                if ((getline logical_input_name < logical_input_list) <= 0) {
                    fail("logical input list is missing an entry")
                }
                input_file_name[declared_file_index] = logical_input_name
            } else if (logical_name_count > 0) {
                if (declared_input_file_count + 1 > logical_name_count) {
                    fail("logical input list is missing an entry")
                }
                input_file_name[declared_file_index] = logical_names[declared_input_file_count + 1]
            } else {
                input_file_name[declared_file_index] = ARGV[argument_index]
            }
            declared_input_file_count++
        }
        if (logical_input_list != "") {
            close(logical_input_list)
        }
        declared_last_input_file_index = input_file_index + declared_input_file_count - 1
    }
}

{
    if (input_format != "yaml") {
        input_byte_count += length($0) + 1
        if (max_input_bytes > 0 && input_byte_count > max_input_bytes) fail("input size limit exceeded (max " max_input_bytes " bytes)")
        codec_input_chunk = codec_input_chunk $0 "\n"
        if (++codec_input_chunk_lines >= 256) {
            codec_input_chunks[++codec_input_chunk_count] = codec_input_chunk
            codec_input_chunk = ""
            codec_input_chunk_lines = 0
        }
        next
    }
    if (combined_files_mode && FNR == 1) {
        next_input_file_index = combined_seen_file ? current_input_file_index + 1 : input_file_index + 0
        while (next_input_file_index <= declared_last_input_file_index && input_physical_name[next_input_file_index] != FILENAME) {
            next_input_file_index++
        }
        if (next_input_file_index > declared_last_input_file_index) {
            fail("could not map combined input file: " FILENAME)
        }
        if (!combined_seen_file) {
            current_input_file_index = next_input_file_index
            current_input_filename = input_file_name[current_input_file_index]
            input_file_start_line[current_input_file_index] = NR
            input_file_has_lines[current_input_file_index] = 1
            file_start_node_count = node_count
            combined_seen_file = 1
        } else {
            input_file_end_line[current_input_file_index] = NR - 1
            if (multiline_scalar_active || multiline_flow_active) {
                fail("a YAML scalar or flow collection cannot span input files")
            }
            if (block_active) {
                flush_block()
            }
            fail_pending_explicit_keys(NR)
            if (!document_has_content[document_index] && document_explicit[document_index]) {
                create_empty_document(NR)
            }
            file_parsed_node_count[current_input_file_index] = node_count - file_start_node_count
            if ((document_index in document_root) || document_explicit[document_index] || document_has_content[document_index]) {
                document_index++
            }
            document_ended = 0
            clear_structure()
            current_input_file_index = next_input_file_index
            current_input_filename = input_file_name[current_input_file_index]
            input_file_start_line[current_input_file_index] = NR
            input_file_has_lines[current_input_file_index] = 1
            file_start_node_count = node_count
            file_document_offset = document_index
        }
    }
    input_byte_count += length($0) + 1
    if (max_input_bytes > 0 && input_byte_count > max_input_bytes) {
        fail("input size limit exceeded (max " max_input_bytes " bytes)")
    }
    if (inplace_mode) {
        raw_input_line[NR] = $0
    }
    if (!block_active && !multiline_scalar_active && !multiline_flow_active &&
        !document_ended && !explicit_key_count && parser_pending_comment == "" && !plain_is_root &&
        match($0, /[^ ]/)) {
        _fpos = RSTART
        _find = _fpos - 1
        if (!(plain_node && _find > plain_base_indent)) {
            if (substr($0, _fpos, 2) == "- ") {
                if (index($0, ":")) {
                    _fcol = 0
                    _fquoted = 0
                    if ($0 ~ /^ *- [A-Za-z0-9_][A-Za-z0-9_.-]*: [A-Za-z0-9_\/.+~-]([A-Za-z0-9_\/.+~=,()@ -]*[A-Za-z0-9_\/.+~=,()@-])?$/) {
                        _fcol = index($0, ": ")
                        _fv = substr($0, _fcol + 2)
                        if (substr(_fv, 1, 2) == "- ") _fcol = 0
                    } else if (!index($0, "\\") && $0 ~ /^ *- [A-Za-z0-9_][A-Za-z0-9_.-]*: "[^"]*"$/) {
                        _fcol = index($0, ": ")
                        _fv = substr($0, _fcol + 3, length($0) - _fcol - 3)
                        _fquoted = 1
                    }
                    if (_fcol) {
                        _fok = 1
                        while (ctx_sp > 0 && ctx_indent[ctx_sp] > _find) {
                            if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                            ctx_sp--
                        }
                        while (list_sp > 0 && list_indent[list_sp] > _find) list_sp--
                        if (list_sp > 0 && list_indent[list_sp] == _find) {
                            _fseq = list_node_stk[list_sp]
                        } else {
                            if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) _fseq = ctx_node[ctx_sp]
                            else if (ctx_sp > 0) _fseq = ctx_node[ctx_sp]
                            else _fseq = (document_index in document_root) ? document_root[document_index] : ensure_root("sequence", NR)
                            if (node_kind[_fseq] == "pending") ensure_container(_fseq, "sequence", NR)
                            else if (node_kind[_fseq] != "sequence") _fok = 0
                        }
                        if (_fok && (!(_fseq in container_entry_indent) || container_entry_indent[_fseq] == _find)) {
                            if (max_nodes > 0 && node_count + 2 > max_nodes) fail("node limit exceeded (max " max_nodes ")")
                            if (max_depth > 0 && node_depth[_fseq] + 2 > max_depth) fail("collection depth limit exceeded (max " max_depth ")")
                            if (list_sp == 0 || list_indent[list_sp] != _find) {
                                container_entry_indent[_fseq] = _find
                                list_indent[++list_sp] = _find
                                list_node_stk[list_sp] = _fseq
                            }
                            _fm = ++node_count
                            node_kind[_fm] = "mapping"
                            node_depth[_fm] = node_depth[_fseq] + 1
                            if (need_positions) {
                                node_line[_fm] = NR
                                node_indent[_fm] = _find
                                node_column[_fm] = _find + 3
                            }
                            if (document_index != file_document_offset) node_document[_fm] = document_index - file_document_offset
                            if (combined_files_mode) { node_file_index[_fm] = current_input_file_index; node_filename[_fm] = current_input_filename }
                            _fe = ++sequence_count[_fseq]
                            sequence_child[_fseq, _fe] = _fm
                            node_parent[_fm] = _fseq
                            if (need_parent_edge) node_parent_edge[_fm] = "index " (_fe - 1)
                            container_entry_indent[_fm] = _find + 2
                            last_fast_map = _fm
                            last_fast_map_indent = _find + 2
                            _fk = substr($0, _fpos + 2, _fcol - _fpos - 2)
                            _fc = ++node_count
                            node_kind[_fc] = "scalar"
                            node_value[_fc] = _fv
                            if (_fquoted) {
                                node_type[_fc] = "string"
                                if (need_style) { node_style[_fc] = "double"; has_any_style = 1 }
                            } else {
                                _fc1 = substr(_fv, 1, 1)
                                if (_fc1 >= "0" && _fc1 <= "9") {
                                    node_type[_fc] = (_fv ~ /^(0|[1-9][0-9]*)$/) ? "int" : scalar_type(_fv, "", _fv)
                                } else if (_fv == "true" || _fv == "false") node_type[_fc] = "bool"
                                else if (_fv == "null" || _fv == "~") node_type[_fc] = "null"
                                else if (_fc1 == "+" || _fc1 == "-" || _fc1 == ".") node_type[_fc] = scalar_type(_fv, "", _fv)
                                else if (length(_fv) <= 5 && index("nNtTfF", _fc1)) node_type[_fc] = scalar_type(_fv, "", _fv)
                                else node_type[_fc] = "string"
                            }
                            if (need_positions) {
                                node_line[_fc] = NR
                                node_indent[_fc] = _find + 2
                                node_column[_fc] = _fcol + 2
                                node_key_column[_fc] = _find + 3
                                node_key_line[_fc] = NR
                            }
                            if (document_index != file_document_offset) node_document[_fc] = document_index - file_document_offset
                            if (combined_files_mode) { node_file_index[_fc] = current_input_file_index; node_filename[_fc] = current_input_filename }
                            mapping_count[_fm] = 1
                            mapping_key[_fm, 1] = _fk
                            mapping_child[_fm, 1] = _fc
                            mapping_direct[_fm, _fk] = _fc
                            if (need_scalar_parent) node_parent[_fc] = _fm
                            if (need_parent_edge || has_any_comment) node_parent_edge[_fc] = "key " _fk
                            if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) ctx_node[ctx_sp] = _fm
                            else { ctx_indent[++ctx_sp] = _find; ctx_node[ctx_sp] = _fm }
                            if (!_fquoted) {
                                ctx_indent[++ctx_sp] = _find + 2
                                ctx_node[ctx_sp] = _fc
                                plain_node = _fc
                                plain_base_indent = _find + 2
                                plain_last_line = NR
                            } else {
                                plain_node = 0
                            }
                            parser_last_content_node = _fc
                            parser_last_content_is_key = 1
                            next
                        }
                    }
                } else {
                    _fquoted = 0
                    _fhit = 0
                    if ($0 ~ /^ *- [A-Za-z0-9_\/.+~]([A-Za-z0-9_\/.+~=,()@ -]*[A-Za-z0-9_\/.+~=,()@-])?$/) {
                        _fv = substr($0, _fpos + 2)
                        _fhit = 1
                    } else if (!index($0, "\\") && $0 ~ /^ *- "[^"]*"$/) {
                        _fv = substr($0, _fpos + 3, length($0) - _fpos - 3)
                        _fquoted = 1
                        _fhit = 1
                    }
                    if (_fhit) {
                        while (ctx_sp > 0 && ctx_indent[ctx_sp] > _find) {
                            if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                            ctx_sp--
                        }
                        while (list_sp > 0 && list_indent[list_sp] > _find) list_sp--
                        if (list_sp > 0 && list_indent[list_sp] == _find) {
                            _fseq = list_node_stk[list_sp]
                            _fok = 2
                        } else {
                            _fok = 1
                            if (ctx_sp > 0) _fseq = ctx_node[ctx_sp]
                            else _fseq = (document_index in document_root) ? document_root[document_index] : ensure_root("sequence", NR)
                            if (node_kind[_fseq] == "pending") ensure_container(_fseq, "sequence", NR)
                            else if (node_kind[_fseq] != "sequence") _fok = 0
                            if (_fok && (_fseq in container_entry_indent) && container_entry_indent[_fseq] != _find) _fok = 0
                            if (_fok) {
                                if (max_depth > 0 && node_depth[_fseq] + 1 > max_depth) fail("collection depth limit exceeded (max " max_depth ")")
                                container_entry_indent[_fseq] = _find
                                list_indent[++list_sp] = _find
                                list_node_stk[list_sp] = _fseq
                            }
                        }
                        if (_fok) {
                            if (max_nodes > 0 && node_count >= max_nodes) fail("node limit exceeded (max " max_nodes ")")
                            _fc = ++node_count
                            node_kind[_fc] = "scalar"
                            node_value[_fc] = _fv
                            if (_fquoted) {
                                node_type[_fc] = "string"
                                if (need_style) { node_style[_fc] = "double"; has_any_style = 1 }
                            } else {
                                _fc1 = substr(_fv, 1, 1)
                                if (_fc1 >= "0" && _fc1 <= "9") {
                                    node_type[_fc] = (_fv ~ /^(0|[1-9][0-9]*)$/) ? "int" : scalar_type(_fv, "", _fv)
                                } else if (_fv == "true" || _fv == "false") node_type[_fc] = "bool"
                                else if (_fv == "null" || _fv == "~") node_type[_fc] = "null"
                                else if (_fc1 == "+" || _fc1 == "-" || _fc1 == ".") node_type[_fc] = scalar_type(_fv, "", _fv)
                                else if (length(_fv) <= 5 && index("nNtTfF", _fc1)) node_type[_fc] = scalar_type(_fv, "", _fv)
                                else node_type[_fc] = "string"
                            }
                            if (need_positions) {
                                node_line[_fc] = NR
                                node_indent[_fc] = _find
                                node_column[_fc] = _find + 3
                            }
                            if (document_index != file_document_offset) node_document[_fc] = document_index - file_document_offset
                            if (combined_files_mode) { node_file_index[_fc] = current_input_file_index; node_filename[_fc] = current_input_filename }
                            _fe = ++sequence_count[_fseq]
                            sequence_child[_fseq, _fe] = _fc
                            if (need_scalar_parent) node_parent[_fc] = _fseq
                            if (need_parent_edge) node_parent_edge[_fc] = "index " (_fe - 1)
                            if (!_fquoted) {
                                if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) ctx_node[ctx_sp] = _fc
                                else { ctx_indent[++ctx_sp] = _find; ctx_node[ctx_sp] = _fc }
                                plain_node = _fc
                                plain_base_indent = _find
                                plain_last_line = NR
                            } else {
                                if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) {
                                    if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                                    ctx_sp--
                                }
                                plain_node = 0
                            }
                            parser_last_content_node = _fc
                            parser_last_content_is_key = 0
                            next
                        }
                    }
                }
            } else if (index($0, ":")) {
                if (substr($0, length($0), 1) == ":") {
                    if ($0 ~ /^ *[A-Za-z0-9_][A-Za-z0-9_.-]*:$/) {
                        _fok = 1
                        while (ctx_sp > 0 && ctx_indent[ctx_sp] > _find) {
                            if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                            ctx_sp--
                        }
                        while (list_sp > 0 && list_indent[list_sp] > _find) list_sp--
                        if (ctx_sp > 0 && ctx_indent[ctx_sp] < _find) _fp = ctx_node[ctx_sp]
                        else if (ctx_sp > 1) _fp = ctx_node[ctx_sp - 1]
                        else _fp = 0
                        if (!_fp) {
                            _fp = (document_index in document_root) ? document_root[document_index] : ensure_root("mapping", NR)
                        }
                        if (node_kind[_fp] == "pending") ensure_container(_fp, "mapping", NR)
                        else if (node_kind[_fp] != "mapping") _fok = 0
                        if (_fok && (!(_fp in container_entry_indent) || container_entry_indent[_fp] == _find)) {
                            _fk = substr($0, _fpos, length($0) - _fpos)
                            _fsk = _fp SUBSEP _fk
                            if (!(_fsk in mapping_direct) && (!has_any_merge || !(_fp in mapping_has_merge) || !(_fsk in mapping_merge_seen))) {
                                if (max_nodes > 0 && node_count >= max_nodes) fail("node limit exceeded (max " max_nodes ")")
                                if (max_depth > 0 && node_depth[_fp] + 1 > max_depth) fail("collection depth limit exceeded (max " max_depth ")")
                                container_entry_indent[_fp] = _find
                                last_fast_map = _fp
                                last_fast_map_indent = _find
                                _fc = ++node_count
                                node_kind[_fc] = "pending"
                                node_depth[_fc] = node_depth[_fp] + 1
                                node_indent[_fc] = _find
                                pending_nodes[++pending_node_count] = _fc
                                if (need_positions) {
                                    node_line[_fc] = NR
                                    node_column[_fc] = length($0) + 1
                                    node_key_column[_fc] = _find + 1
                                    node_key_line[_fc] = NR
                                }
                                if (document_index != file_document_offset) node_document[_fc] = document_index - file_document_offset
                                if (combined_files_mode) { node_file_index[_fc] = current_input_file_index; node_filename[_fc] = current_input_filename }
                                _fe = ++mapping_count[_fp]
                                mapping_key[_fp, _fe] = _fk
                                mapping_child[_fp, _fe] = _fc
                                mapping_direct[_fsk] = _fc
                                node_parent[_fc] = _fp
                                if (need_parent_edge || has_any_comment) node_parent_edge[_fc] = "key " _fk
                                if (list_sp > 0 && list_indent[list_sp] == _find) list_sp--
                                if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) ctx_node[ctx_sp] = _fc
                                else { ctx_indent[++ctx_sp] = _find; ctx_node[ctx_sp] = _fc }
                                plain_node = 0
                                parser_last_content_node = _fc
                                parser_last_content_is_key = 1
                                next
                            }
                        }
                    }
                } else {
                    _fcol = 0
                    _fquoted = 0
                    if ($0 ~ /^ *[A-Za-z0-9_][A-Za-z0-9_.-]*: [A-Za-z0-9_\/.+~-]([A-Za-z0-9_\/.+~=,()@ -]*[A-Za-z0-9_\/.+~=,()@-])?$/) {
                        _fcol = index($0, ": ")
                        _fv = substr($0, _fcol + 2)
                        if (substr(_fv, 1, 2) == "- ") _fcol = 0
                    } else if (!index($0, "\\") && $0 ~ /^ *[A-Za-z0-9_][A-Za-z0-9_.-]*: "[^"]*"$/) {
                        _fcol = index($0, ": ")
                        _fv = substr($0, _fcol + 3, length($0) - _fcol - 3)
                        _fquoted = 1
                    }
                    if (_fcol) {
                        while (ctx_sp > 0 && ctx_indent[ctx_sp] > _find) {
                            if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                            ctx_sp--
                        }
                        while (list_sp > 0 && list_indent[list_sp] > _find) list_sp--
                        if (ctx_sp > 0 && ctx_indent[ctx_sp] < _find) _fp = ctx_node[ctx_sp]
                        else if (ctx_sp > 1) _fp = ctx_node[ctx_sp - 1]
                        else _fp = 0
                        if (_fp && _fp == last_fast_map && _find == last_fast_map_indent) {
                            _fok = 2
                        } else {
                            _fok = 1
                            if (!_fp) {
                                _fp = (document_index in document_root) ? document_root[document_index] : ensure_root("mapping", NR)
                            }
                            if (node_kind[_fp] == "pending") ensure_container(_fp, "mapping", NR)
                            else if (node_kind[_fp] != "mapping") _fok = 0
                            if (_fok && (_fp in container_entry_indent) && container_entry_indent[_fp] != _find) _fok = 0
                            if (_fok) {
                                if (max_depth > 0 && node_depth[_fp] + 1 > max_depth) fail("collection depth limit exceeded (max " max_depth ")")
                                container_entry_indent[_fp] = _find
                                last_fast_map = _fp
                                last_fast_map_indent = _find
                            }
                        }
                        if (_fok) {
                            _fk = substr($0, _fpos, _fcol - _fpos)
                            _fsk = _fp SUBSEP _fk
                            if (!(_fsk in mapping_direct) && (!has_any_merge || !(_fp in mapping_has_merge) || !(_fsk in mapping_merge_seen))) {
                                if (max_nodes > 0 && node_count >= max_nodes) fail("node limit exceeded (max " max_nodes ")")
                                _fc = ++node_count
                                node_kind[_fc] = "scalar"
                                node_value[_fc] = _fv
                                if (_fquoted) {
                                    node_type[_fc] = "string"
                                    if (need_style) { node_style[_fc] = "double"; has_any_style = 1 }
                                } else {
                                    _fc1 = substr(_fv, 1, 1)
                                    if (_fc1 >= "0" && _fc1 <= "9") {
                                        node_type[_fc] = (_fv ~ /^(0|[1-9][0-9]*)$/) ? "int" : scalar_type(_fv, "", _fv)
                                    } else if (_fv == "true" || _fv == "false") node_type[_fc] = "bool"
                                    else if (_fv == "null" || _fv == "~") node_type[_fc] = "null"
                                    else if (_fc1 == "+" || _fc1 == "-" || _fc1 == ".") node_type[_fc] = scalar_type(_fv, "", _fv)
                                    else if (length(_fv) <= 5 && index("nNtTfF", _fc1)) node_type[_fc] = scalar_type(_fv, "", _fv)
                                    else node_type[_fc] = "string"
                                }
                                if (need_positions) {
                                    node_line[_fc] = NR
                                    node_indent[_fc] = _find
                                    node_column[_fc] = _fcol + 2
                                    node_key_column[_fc] = _find + 1
                                    node_key_line[_fc] = NR
                                }
                                if (document_index != file_document_offset) node_document[_fc] = document_index - file_document_offset
                                if (combined_files_mode) { node_file_index[_fc] = current_input_file_index; node_filename[_fc] = current_input_filename }
                                _fe = ++mapping_count[_fp]
                                mapping_key[_fp, _fe] = _fk
                                mapping_child[_fp, _fe] = _fc
                                mapping_direct[_fsk] = _fc
                                if (need_scalar_parent) node_parent[_fc] = _fp
                                if (need_parent_edge || has_any_comment) node_parent_edge[_fc] = "key " _fk
                                if (list_sp > 0 && list_indent[list_sp] == _find) list_sp--
                                if (!_fquoted) {
                                    if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) ctx_node[ctx_sp] = _fc
                                    else { ctx_indent[++ctx_sp] = _find; ctx_node[ctx_sp] = _fc }
                                    plain_node = _fc
                                    plain_base_indent = _find
                                    plain_last_line = NR
                                } else {
                                    if (ctx_sp > 0 && ctx_indent[ctx_sp] == _find) {
                                        if (ctx_node[ctx_sp] == plain_node) plain_node = 0
                                        ctx_sp--
                                    }
                                    plain_node = 0
                                }
                                parser_last_content_node = _fc
                                parser_last_content_is_key = 1
                                next
                            }
                        }
                    }
                }
            }
        }
    }
    yaml_feed_line($0, NR, 1)
}

END {
    if (!exit_status && multiline_scalar_active) {
        print "Error: unclosed quoted scalar on line " multiline_scalar_line > "/dev/stderr"
        exit_status = 1
    }
    if (!exit_status && multiline_flow_active) {
        print "Error: unclosed multiline flow collection on line " multiline_flow_line > "/dev/stderr"
        exit_status = 1
    }
    if (!exit_status && input_format != "yaml") {
        if (codec_input_chunk != "") {
            codec_input_chunks[++codec_input_chunk_count] = codec_input_chunk
            codec_input_chunk = ""
        }
        codec_input_buffer = codec_join_chunks(codec_input_chunks, codec_input_chunk_count)
        document_index = 0
        if (input_format == "json") set_document_root(codec_json_decode(codec_input_buffer))
        else if (input_format == "toml") set_document_root(codec_toml_decode(codec_input_buffer))
        else if (input_format == "ini") set_document_root(codec_ini_decode(codec_input_buffer))
        else if (input_format == "xml") set_document_root(codec_xml_decode(codec_input_buffer))
        else fail("unsupported input format: " input_format)
    } else if (!exit_status) {
        if (combined_files_mode && combined_seen_file) {
            input_file_end_line[current_input_file_index] = NR
        }
        flush_block()
        parser_flush_pending_foot()
        fail_pending_explicit_keys(NR + 1)
    }
    if (!exit_status && document_directive_pending[document_index]) {
        print "Error: directive requires a following document" > "/dev/stderr"
        exit_status = 1
    }
    if (!exit_status) {
        if (null_input_mode && !(0 in document_root) && node_count == 0) {
            document_index = 0
            create_empty_document(1)
        } else if (document_explicit[document_index] && !document_has_content[document_index]) {
            create_empty_document(NR + 1)
        }
        if (combined_files_mode && combined_seen_file) {
            file_parsed_node_count[current_input_file_index] = node_count - file_start_node_count
        }
        finalize_nodes(1)
        validate_aliases(1)
        validate_merges(1)
        parsed_node_count = node_count
        if (inplace_mode && transaction_batch_mode) {
            output_transaction_files(query)
        } else if (inplace_mode) {
            transform_all_documents(query, "")
            source_edit_compile(1, NR, 0)
            if (preserve_only_mode && !presentation_possible) {
                fail("preserve-only edit would produce overlapping source edits")
            }
            if (presentation_possible) {
                emit_preserved_input(1, NR)
            } else {
                emit_all_yaml_documents("")
            }
        } else if (eval_all_mode) {
            output_eval_all(query, output_mode)
        } else if (batch_files_mode) {
            output_batch_files(query, output_mode)
        } else if (all_documents_mode) {
            for (selected_document_cursor = 0; selected_document_cursor <= document_index; selected_document_cursor++) {
                if (selected_document_cursor in document_root) {
                    output_result(selected_document_cursor, query, output_mode)
                }
            }
        } else {
            output_result(selected_document + 0, query, output_mode)
        }
        if (explain_mode && !transaction_batch_mode) {
            output_explain()
        }
        if (exit_status_mode && (batch_files_mode ? batch_files_exit_status : (!final_result_count || !final_result_truthy))) {
            exit_status = 1
        }
    }
    exit exit_status
}
