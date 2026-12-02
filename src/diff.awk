function remember(type, value) {
    diff_count++
    diff_type[diff_count] = type
    diff_text[diff_count] = value
}

function fallback_slice(prefix, mid_old, mid_new,    i) {
    for (i = 1; i <= mid_old; i++) remember("-", old_line[prefix + i])
    for (i = 1; i <= mid_new; i++) remember("+", new_line[prefix + i])
}

function myers_slice(prefix, mid_old, mid_new,    maximum, d, k, x, y, previous_k, previous_x, previous_y, done, distance, i, frontier, trace, reverse_type, reverse_text, reverse_count) {
    maximum = mid_old + mid_new
    frontier[1] = 0
    for (d = 0; d <= maximum; d++) {
        # Bound the trace table. Large rewrites use the exact prefix/suffix fallback.
        if (d > 256) return 0
        for (k = -d; k <= d; k += 2) {
            if (k == -d || (k != d && frontier[k - 1] < frontier[k + 1])) {
                x = frontier[k + 1]
            } else {
                x = frontier[k - 1] + 1
            }
            y = x - k
            while (x < mid_old && y < mid_new && old_line[prefix + x + 1] == new_line[prefix + y + 1]) {
                x++
                y++
            }
            frontier[k] = x
            trace[d, k] = x
            if (x >= mid_old && y >= mid_new) {
                distance = d
                done = 1
                break
            }
        }
        if (done) break
    }
    if (!done) return 0
    x = mid_old
    y = mid_new
    reverse_count = 0
    for (d = distance; d > 0; d--) {
        k = x - y
        if (k == -d || (k != d && trace[d - 1, k - 1] < trace[d - 1, k + 1])) {
            previous_k = k + 1
        } else {
            previous_k = k - 1
        }
        previous_x = trace[d - 1, previous_k]
        previous_y = previous_x - previous_k
        while (x > previous_x && y > previous_y) {
            reverse_type[++reverse_count] = " "
            reverse_text[reverse_count] = old_line[prefix + x]
            x--
            y--
        }
        if (x == previous_x) {
            reverse_type[++reverse_count] = "+"
            reverse_text[reverse_count] = new_line[prefix + y]
            y--
        } else {
            reverse_type[++reverse_count] = "-"
            reverse_text[reverse_count] = old_line[prefix + x]
            x--
        }
    }
    while (x > 0 && y > 0) {
        reverse_type[++reverse_count] = " "
        reverse_text[reverse_count] = old_line[prefix + x]
        x--
        y--
    }
    while (x > 0) {
        reverse_type[++reverse_count] = "-"
        reverse_text[reverse_count] = old_line[prefix + x--]
    }
    while (y > 0) {
        reverse_type[++reverse_count] = "+"
        reverse_text[reverse_count] = new_line[prefix + y--]
    }
    for (i = reverse_count; i >= 1; i--) remember(reverse_type[i], reverse_text[i])
    return 1
}

function emit_hunk(start, finish,    i, old_start, new_start, old_size, new_size, missing_eol) {
    old_start = diff_old_line[start]
    new_start = diff_new_line[start]
    old_size = 0
    new_size = 0
    for (i = start; i <= finish; i++) {
        if (diff_type[i] != "+") old_size++
        if (diff_type[i] != "-") new_size++
    }
    if (!old_size) old_start--
    if (!new_size) new_start--
    printf "@@ -%d,%d +%d,%d @@\n", old_start, old_size, new_start, new_size
    for (i = start; i <= finish; i++) {
        print diff_type[i] diff_text[i]
        missing_eol = 0
        if (diff_type[i] != "+" && diff_old_line[i] == old_count && !old_has_eol) {
            missing_eol = 1
        }
        if (diff_type[i] != "-" && diff_new_line[i] == new_count && !new_has_eol) {
            missing_eol = 1
        }
        if (missing_eol) print "\\ No newline at end of file"
    }
}

FILENAME == ARGV[1] { old_line[++old_count] = $0; next }
FILENAME == ARGV[2] { new_line[++new_count] = $0; next }

END {
    old_has_eol = old_count == 0 || old_newlines + 0 == old_count
    new_has_eol = new_count == 0 || new_newlines + 0 == new_count
    prefix = 0
    while (prefix < old_count && prefix < new_count && old_line[prefix + 1] == new_line[prefix + 1]) {
        prefix++
    }
    suffix = 0
    if (old_has_eol == new_has_eol) {
        while (suffix < old_count - prefix && suffix < new_count - prefix &&
            old_line[old_count - suffix] == new_line[new_count - suffix]) {
            suffix++
        }
    } else if (old_count > 0 && new_count > 0 && prefix == old_count && prefix == new_count) {
        prefix--
    }
    mid_old = old_count - prefix - suffix
    mid_new = new_count - prefix - suffix
    if (mid_old == 0 && mid_new == 0) exit
    ctx_pre = prefix > 3 ? 3 : prefix
    ctx_suf = suffix > 3 ? 3 : suffix
    for (i = prefix - ctx_pre + 1; i <= prefix; i++) remember(" ", old_line[i])
    if (!myers_slice(prefix, mid_old, mid_new)) fallback_slice(prefix, mid_old, mid_new)
    for (i = old_count - suffix + 1; i <= old_count - suffix + ctx_suf; i++) remember(" ", old_line[i])
    old_number = prefix - ctx_pre + 1
    new_number = prefix - ctx_pre + 1
    for (i = 1; i <= diff_count; i++) {
        if (diff_type[i] == " " && ((old_number == old_count && !old_has_eol) != (new_number == new_count && !new_has_eol))) {
            split_text = diff_text[i]
            diff_type[i] = "-"
            insert_at = i + 1
            while (insert_at <= diff_count && diff_type[insert_at] == "-") {
                insert_at++
            }
            for (j = diff_count; j >= insert_at; j--) {
                diff_type[j + 1] = diff_type[j]
                diff_text[j + 1] = diff_text[j]
            }
            diff_count++
            diff_type[insert_at] = "+"
            diff_text[insert_at] = split_text
            break
        }
        if (diff_type[i] != "+") old_number++
        if (diff_type[i] != "-") new_number++
    }
    old_number = prefix - ctx_pre + 1
    new_number = prefix - ctx_pre + 1
    first_change = 0
    last_change = 0
    for (i = 1; i <= diff_count; i++) {
        diff_old_line[i] = old_number
        diff_new_line[i] = new_number
        if (diff_type[i] != "+") old_number++
        if (diff_type[i] != "-") new_number++
        if (diff_type[i] != " ") {
            if (!first_change) first_change = i
            last_change = i
        }
    }
    if (!first_change) exit
    if (substr(path, 1, 1) == "/") {
        print "--- " path
        print "+++ " path
    } else {
        print "--- a/" path
        print "+++ b/" path
    }
    hunk_start = first_change > 3 ? first_change - 3 : 1
    previous_change = first_change
    for (i = first_change + 1; i <= last_change; i++) {
        if (diff_type[i] != " " && i - previous_change > 6) {
            emit_hunk(hunk_start, previous_change + 3 < diff_count ? previous_change + 3 : diff_count)
            hunk_start = i > 3 ? i - 3 : 1
        }
        if (diff_type[i] != " ") previous_change = i
    }
    emit_hunk(hunk_start, last_change + 3 < diff_count ? last_change + 3 : diff_count)
}
