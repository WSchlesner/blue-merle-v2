#!/usr/bin/env ash
# blue-merle v2 - logging and on-device trace cleanup.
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

. "${_BM_LIB}/syslog.sh"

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
    _opt_enabled rotate_usb && [ -s "$_USB_SERIAL_FILE" ] \
        && _set_usb_serial "$(_rand_hex 4)"
    _opt_enabled rotate_ipv6 \
        && _set_ula "$(_rand_hex 7 | sed 's/\(..\)\(....\)\(....\).*/fd\1:\2:\3::\/48/')"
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

# The station's config and debug log name every network it has joined.
_WIFI_DIR=/data/vendor/wifi

_clear_station_files() {
    local _log
    rm -f "$_WIFI_DIR"/wpa_supplicant-wlan*.conf
    for _log in "$_WIFI_DIR"/wpa_supplicant-wlan*.log; do
        [ -f "$_log" ] && : > "$_log"
    done
    return 0
}

# GL disconnects in the background, and the client logs until it has exited.
_wait_station_exit() {
    local _tries=0
    while pidof wpa_supplicant >/dev/null 2>&1; do
        if [ "$_tries" -ge 15 ]; then
            _log warning "repeater: Wi-Fi client still running"
            return 1
        fi
        sleep 1
        _tries=$((_tries + 1))
    done
}

# Deleting the config alone leaves the live link up, so GL is told to drop it.
_disconnect_repeater() {
    ubus -t 10 call repeater disconnect >/dev/null 2>&1 \
        || _log warning "repeater: could not disconnect"
}

# GL keeps the joined network in both the repeater list and the Wi-Fi config.
_forget_repeater_config() {
    local _key
    while uci -q delete "repeater.@network[0]"; do :; done
    uci commit repeater
    uci -q get wireless.sta >/dev/null || return 0
    for _key in ssid bssid key; do
        uci -q delete "wireless.sta.${_key}"
    done
    uci set wireless.sta.disabled=1
    uci commit wireless
}

CLEAR_REPEATER() {
    _debug "forgetting saved repeater networks"
    _disconnect_repeater
    _forget_repeater_config
    _wait_station_exit
    _clear_station_files
}

# ── Repeater MACs ─────────────────────────────────────────────────────────────
# GL saves a MAC with each network and reuses it on every reconnect. "r,<mac>" is
# a random one; any other value was chosen by the user and is kept. The network
# in use also gets the new address in wireless.sta, unless its MAC is such a one.
ROTATE_STA_MACS() {
    local _i=0 _net _current _sta _pinned=""
    _current=$(uci -q get wireless.sta.ssid)
    _sta=$(MAC_GEN_CLIENT)
    while _net="repeater.@network[$_i]"; uci -q get "$_net" >/dev/null; do
        _i=$((_i + 1))
        if [ -n "$_current" ] && [ "$(uci -q get "$_net.ssid")" = "$_current" ]; then
            case "$(uci -q get "$_net.macaddr")" in
                r,*|"") uci set "$_net.macaddr=r,$_sta" ;;
                *)      _pinned=1 ;;
            esac
        else
            case "$(uci -q get "$_net.macaddr")" in
                r,*) uci set "$_net.macaddr=r,$(MAC_GEN_CLIENT)" ;;
            esac
        fi
    done
    uci -q commit repeater
    [ -n "$_pinned" ] || uci set "wireless.sta.macaddr=$_sta"
}

# ── Applying a changed repeater MAC ───────────────────────────────────────────
_REPEATER_SERVICE=/etc/init.d/repeater

_repeater_running() { ubus list 2>/dev/null | grep -qx repeater; }

# GL's service keeps its own copy of the saved networks, so it is stopped while
# they change. The station stays off until the service starts, as at startup:
# never set its address directly, because two interfaces cannot share a MAC and
# GL's then falls back to the chip's built-in address.
_stop_repeater() {
    local _tries=0
    "$_REPEATER_SERVICE" stop >/dev/null 2>&1
    while _repeater_running && [ "$_tries" -lt 10 ]; do
        sleep 1
        _tries=$((_tries + 1))
    done
    uci -q get wireless.sta >/dev/null && uci set wireless.sta.disabled=1
    return 0
}

# $1 = the STA MAC to keep; the reload may regenerate it.
RELOAD_WIFI_AND_REPEATER() {
    local _running=""
    if _repeater_running; then
        _running=1
        _stop_repeater
    fi
    WIFI_RELOAD
    if [ -n "$1" ] && uci -q get wireless.sta >/dev/null; then
        uci set "wireless.sta.macaddr=$1"
        uci commit wireless
    fi
    [ -n "$_running" ] || return 0
    "$_REPEATER_SERVICE" start >/dev/null 2>&1 \
        || _log warning "repeater: could not start it again"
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
    CLEAR_SYSLOG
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
    CLEAR_SYSLOG
}
