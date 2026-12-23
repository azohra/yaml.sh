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
    need_style = !unwrap_scalar_mode || inplace_mode || explain_mode || output_mode == "yaml" || (output_mode == "value" && input_format != "json") || output_mode == "ast" || output_mode == "events" || (query_lower ~ /(style|yaml|to_string|eval)/)
    need_parent_edge = inplace_mode || explain_mode || (query_lower ~ /(path|key|eval)/)
    readonly_share_safe = !inplace_mode && !explain_mode && !need_positions && !need_parent_edge && \
        patch_file == "" && merge_patch_file == "" && \
        query_lower !~ /(^|[^=!<>])=($|[^=])/ && \
        query_lower !~ /\.\./ && \
        query_lower !~ /(^|[^a-z0-9_])(del|delpaths|setpath|parent|root|path|key|eval|apply_patch|merge_patch|with|explode|sort_keys|anchor|alias|style|comment)([^a-z0-9_]|$)/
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
    if (!parse_common_line($0, NR)) yaml_feed_line($0, NR, 1)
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
            validate_written_aliases("")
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
