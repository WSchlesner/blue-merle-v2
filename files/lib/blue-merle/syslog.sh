#!/usr/bin/env ash
# blue-merle v2 - GL's system log: where it is kept and what is cleared from it.
# Sourced by privacy.sh.

_SYSLOG_FLASH=/etc/sys_log
_SYSLOG_RAM=/tmp/sys_log
_SYSLOG_RAM_KIB=4096
_LOG_SERVICE=/etc/init.d/log

# memory (default): the log is kept in RAM only. storage: GL's file on flash,
# with identifiers blanked.
_syslog_mode() {
    case "$(uci -q get blue-merle.options.syslog_store)" in
        storage) echo storage ;;
        *)       echo memory ;;
    esac
}

_syslog_file() {
    local _file
    _file=$(uci -q get 'system.@system[0].log_file')
    echo "${_file:-$_SYSLOG_FLASH}"
}

# ── Where the log is kept ─────────────────────────────────────────────────────
# GL's settings, kept so that removing the package can put them back.
_save_log_settings() {
    [ -z "$(uci -q get blue-merle.syslog.log_file)" ] || return 0
    [ "$(_syslog_file)" != "$_SYSLOG_RAM" ] || return 0
    uci set blue-merle.syslog=blue-merle
    uci set "blue-merle.syslog.log_file=$(_syslog_file)"
    uci set "blue-merle.syslog.log_size=$(uci -q get 'system.@system[0].log_size')"
    _bm_commit
}

_set_log_target() {  # $1 = file, $2 = size in KiB
    [ "$(_syslog_file)" != "$1" ] || return 0
    uci set "system.@system[0].log_file=$1"
    [ -z "$2" ] || uci set "system.@system[0].log_size=$2"
    uci commit system
    "$_LOG_SERVICE" restart >/dev/null 2>&1
}

RESTORE_LOG_SETTINGS() {
    local _file _size
    [ "$(_syslog_file)" = "$_SYSLOG_RAM" ] || return 0
    _file=$(uci -q get blue-merle.syslog.log_file)
    _size=$(uci -q get blue-merle.syslog.log_size)
    _set_log_target "${_file:-$_SYSLOG_FLASH}" "${_size:-262144}"
}

# A log left in RAM is no longer written to or cleared once it is on flash.
_drop_ram_log() {
    [ "$(_syslog_file)" != "$_SYSLOG_RAM" ] || return 0
    rm -f "$_SYSLOG_RAM" "$_SYSLOG_RAM.old"
}

# Safe to run repeatedly. The copy on flash is deleted only once the log has
# moved.
APPLY_SYSLOG_MODE() {
    if [ "$(_syslog_mode)" = storage ]; then
        RESTORE_LOG_SETTINGS
        _drop_ram_log
        return 0
    fi
    _save_log_settings
    _set_log_target "$_SYSLOG_RAM" "$_SYSLOG_RAM_KIB"
    [ "$(_syslog_file)" = "$_SYSLOG_RAM" ] || return 1
    rm -f "$_SYSLOG_FLASH" "$_SYSLOG_FLASH.old"
}

# ── What is cleared ───────────────────────────────────────────────────────────
# Blank MACs and every run of 15+ digits (IMEI, IMSI, ICCID, EID), and drop the
# repeater's lines, which name the networks joined. Streams through a RAM file
# and writes back into the same file, which the log writer keeps open for
# appending.
_scrub_log_file() {
    local _tmp
    [ -f "$1" ] || return 0
    _tmp=$(mktemp) || return 0
    sed -E -e '/ gl-repeater\[[0-9]+\]: /d' \
           -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/00:00:00:00:00:00/g' \
           -e 's/[0-9]{15,}/000000000000000/g' "$1" > "$_tmp" \
        && cat "$_tmp" > "$1"
    rm -f "$_tmp"
    return 0
}

# At its size limit the log is renamed to .old, which needs cleaning too.
SCRUB_SYSLOG() {
    local _file
    _file=$(_syslog_file)
    _scrub_log_file "$_file.old"
    _scrub_log_file "$_file"
    _debug "system log cleaned"
}

# The kernel log and the hotspot's debug logs hold the addresses of networks and
# nearby devices. _WIFI_DIR is set in privacy.sh.
_clear_debug_logs() {
    local _log
    dmesg -c >/dev/null 2>&1
    for _log in "$_WIFI_DIR"/hostapd-wlan*.log; do
        [ -f "$_log" ] && : > "$_log"
    done
    return 0
}

# When identity changes: the debug logs and a system log in RAM are emptied
# outright; a system log on flash is blanked so its history is kept.
CLEAR_SYSLOG() {
    _clear_debug_logs
    if [ "$(_syslog_file)" != "$_SYSLOG_RAM" ]; then
        SCRUB_SYSLOG
        return 0
    fi
    rm -f "$_SYSLOG_RAM.old"
    [ ! -f "$_SYSLOG_RAM" ] || : > "$_SYSLOG_RAM"
    _debug "system log emptied"
}
