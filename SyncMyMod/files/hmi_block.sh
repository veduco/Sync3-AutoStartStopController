# Surgical CRLF-preserving block injector/remover for Ford HMI QML files (QNX 6.5 sh).
# Adapted from Trist0ne/front-tire-guides.

hmi_block_has() {
    awk -v name="$2" '
        {
            t = $0; sub(/\r$/, "", t)
            if (t ~ /^[ \t]*\/\/ mod-begin /) {
                n = t; sub(/^[ \t]*\/\/ mod-begin /, "", n)
                if (name == "*" || n == name) { found = 1; exit 0 }
            }
        }
        END { exit(found ? 0 : 1) }
    ' "$1" 2>/dev/null
}

hmi_block_strip() {
    awk -v name="$2" '
        {
            t = $0; sub(/\r$/, "", t)
            if (!skip && t ~ /^[ \t]*\/\/ mod-begin /) {
                n = t; sub(/^[ \t]*\/\/ mod-begin /, "", n)
                if (name == "*" || n == name) { skip = 1; next }
            }
            if (skip) {
                if (t ~ /^[ \t]*\/\/ mod-end /) {
                    e = t; sub(/^[ \t]*\/\/ mod-end /, "", e)
                    if (name == "*" || e == name) skip = 0
                }
                next
            }
            print
        }' "$1"
}

# hmi_block_in <file> <snippet> <name> [where]
# where:
#   "" (empty)      -> before the root item closing brace "}"
#   "imports"       -> after the last "import ..." line
#   "after:<text>"  -> immediately after the first line containing <text>
hmi_block_in() {
    f=$1 snip=$2 name=$3 where=${4:-}
    [ -f "$f" ] && [ -f "$snip" ] || return 1
    tmp="${f}.new_by_mod"
    hmi_block_strip "$f" "$name" > "${tmp}.0" || { rm -f "${tmp}.0"; return 1; }
    awk -v snip="$snip" -v name="$name" -v where="$where" '
        {
            line[NR] = $0; t = $0; if (sub(/\r$/, "", t)) crlf = 1
            if (t ~ /^[ \t]*}[ \t]*$/) last = NR
            if (where == "imports" && t ~ /^import /) at = NR + 1
            if (substr(where, 1, 6) == "after:") {
                if (!at && index(t, substr(where, 7))) at = NR + 1
            }
        }
        END {
            if (where == "") pos = last
            else pos = at
            if (!pos) exit 1
            e = crlf ? "\r" : ""
            if (pos > NR) {
                for (i = 1; i <= NR; i++) print line[i]
                print "    // mod-begin " name e
                while ((getline s < snip) > 0) { sub(/\r$/, "", s); print s e }
                print "    // mod-end " name e
            } else {
                for (i = 1; i <= NR; i++) {
                    if (i == pos) {
                        print "    // mod-begin " name e
                        while ((getline s < snip) > 0) { sub(/\r$/, "", s); print s e }
                        print "    // mod-end " name e
                    }
                    print line[i]
                }
            }
        }' "${tmp}.0" > "$tmp" || { rm -f "$tmp" "${tmp}.0"; return 1; }
    rm -f "${tmp}.0"
    hmi_block_has "$tmp" "$name" || { rm -f "$tmp"; return 1; }
    chmod 644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}

hmi_block_out() {
    f=$1 name=$2
    [ -f "$f" ] || return 0
    hmi_block_has "$f" "$name" || return 0
    tmp="${f}.new_by_mod"
    hmi_block_strip "$f" "$name" > "$tmp" && [ -s "$tmp" ] && ! hmi_block_has "$tmp" "$name" || {
        rm -f "$tmp"
        return 1
    }
    chmod 644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}
