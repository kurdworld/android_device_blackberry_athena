#!/system/bin/sh
set -u

export PATH=/system/bin:/system_ext/bin:/product/bin:/vendor/bin

DB=/data/system_ce/0/accounts_ce.db
PB=/data/data/com.google.android.gms/files/managed/mdisync/0/profilesync/public/profile_info.pb
XML=/data/system/homepage_account_overlay.xml

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

log_msg() {
    log -t HomepageAccountRefresh "$*" 2>/dev/null || true
}

if [ "$FORCE" -eq 0 ] && [ "$(getprop sys.homepage_account_refresh.done 2>/dev/null)" = "1" ]; then
    exit 0
fi

ACCOUNT_ID=$(sqlite3 "$DB" "select _id from accounts where type='com.google' limit 1;" 2>/dev/null | tr -d '\r' || true)
if [ -z "$ACCOUNT_ID" ]; then
    log_msg "No Google account found"
    exit 1
fi

NAME=""
PHOTO_URL=""
if [ -r "$PB" ]; then
    PROFILE_INFO=$(LC_ALL=C od -An -v -tu1 "$PB" 2>/dev/null | LC_ALL=C awk '
{
    for (i = 1; i <= NF; i++) bytes[count++] = $i + 0
}
function read_varint(pos,    value, shift, byte) {
    value = 0; shift = 0
    while (pos < count) {
        byte = bytes[pos++]
        value += (byte % 128) * (2 ^ shift)
        if (byte < 128) break
        shift += 7
    }
    next_pos = pos
    return value
}
function find_field(start, end, wanted,    pos, tag, field, wire, len) {
    pos = start
    while (pos < end) {
        tag = read_varint(pos); pos = next_pos
        field = int(tag / 8); wire = tag % 8
        if (wire == 0) { read_varint(pos); pos = next_pos }
        else if (wire == 1) pos += 8
        else if (wire == 2) {
            len = read_varint(pos); pos = next_pos
            if (field == wanted) { found_start = pos; found_len = len; return 1 }
            pos += len
        }
        else if (wire == 5) pos += 4
        else return 0
    }
    return 0
}
function bytes_to_string(pos, len,    s, i) {
    s = ""
    for (i = 0; i < len; i++) s = s sprintf("%c", bytes[pos + i])
    return s
}
function descend(start, end, wanted) {
    if (!find_field(start, end, wanted)) return 0
    descend_start = found_start
    descend_end = found_start + found_len
    return 1
}
END {
    if (count == 0) exit 1
    if (!descend(0, count, 1)) exit 2
    if (!descend(descend_start, descend_end, 1)) exit 2
    if (!descend(descend_start, descend_end, 3)) exit 2
    profile_start = descend_start; profile_end = descend_end
    name = ""
    if (descend(profile_start, profile_end, 3)) {
        ok = find_field(descend_start, descend_end, 2)
        if (!ok) ok = find_field(descend_start, descend_end, 16)
        if (ok) name = bytes_to_string(found_start, found_len)
    }
    photo_url = ""
    if (descend(profile_start, profile_end, 4)) {
        if (find_field(descend_start, descend_end, 2)) photo_url = bytes_to_string(found_start, found_len)
    }
    printf "%s\n%s\n", name, photo_url
}
')
    NAME=$(printf '%s\n' "$PROFILE_INFO" | sed -n '1p')
    PHOTO_URL=$(printf '%s\n' "$PROFILE_INFO" | sed -n '2p')
fi

if [ -z "$NAME" ]; then
    FIRST=$(sqlite3 "$DB" "select value from extras where accounts_id=$ACCOUNT_ID and key='firstName';" 2>/dev/null | tr -d '\r' || true)
    LAST=$(sqlite3 "$DB" "select value from extras where accounts_id=$ACCOUNT_ID and key='lastName';" 2>/dev/null | tr -d '\r' || true)
    NAME=$(printf '%s %s' "$FIRST" "$LAST" | sed 's/^ *//; s/ *$//')
fi

if [ -z "$NAME" ] && [ -z "$PHOTO_URL" ]; then
    log_msg "No profile name or photo found yet"
    exit 1
fi

xml_escape() {
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&apos;/g"
}

XML_TMP="${XML}.tmp"
{
    echo '<overlay>'
    if [ -n "$NAME" ]; then
        echo "    <item target=\"string/homepage_google_profile_name\" value=\"$(printf '%s' "$NAME" | xml_escape)\" />"
    fi
    if [ -n "$PHOTO_URL" ]; then
        echo "    <item target=\"string/homepage_google_profile_photo_url\" value=\"$(printf '%s' "$PHOTO_URL" | xml_escape)\" />"
    fi
    echo '</overlay>'
} > "$XML_TMP" || exit 1
chmod 644 "$XML_TMP" || exit 1
mv "$XML_TMP" "$XML" || exit 1

cmd overlay disable --user 0 com.android.shell:homepage_account >/dev/null 2>&1 || true
if ! cmd overlay fabricate --target com.android.settings --name homepage_account --file "$XML" >/dev/null 2>&1; then
    log_msg "Failed to fabricate overlay"
    exit 1
fi
if ! cmd overlay enable --user 0 com.android.shell:homepage_account >/dev/null 2>&1; then
    log_msg "Failed to enable overlay"
    exit 1
fi

am force-stop com.android.settings >/dev/null 2>&1 || true
setprop sys.homepage_account_refresh.done 1
log_msg "Refreshed homepage account profile"
