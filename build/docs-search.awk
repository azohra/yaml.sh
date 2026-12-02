#!/usr/bin/awk -f

function init_escapes(    i) {
    for (i = 1; i < 32; i++) {
        ctrl_escape[sprintf("%c", i)] = sprintf("\\u%04x", i)
    }
    ctrl_escape[sprintf("%c", 8)] = "\\b"
    ctrl_escape[sprintf("%c", 12)] = "\\f"
}

function json_escape(value,    out, i, char) {
    out = ""
    for (i = 1; i <= length(value); i++) {
        char = substr(value, i, 1)
        if (char == "\\") out = out "\\\\"
        else if (char == "\"") out = out "\\\""
        else if (char == "\r") continue
        else if (char == "\n") out = out "\\n"
        else if (char == "\t") out = out "\\t"
        else if (char in ctrl_escape) out = out ctrl_escape[char]
        else out = out char
    }
    return out
}

function trim(value) {
    sub(/^[[:space:]]+/, "", value)
    sub(/[[:space:]]+$/, "", value)
    return value
}

function slugify(value,    slug, base_slug) {
    slug = tolower(value)
    gsub(/<[^>]+>/, "", slug)
    gsub(/`/, "", slug)
    gsub(/[^[:alnum:]_-]+/, "-", slug)
    gsub(/^-+|-+$/, "", slug)
    if (slug == "") slug = "section"
    base_slug = slug
    if (slug_seen[base_slug]++) slug = base_slug "-" slug_seen[base_slug]
    return slug
}

function table_row_plain(row,    cleaned, out, i, ch, in_backtick) {
    cleaned = row
    sub(/^\|[[:space:]]*/, "", cleaned)
    sub(/[[:space:]]*\|$/, "", cleaned)
    out = ""
    in_backtick = 0
    for (i = 1; i <= length(cleaned); i++) {
        ch = substr(cleaned, i, 1)
        if (ch == "`") {
            in_backtick = !in_backtick
            out = out ch
        } else if (ch == "\\" && substr(cleaned, i + 1, 1) == "|") {
            out = out "|"
            i++
        } else if (ch == "|" && !in_backtick) {
            out = out " "
        } else {
            out = out ch
        }
    }
    return out
}

function plain(value,    before, link, after, split_at) {
    while (match(value, /\[[^]]+\]\([^)]+\)/)) {
        before = substr(value, 1, RSTART - 1)
        link = substr(value, RSTART + 1, RLENGTH - 2)
        after = substr(value, RSTART + RLENGTH)
        split_at = index(link, "](")
        value = before substr(link, 1, split_at - 1) after
    }
    sub(/^#+[[:space:]]*/, "", value)
    sub(/^([-*>] |[0-9]+\. )/, "", value)
    gsub(/```[^`]*/, " ", value)
    gsub(/`/, "", value)
    gsub(/\*\*/, "", value)
    gsub(/[[:space:]]+/, " ", value)
    return trim(value)
}

function append_text(chunk) {
    if (chunk == "") return
    if (text == "") text = chunk
    else text = text " " chunk
}

function emit_section(    slug, url, item) {
    if (current_file == "") return
    slug = current_file
    sub(/^.*\//, "", slug)
    sub(/\.md$/, "", slug)
    url = slug == "README" ? "/docs/" : "/docs/" slug "/"
    if (section_anchor != "") url = url "#" section_anchor
    item = "  {\"title\":\"" json_escape(title) "\",\"section\":\"" json_escape(section_heading) "\",\"url\":\"" url "\",\"text\":\"" json_escape(trim(text)) "\"}"
    if (emitted++) printf ",\n"
    printf "%s", item
}

function start_page(file,    k) {
    emit_section()
    for (k in slug_seen) delete slug_seen[k]
    current_file = file
    title = ""
    section_heading = ""
    section_anchor = ""
    text = ""
    in_code = 0
}

BEGIN {
    init_escapes()
    print "["
}

FNR == 1 {
    start_page(FILENAME)
}

{
    line = $0
    sub(/\r$/, "", line)

    if (line ~ /^```/) {
        in_code = !in_code
        next
    }

    if (in_code) {
        gsub(/[[:space:]]+/, " ", line)
        append_text(trim(line))
        next
    }

    if (line ~ /^\|[[:space:]:|-]+\|?$/) next

    if (line ~ /^# /) {
        raw_heading = substr(line, 3)
        if (title == "") title = plain(raw_heading)
        slugify(raw_heading)
        next
    }

    if (line ~ /^## /) {
        emit_section()
        raw_heading = substr(line, 4)
        section_heading = plain(raw_heading)
        section_anchor = slugify(raw_heading)
        text = ""
        next
    }

    if (line ~ /^### /) {
        raw_heading = substr(line, 5)
        slugify(raw_heading)
        append_text(plain(raw_heading))
        next
    }

    if (line ~ /^\|/) line = table_row_plain(line)
    line = plain(line)
    if (line != "" && line !~ /^---+$/) append_text(line)
}

END {
    emit_section()
    print "\n]"
}
