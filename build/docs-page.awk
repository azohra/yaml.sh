#!/usr/bin/awk -f

function esc(value,    out) {
    out = value
    gsub(/&/, "\\&amp;", out)
    gsub(/</, "\\&lt;", out)
    gsub(/>/, "\\&gt;", out)
    gsub(/"/, "\\&quot;", out)
    return out
}

function trim(value) {
    sub(/^[[:space:]]+/, "", value)
    sub(/[[:space:]]+$/, "", value)
    return value
}

function fail(message) {
    printf "%s:%d: %s\n", FILENAME, FNR, message > "/dev/stderr"
    failed = 1
    exit 1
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

function doc_url(url,    name, anchor) {
    if (url ~ /^(https?:|mailto:|#|\/)/) return url
    if (url !~ /\.md(#[^ ]*)?$/) return url
    anchor = ""
    if (index(url, "#")) {
        anchor = substr(url, index(url, "#"))
        url = substr(url, 1, index(url, "#") - 1)
    }
    name = url
    sub(/^.*\//, "", name)
    sub(/\.md$/, "", name)
    if (name == "README") return "/docs/" anchor
    return "/docs/" name "/" anchor
}

function inline(value,    out, before, code, after, token, left, middle, right, end_at, url, label, n, k) {
    out = esc(value)
    for (k in inline_code) delete inline_code[k]
    inline_code_count = 0
    while (match(out, /`[^`]+`/)) {
        before = substr(out, 1, RSTART - 1)
        code = substr(out, RSTART + 1, RLENGTH - 2)
        after = substr(out, RSTART + RLENGTH)
        token = "@@YSHCODE" ++inline_code_count "@@"
        inline_code[inline_code_count] = "<code>" code "</code>"
        out = before token after
    }
    while (match(out, /\[[^]]+\]\([^)]+\)/)) {
        before = substr(out, 1, RSTART - 1)
        middle = substr(out, RSTART + 1, RLENGTH - 2)
        after = substr(out, RSTART + RLENGTH)
        end_at = index(middle, "](")
        label = substr(middle, 1, end_at - 1)
        url = substr(middle, end_at + 2)
        out = before "<a href=\"" doc_url(url) "\">" label "</a>" after
    }
    while (match(out, /\*\*[^*]+\*\*/)) {
        left = substr(out, 1, RSTART - 1)
        middle = substr(out, RSTART + 2, RLENGTH - 4)
        right = substr(out, RSTART + RLENGTH)
        out = left "<strong>" middle "</strong>" right
    }
    for (n = 1; n <= inline_code_count; n++) {
        token = "@@YSHCODE" n "@@"
        while ((left = index(out, token)) > 0) {
            out = substr(out, 1, left - 1) inline_code[n] substr(out, left + length(token))
        }
    }
    return out
}

function close_paragraph() {
    if (paragraph != "") {
        print "          <p>" inline(paragraph) "</p>"
        paragraph = ""
    }
}

function close_list() {
    if (list_type != "") {
        print "          </" list_type ">"
        list_type = ""
    }
}

function table_cells(row, cells,    count, cleaned, cell, ch, i, in_code, key) {
    cleaned = row
    sub(/^\|[[:space:]]*/, "", cleaned)
    sub(/[[:space:]]*\|$/, "", cleaned)
    for (key in cells) delete cells[key]
    count = 1
    cell = ""
    in_code = 0
    for (i = 1; i <= length(cleaned); i++) {
        ch = substr(cleaned, i, 1)
        if (ch == "`") {
            in_code = !in_code
            cell = cell ch
        } else if (ch == "\\" && substr(cleaned, i + 1, 1) == "|") {
            cell = cell "|"
            i++
        } else if (ch == "|" && !in_code) {
            cells[count++] = cell
            cell = ""
        } else {
            cell = cell ch
        }
    }
    cells[count] = cell
    return count
}

function render_table(    cell_count, cells, r, c, k) {
    if (table_count < 2) {
        for (k in table_line) delete table_line[k]
        table_count = 0
        return
    }
    if (table_line[2] !~ /^\|[[:space:]:|-]+\|?$/) {
        printf "%s: invalid table delimiter row: %s\n", FILENAME, table_line[2] > "/dev/stderr"
        failed = 1
        exit 1
    }
    cell_count = table_cells(table_line[1], cells)
    print "          <div class=\"table-wrap" (cell_count >= 4 ? " table-wide" : "") "\"><table>"
    print "            <thead><tr>"
    for (c = 1; c <= cell_count; c++) print "              <th>" inline(trim(cells[c])) "</th>"
    print "            </tr></thead>"
    print "            <tbody>"
    for (r = 3; r <= table_count; r++) {
        cell_count = table_cells(table_line[r], cells)
        print "              <tr>"
        for (c = 1; c <= cell_count; c++) print "                <td>" inline(trim(cells[c])) "</td>"
        print "              </tr>"
    }
    print "            </tbody>"
    print "          </table></div>"
    for (k in table_line) delete table_line[k]
    table_count = 0
}

function close_blocks() {
    close_paragraph()
    close_list()
    if (table_count) render_table()
}

function load_manifest(    i, n, rows, parts, slug) {
    n = split(page_manifest, rows, ";")
    m_count = 0
    cur_idx = 0
    for (i = 1; i <= n; i++) {
        if (rows[i] == "") continue
        if (split(rows[i], parts, "|") != 3) {
            printf "docs-page.awk: invalid manifest entry: %s\n", rows[i] > "/dev/stderr"
            failed = 1
            exit 1
        }
        m_count++
        slug = parts[2] == "README" ? "index" : parts[2]
        m_group[m_count] = parts[1]
        m_slug[m_count] = slug
        m_url[m_count] = slug == "index" ? "/docs/" : "/docs/" slug "/"
        m_label[m_count] = parts[3]
        if (slug == page_slug) cur_idx = m_count
    }
    if (m_count == 0) {
        printf "docs-page.awk: page_manifest is required\n" > "/dev/stderr"
        failed = 1
        exit 1
    }
    if (cur_idx == 0) {
        printf "docs-page.awk: page_slug not found in page_manifest: %s\n", page_slug > "/dev/stderr"
        failed = 1
        exit 1
    }
}

function group_id(prefix, label,    id) {
    id = tolower(label)
    gsub(/[^[:alnum:]]+/, "-", id)
    gsub(/^-+|-+$/, "", id)
    return prefix "-" id
}

function nav_link(slug, url, label,    current) {
    current = slug == page_slug ? " aria-current=\"page\"" : ""
    print "              <li><a href=\"" url "\"" current ">" esc(label) "</a></li>"
}

function print_nav(id_prefix,    i, grp, gid) {
    grp = ""
    for (i = 1; i <= m_count; i++) {
        if (m_group[i] != grp) {
            if (grp != "") {
                print "            </ul>"
                print "          </section>"
            }
            grp = m_group[i]
            gid = group_id(id_prefix, grp)
            print "          <section class=\"nav-group\" aria-labelledby=\"" gid "\">"
            print "            <p class=\"nav-title\" id=\"" gid "\">" esc(grp) "</p>"
            print "            <ul>"
        }
        nav_link(m_slug[i], m_url[i], m_label[i])
    }
    if (grp != "") {
        print "            </ul>"
        print "          </section>"
    }
}

function print_header(    canonical_url, og_title, og_desc) {
    canonical_url = "https://yaml.azohra.com" (page_slug == "index" ? "/docs/" : "/docs/" page_slug "/")
    og_title = esc(page_title) " · YAML.sh"
    og_desc = esc(page_description)
    print "<!doctype html>"
    print "<html lang=\"en\">"
    print "<head>"
    print "  <meta charset=\"utf-8\">"
    print "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
    print "  <meta name=\"description\" content=\"" og_desc "\">"
    print "  <meta name=\"theme-color\" content=\"#101410\">"
    print "  <meta property=\"og:type\" content=\"website\">"
    print "  <meta property=\"og:url\" content=\"" canonical_url "\">"
    print "  <meta property=\"og:title\" content=\"" og_title "\">"
    print "  <meta property=\"og:description\" content=\"" og_desc "\">"
    print "  <meta property=\"og:image\" content=\"https://yaml.azohra.com/og.png\">"
    print "  <meta property=\"og:image:width\" content=\"1200\">"
    print "  <meta property=\"og:image:height\" content=\"630\">"
    print "  <meta property=\"og:image:alt\" content=\"YAML.sh — YAML in shell. No, really.\">"
    print "  <meta name=\"twitter:card\" content=\"summary_large_image\">"
    print "  <meta name=\"twitter:title\" content=\"" og_title "\">"
    print "  <meta name=\"twitter:description\" content=\"" og_desc "\">"
    print "  <meta name=\"twitter:image\" content=\"https://yaml.azohra.com/og.png\">"
    print "  <link rel=\"canonical\" href=\"" canonical_url "\">"
    print "  <link rel=\"icon\" type=\"image/svg+xml\" href=\"/favicon.svg\">"
    print "  <link rel=\"icon\" href=\"/favicon.ico\" sizes=\"any\">"
    print "  <link rel=\"stylesheet\" href=\"/css/base.css?v=5.0\">"
    print "  <link rel=\"stylesheet\" href=\"/docs/docs.css?v=5.0\">"
    print "  <script src=\"/docs/docs.js?v=5.0\" defer></script>"
    print "  <title>" esc(page_title) " · YAML.sh docs</title>"
    print "</head>"
    print "<body>"
    print "  <a class=\"skip-link\" href=\"#content\">Skip to content</a>"
    print "  <header class=\"site-header\">"
    print "    <div class=\"site-header-inner\">"
    print "      <div class=\"brand-group\">"
    print "        <a class=\"brand\" href=\"/\">"
    print "          <span class=\"brand-mark\" aria-hidden=\"true\">Y</span>"
    print "          <span class=\"brand-name\">YAML<span class=\"brand-ext\">.sh</span></span>"
    print "        </a>"
    print "      </div>"
    print "      <nav class=\"site-nav\" aria-label=\"Primary\">"
    print "        <button class=\"nav-search\" type=\"button\" data-search-open>Search</button>"
    print "        <a href=\"/story/\">Story</a>"
    print "        <a href=\"/docs/\" aria-current=\"page\">Docs</a>"
    print "        <a href=\"https://github.com/azohra/yaml.sh\">GitHub</a>"
    print "        <a class=\"nav-cta\" href=\"/docs/getting-started/\">Install</a>"
    print "      </nav>"
    print "    </div>"
    print "  </header>"
    print "  <details class=\"mobile-docs\"><summary>Browse documentation</summary><nav aria-label=\"Documentation sections\">"
    print_nav("mobile-nav")
    print "  </nav></details>"
    print "  <div class=\"docs-shell\">"
    print "    <aside class=\"docs-nav\">"
    print "      <button class=\"search-trigger\" type=\"button\" data-search-open><span>Search docs</span><kbd>/</kbd></button>"
    print "      <nav aria-label=\"Documentation\">"
    print_nav("sidebar-nav")
    print "      </nav>"
    print "      <p class=\"nav-foot\">One file. <code>/bin/sh</code> + AWK.</p>"
    print "    </aside>"
    print "    <main id=\"content\" class=\"doc-content\">"
    print "      <article>"
}

function print_page_turn(    out) {
    out = "      <nav class=\"page-turn\" aria-label=\"Page navigation\">"
    if (cur_idx > 1) {
        out = out "<a class=\"page-prev\" href=\"" m_url[cur_idx - 1] "\" rel=\"prev\"><span>Previous</span><strong>← " esc(m_label[cur_idx - 1]) "</strong></a>"
    }
    if (cur_idx < m_count) {
        out = out "<a class=\"page-next\" href=\"" m_url[cur_idx + 1] "\" rel=\"next\"><span>Next</span><strong>" esc(m_label[cur_idx + 1]) " →</strong></a>"
    }
    out = out "</nav>"
    print out
}

BEGIN {
    load_manifest()
    print_header()
}

{
    line = $0
    sub(/\r$/, "", line)

    if (in_code) {
        if (line ~ /^```/) {
            print "</code></pre>"
            print "          </div>"
            in_code = 0
        } else {
            print esc(line)
        }
        next
    }

    if (line ~ /^####/) fail("heading deeper than ### is not supported")
    if (line ~ /^!\[/) fail("image syntax is not supported")
    if (line ~ /^[[:space:]]+[-*][[:space:]]/) fail("indented list items are not supported")
    if (line ~ /^---+$/) fail("thematic breaks are not supported")

    if (line ~ /^```/) {
        close_blocks()
        language = substr(line, 4)
        if (language == "") language = "text"
        print "          <div class=\"code-block\">"
        print "            <div class=\"code-head\"><span>" esc(language) "</span><button type=\"button\" data-copy>Copy</button></div>"
        printf "            <pre><code class=\"language-%s\">", esc(language)
        in_code = 1
        next
    }

    if (line ~ /^\|/) {
        close_paragraph()
        close_list()
        table_line[++table_count] = line
        next
    } else if (table_count) {
        render_table()
    }

    if (line == "") {
        close_paragraph()
        close_list()
        next
    }

    if (line ~ /^###? / || line ~ /^# /) {
        close_blocks()
        level = 1
        while (substr(line, level, 1) == "#") level++
        level--
        heading = substr(line, level + 2)
        id = slugify(heading)
        if (level == 1) {
            print "          <h1 id=\"" id "\">" inline(heading) "</h1>"
        } else {
            print "          <h" level " id=\"" id "\"><a href=\"#" id "\">" inline(heading) "<span class=\"anchor-mark\" aria-hidden=\"true\">#</span></a></h" level ">"
            if (level <= 3) {
                toc_level[++toc_count] = level
                toc_id[toc_count] = id
                toc_label[toc_count] = heading
            }
        }
        next
    }

    if (line ~ /^> /) {
        close_blocks()
        print "          <blockquote><p>" inline(substr(line, 3)) "</p></blockquote>"
        next
    }

    if (line ~ /^- /) {
        close_paragraph()
        if (list_type != "ul") {
            close_list()
            list_type = "ul"
            print "          <ul>"
        }
        print "            <li>" inline(substr(line, 3)) "</li>"
        next
    }

    if (line ~ /^[0-9]+\. /) {
        close_paragraph()
        if (list_type != "ol") {
            close_list()
            list_type = "ol"
            print "          <ol>"
        }
        item = line
        sub(/^[0-9]+\. /, "", item)
        print "            <li>" inline(item) "</li>"
        next
    }

    close_list()
    paragraph = paragraph == "" ? line : paragraph " " line
}

END {
    if (failed) exit 1
    if (in_code) {
        printf "%s: unterminated code fence at end of file\n", FILENAME > "/dev/stderr"
        exit 1
    }
    close_blocks()
    print "      </article>"
    print_page_turn()
    print "    </main>"
    print "    <aside class=\"page-nav\" aria-label=\"On this page\">"
    if (toc_count) {
        print "      <strong>On this page</strong>"
        print "      <ol>"
        for (i = 1; i <= toc_count; i++) print "        <li class=\"level-" toc_level[i] "\"><a href=\"#" toc_id[i] "\">" inline(toc_label[i]) "</a></li>"
        print "      </ol>"
    }
    print "      <a class=\"edit-link\" href=\"https://github.com/azohra/yaml.sh/edit/main/_static/_www/docs/" (page_slug == "index" ? "README" : page_slug) ".md\">Edit this page</a>"
    print "    </aside>"
    print "  </div>"
    print "  <dialog class=\"search-dialog\" data-search-dialog>"
    print "    <form method=\"dialog\" class=\"search-box\"><label for=\"docs-search\">Search the docs</label><button value=\"close\" aria-label=\"Close search\">×</button><input id=\"docs-search\" type=\"search\" autocomplete=\"off\" placeholder=\"Try “merge files” or “envsubst”\"><div class=\"search-results\" aria-live=\"polite\"></div><p><kbd>↑</kbd><kbd>↓</kbd> move <kbd>enter</kbd> open <kbd>esc</kbd> close</p></form>"
    print "  </dialog>"
    print "  <footer class=\"site-footer\">"
    print "    <div class=\"site-footer-inner\">"
    print "      <div class=\"footer-brand\">"
    print "        <a class=\"brand\" href=\"/\"><span class=\"brand-mark\" aria-hidden=\"true\">Y</span><span class=\"brand-name\">YAML<span class=\"brand-ext\">.sh</span></span></a>"
    print "        <p>YAML in shell. No, really.</p>"
    print "      </div>"
    print "      <div class=\"footer-links\">"
    print "        <a href=\"/story/\">Story</a>"
    print "        <a href=\"/docs/\">Docs</a>"
    print "        <a href=\"https://github.com/azohra/yaml.sh\">Source</a>"
    print "        <a href=\"https://github.com/azohra/yaml.sh/blob/main/CONTRIBUTING.md\">Contribute</a>"
    print "      </div>"
    print "    </div>"
    print "  </footer>"
    print "</body>"
    print "</html>"
}
