#!/usr/bin/env ash
# blue-merle v2 — logging and on-device trace cleanup.
# Sourced by functions.sh.

# ── Logging ───────────────────────────────────────────────────────────────────
# none | min (events and errors) | verbose (each step). No level records
# IMEIs, IMSIs, card numbers or MACs.
_log_level() {
    case "$(uci -q get blue-merle.options.log_level)" in
        none)    echo none ;;
        verbose) echo verbose ;;
        *)       echo min ;;
    esac
}

# _log <priority> <message>
_log() {
    [ "$(_log_level)" = none ] || logger -p "$1" -t blue-merle "$2"
}

_debug() {
    [ "$(_log_level)" = verbose ] && logger -p debug -t blue-merle "$1"
    return 0
}

# Startup scripts: whatever they print also reaches the system log.
_quiet_if_no_logs() {
    [ "$(_log_level)" = none ] && exec >/dev/null 2>&1
    return 0
}

# ── Config ────────────────────────────────────────────────────────────────────
_BM_CONFIG=/etc/config/blue-merle

# It holds the factory IMEIs and Wi-Fi keys: root only.
_bm_commit() {
    uci -q commit blue-merle
    chmod 600 "$_BM_CONFIG" 2>/dev/null
    return 0
}

# Off unless the option is explicitly 1.
_opt_on() { [ "$(uci -q get "blue-merle.options.$1")" = "1" ]; }

# ── GL's system log ───────────────────────────────────────────────────────────
_SYSLOG=/etc/sys_log

# Blank MACs and every run of 15+ digits (IMEI, IMSI, ICCID, EID). Streams
# through a RAM file and writes back into the same file, which the log writer
# keeps open for appending.
_scrub_log_file() {
    local _tmp
    [ -f "$1" ] || return 0
    _tmp=$(mktemp) || return 0
    sed -E -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/00:00:00:00:00:00/g' \
           -e 's/[0-9]{15,}/000000000000000/g' "$1" > "$_tmp" \
        && cat "$_tmp" > "$1"
    rm -f "$_tmp"
    return 0
}

# At its size limit the log is renamed to .old, which needs cleaning too.
SCRUB_SYSLOG() {
    _scrub_log_file "$_SYSLOG.old"
    _scrub_log_file "$_SYSLOG"
    _debug "system log cleaned"
}

# ── Identifiers restored by "Restore Factory" ─────────────────────────────────
_USB_SERIAL_FILE=/etc/adb_devid

_rand_hex() {  # $1 = bytes
    od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'
}

# Record originals before the first change.
_save_factory_ids() {
    local _ula
    [ -n "$(uci -q get blue-merle.factory.slot1_imei)" ] || return 0
    _ula=$(uci -q get network.globals.ula_prefix)
    if [ -z "$(uci -q get blue-merle.factory.ula_prefix)" ] && [ -n "$_ula" ]; then
        uci set "blue-merle.factory.ula_prefix=$_ula"
        _bm_commit
    fi
    if [ -z "$(uci -q get blue-merle.factory.usb_serial)" ] && [ -s "$_USB_SERIAL_FILE" ]; then
        uci set "blue-merle.factory.usb_serial=$(cat "$_USB_SERIAL_FILE")"
        _bm_commit
    fi
}

# GL copies this file to the USB gadget at startup.
_set_usb_serial() {
    [ -n "$1" ] && [ -f "$_USB_SERIAL_FILE" ] || return 0
    printf '%s\n' "$1" > "$_USB_SERIAL_FILE"
}

# The IPv6 local prefix; applied when the network starts.
_set_ula() {
    [ -n "$1" ] && [ -n "$(uci -q get network.globals.ula_prefix)" ] || return 0
    uci set "network.globals.ula_prefix=$1"
    uci commit network
}

# GL's Wi-Fi driver keeps a command history that includes every MAC used.
_WIFI_CMD_LOG=/data/vendor/wifi/qcacld32_commands.txt

CLEAR_WIFI_LOG() {
    [ -f "$_WIFI_CMD_LOG" ] && : > "$_WIFI_CMD_LOG"
    return 0
}

ROTATE_SYSTEM_IDS() {
    _save_factory_ids
    [ -s "$_USB_SERIAL_FILE" ] && _set_usb_serial "$(_rand_hex 4)"
    _set_ula "$(_rand_hex 7 | sed 's/\(..\)\(....\)\(....\).*/fd\1:\2:\3::\/48/')"
    CLEAR_WIFI_LOG
}

RESTORE_SYSTEM_IDS() {
    _set_usb_serial "$(uci -q get blue-merle.factory.usb_serial)"
    _set_ula "$(uci -q get blue-merle.factory.ula_prefix)"
}

# ── Saved repeater networks ───────────────────────────────────────────────────
# When to forget them: off (default), identity (IMEI rotation and SIM swap), or
# all (wireless rotation too, including the one at startup).
_repeater_mode() {
    case "$(uci -q get blue-merle.options.clear_repeater)" in
        identity) echo identity ;;
        all)      echo all ;;
        *)        echo off ;;
    esac
}

# $1 = what is rotating: identity|wireless
_repeater_wanted() {
    case "$(_repeater_mode)" in
        all)      return 0 ;;
        identity) [ "$1" = identity ] ;;
        *)        return 1 ;;
    esac
}

# GL keeps the joined network in both the repeater list and the Wi-Fi config.
CLEAR_REPEATER() {
    local _key
    _debug "forgetting saved repeater networks"
    while uci -q delete "repeater.@network[0]"; do :; done
    uci commit repeater
    uci -q get wireless.sta >/dev/null || return 0
    for _key in ssid bssid key; do
        uci -q delete "wireless.sta.${_key}"
    done
    uci set wireless.sta.disabled=1
    uci commit wireless
}

# ── Records of SIMs that are no longer inserted ───────────────────────────────
_CELL_DIR=/etc/config/cellular

# Print the inserted cards' ICCIDs. Fails unless both slots gave a clear answer,
# so a silent modem never causes records to be removed.
_inserted_iccids() {
    local _slot _cpin _iccid _found=""
    for _slot in 1 2; do
        _cpin=$(gl_modem -B "$BUS" -U "$_slot" AT 'AT+CPIN?' 2>/dev/null)
        case "$_cpin" in
            *"+CPIN:"*)
                _iccid=$(_read_iccid "$_slot" | tr -cd '0-9')
                [ -n "$_iccid" ] || return 1
                _found="$_found $_iccid" ;;
            *"+CME ERROR: 10"*|*"SIM not inserted"*) ;;
            *) return 1 ;;
        esac
    done
    [ -n "$_found" ] && echo $_found
}

PRUNE_SIM_RECORDS() {
    local _keep _file
    _keep=$(_inserted_iccids) || {
        _log warning "SIM records kept: could not read the inserted SIMs"
        return 1
    }
    _debug "removing records of SIMs that are not inserted"
    for _file in "$_CELL_DIR/sim_map.json" "$_CELL_DIR/history_apn_database.json"; do
        [ -f "$_file" ] || continue
        lua "${_BM_LIB}/prune_records.lua" "$_file" $_keep \
            || _log warning "SIM records: could not clean ${_file##*/}"
    done
}

# ── What each operation clears ────────────────────────────────────────────────
# After the user rotates IMEIs.
CLEAR_AFTER_IMEI_ROTATION() {
    _repeater_wanted identity && CLEAR_REPEATER
    _opt_on clear_sim_records && PRUNE_SIM_RECORDS
    SCRUB_SYSLOG
}

# After a wireless/system rotation, manual or at startup.
CLEAR_AFTER_WIRELESS_ROTATION() {
    _repeater_wanted wireless && CLEAR_REPEATER
    return 0
}

# Restore Factory clears everything, whatever the settings say.
CLEAR_ALL_TRACES() {
    CLEAR_REPEATER
    PRUNE_SIM_RECORDS
    CLEAR_WIFI_LOG
    SCRUB_ESIM_LOG
    SCRUB_SYSLOG
}
