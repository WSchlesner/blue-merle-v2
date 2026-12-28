#!/bin/sh
# Host tests for logging, log cleanup, factory IDs, repeater and SIM records,
# duplicate IMEIs and airplane mode.
# Usage: sh tests/privacy_test.sh
cd "$(dirname "$0")/.." || exit 1
_BM_LIB=files/lib/blue-merle
. files/lib/blue-merle/functions.sh

FAILS=0
# $1 = name, $2 = expected, $3 = actual
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got '$3')"; FAILS=1; fi
}

DIR=$(mktemp -d)
trap 'rm -rf "${DIR:?}"' EXIT

# Fake uci: one file per option.
uci() {
    [ "$1" = -q ] && shift
    case "$1" in
        get) [ -f "$DIR/u/$2" ] && cat "$DIR/u/$2" ;;
        set) echo "${2#*=}" > "$DIR/u/${2%%=*}" ;;
        delete) [ -f "$DIR/u/$2" ] && rm "$DIR/u/$2" ;;
        commit) : ;;
    esac
}
mkdir "$DIR/u"
logger() { echo "$*" >> "$DIR/logged"; }
sleep() { :; }
# Never the host's kernel log, processes or Wi-Fi files.
dmesg() { echo "$*" >> "$DIR/dmesg"; }
pidof() { return 1; }
_WIFI_DIR="$DIR/none"

# ── log levels
for _case in "none:0:0" "min:1:0" "verbose:1:1" ":1:0"; do
    uci set "blue-merle.options.log_level=${_case%%:*}"
    : > "$DIR/logged"; _log notice event; _a=$(wc -l < "$DIR/logged")
    : > "$DIR/logged"; _debug step; _b=$(wc -l < "$DIR/logged")
    check "log level '${_case%%:*}'" "${_case#*:}" "$((_a)):$((_b))"
done

# ── system log
_SYSLOG="$DIR/sys_log"; _SYSLOG_FLASH="$_SYSLOG"; _SYSLOG_RAM="$DIR/ram_log"; _LOG_SERVICE=:
_BM_CONFIG="$DIR/cfg"
uci set "system.@system[0].log_file=$_SYSLOG"
printf 'IMEI=352000000000001 imsi 001010000000001 iccid 89000000000000000001F\nmac aa:BB:cc:00:11:22 eid 89049032000000000000000000000001 t 1798134315\n' > "$_SYSLOG"
_inode=$(ls -i "$_SYSLOG" | awk '{print $1}')
SCRUB_SYSLOG
check "identifiers blanked, times kept" \
    "IMEI=000000000000000 imsi 000000000000000 iccid 000000000000000F mac 00:00:00:00:00:00 eid 000000000000000 t 1798134315" \
    "$(tr '\n' ' ' < "$_SYSLOG" | sed 's/ $//')"
check "system log rewritten in place" "$_inode" "$(ls -i "$_SYSLOG" | awk '{print $1}')"

echo 'imsi 001010000000001' > "$_SYSLOG.old"
SCRUB_SYSLOG
check "renamed old log cleaned too" "imsi 000000000000000" "$(cat "$_SYSLOG.old")"

_at='Sun Dec 27 18:19:35 2026 daemon.info'
printf '%s gl-repeater[11268]: (repeater.lua:339) check for  Home wlan4\n%s kernel: eusb2-repeater status:OK\n%s procd: service name: repeater::instance1\n' "$_at" "$_at" "$_at" > "$_SYSLOG"
SCRUB_SYSLOG
check "lines naming saved networks removed" "0 2" "$(($(grep -c Home "$_SYSLOG"))) $(($(wc -l < "$_SYSLOG")))"

# ── factory IDs
_USB_SERIAL_FILE="$DIR/adb"; _WIFI_CMD_LOG="$DIR/wifi"; _BM_CONFIG="$DIR/cfg"
echo a1b2c3d4 > "$_USB_SERIAL_FILE"; echo "mac history" > "$_WIFI_CMD_LOG"; : > "$_BM_CONFIG"
uci set blue-merle.factory.slot1_imei=111111111111111
uci set "network.globals.ula_prefix=fdaa:bbbb:cccc::/48"
ROTATE_USB_SERIAL; ROTATE_SYSTEM_IDS
_new=$(cat "$_USB_SERIAL_FILE"); _ula=$(uci get network.globals.ula_prefix)
check "USB serial changed" yes "$([ "$_new" != a1b2c3d4 ] && echo "$_new" | grep -qxE '[0-9a-f]{8}' && echo yes)"
check "IPv6 prefix changed" yes "$([ "$_ula" != fdaa:bbbb:cccc::/48 ] && echo "$_ula" | grep -qxE 'fd[0-9a-f]{2}:[0-9a-f]{4}:[0-9a-f]{4}::/48' && echo yes)"
check "Wi-Fi driver log cleared" 0 "$(($(wc -c < "$_WIFI_CMD_LOG")))"
check "config is root only" 600 "$(stat -c %a "$_BM_CONFIG")"
ROTATE_USB_SERIAL; ROTATE_SYSTEM_IDS
RESTORE_SYSTEM_IDS
check "originals restored after two rotations" "a1b2c3d4 fdaa:bbbb:cccc::/48" \
    "$(cat "$_USB_SERIAL_FILE") $(uci get network.globals.ula_prefix)"

# ── rotate options
_before="$(cat "$_USB_SERIAL_FILE") $(uci get network.globals.ula_prefix)"
uci set blue-merle.options.rotate_usb=0; uci set blue-merle.options.rotate_ipv6=0
ROTATE_USB_SERIAL; ROTATE_SYSTEM_IDS
check "unticked USB serial and IPv6 prefix kept" "$_before" \
    "$(cat "$_USB_SERIAL_FILE") $(uci get network.globals.ula_prefix)"

# ── where the system log is kept
uci set "system.@system[0].log_size=262144"
echo old > "$_SYSLOG"; echo older > "$_SYSLOG.old"
check "memory is the default" memory "$(_syslog_mode)"
APPLY_SYSLOG_MODE
check "log moved to RAM" "$_SYSLOG_RAM 4096" "$(_syslog_file) $(uci get 'system.@system[0].log_size')"
check "copies on flash deleted" "" "$(ls "$DIR" | grep '^sys_log')"
echo 'imsi 001010000000001' > "$_SYSLOG_RAM"; CLEAR_SYSLOG
check "log in RAM emptied" 0 "$(($(wc -c < "$_SYSLOG_RAM")))"
APPLY_SYSLOG_MODE; RESTORE_LOG_SETTINGS
check "GL's settings put back" "$_SYSLOG 262144" "$(_syslog_file) $(uci get 'system.@system[0].log_size')"
uci set blue-merle.options.syslog_store=storage
uci set "system.@system[0].log_file=$_SYSLOG_RAM"
echo 'imsi 001010000000001' > "$_SYSLOG_RAM"; _drop_ram_log
check "RAM copy kept while still in use" 1 "$(($(wc -l < "$_SYSLOG_RAM")))"
echo older > "$_SYSLOG_RAM.old"
echo 'keep imsi 001010000000001' > "$_SYSLOG"
APPLY_SYSLOG_MODE; CLEAR_SYSLOG
check "log on flash blanked, history kept" "keep imsi 000000000000000" "$(cat "$_SYSLOG")"
check "RAM copy deleted once the log is on flash" "" "$(ls "$DIR" | grep '^ram_log')"
uci set blue-merle.options.syslog_store=memory; APPLY_SYSLOG_MODE
uci set blue-merle.options.syslog_store=storage; APPLY_SYSLOG_MODE
check "switching back to storage" "$_SYSLOG" "$(_syslog_file)"

# ── kernel and hotspot logs
_WIFI_DIR="$DIR/ap"; mkdir "$_WIFI_DIR"
for _mode in memory storage; do
    uci set "blue-merle.options.syslog_store=$_mode"; APPLY_SYSLOG_MODE
    echo 'STA aa:bb:cc:00:11:22' > "$_WIFI_DIR/hostapd-wlan0.log"
    echo conf > "$_WIFI_DIR/hostapd-wlan0.conf"; : > "$DIR/dmesg"
    CLEAR_SYSLOG
    check "kernel and hotspot logs cleared ($_mode)" "-c 0 conf" \
        "$(cat "$DIR/dmesg") $(($(wc -c < "$_WIFI_DIR/hostapd-wlan0.log"))) $(cat "$_WIFI_DIR/hostapd-wlan0.conf")"
done

# ── repeater
uci set "repeater.@network[0]=network"; uci set wireless.sta=wifi-iface
uci set wireless.sta.ssid=Home; uci set wireless.sta.key=secret; uci set wireless.sta.bssid=aa
_WIFI_DIR="$DIR/vendor"; mkdir "$_WIFI_DIR"
for _f in wpa_supplicant-wlan3.conf wpa_supplicant-wlan4.conf wpa_supplicant-wlan4.log hostapd-wlan0.conf; do
    echo 'ssid="Home"' > "$_WIFI_DIR/$_f"
done
ubus() { echo "$*" >> "$DIR/ubus"; }
CLEAR_REPEATER
check "live link dropped through GL" "-t 10 call repeater disconnect" "$(cat "$DIR/ubus")"
check "station configs deleted, hotspot config kept" "hostapd-wlan0.conf wpa_supplicant-wlan4.log" \
    "$(ls "$_WIFI_DIR" | tr '\n' ' ' | sed 's/ $//')"
check "station log emptied" 0 "$(($(wc -c < "$_WIFI_DIR/wpa_supplicant-wlan4.log")))"
check "saved network and station credentials removed" "absent absent absent absent 1" \
    "$(for k in 'repeater.@network[0]' wireless.sta.ssid wireless.sta.key wireless.sta.bssid; do uci get "$k" >/dev/null && echo present || echo absent; done | tr '\n' ' ')$(uci get wireless.sta.disabled)"

uci set wireless.sta.ssid=Home; : > "$DIR/logged"; ubus() { return 4; }
rm -f "$_WIFI_DIR"/*; CLEAR_REPEATER
check "failed disconnect warns and still forgets" "1 absent" \
    "$(grep -c 'could not disconnect' "$DIR/logged") $(uci get wireless.sta.ssid >/dev/null || echo absent)"
check "no station files is fine" "" "$(ls "$_WIFI_DIR")"

# The client keeps logging until it exits, two checks from now.
ubus() { :; }; _alive=2; : > "$DIR/logged"
pidof() {
    [ "$_alive" -gt 0 ] || return 1
    _alive=$((_alive - 1)); echo 'closing Home' >> "$_WIFI_DIR/wpa_supplicant-wlan4.log"
}
: > "$_WIFI_DIR/wpa_supplicant-wlan4.log"; CLEAR_REPEATER
check "log emptied after the Wi-Fi client exits" "0 0" \
    "$_alive $(($(wc -c < "$_WIFI_DIR/wpa_supplicant-wlan4.log")))"

pidof() { return 0; }; echo Home > "$_WIFI_DIR/wpa_supplicant-wlan4.log"; : > "$DIR/logged"; CLEAR_REPEATER
check "stuck Wi-Fi client warns and still clears" "1 0" \
    "$(grep -c 'still running' "$DIR/logged") $(($(wc -c < "$_WIFI_DIR/wpa_supplicant-wlan4.log")))"
pidof() { return 1; }

# ── repeater MACs: one per saved network
MAC_GEN_CLIENT() { _n=$(cat "$DIR/macn"); echo $((_n + 1)) > "$DIR/macn"; echo "new$_n"; }
net() {  # $1 = index, $2 = ssid, $3 = saved macaddr ("" for none)
    uci set "repeater.@network[$1]=network"; uci set "repeater.@network[$1].ssid=$2"
    uci -q delete "repeater.@network[$1].macaddr"
    [ -z "$3" ] || uci set "repeater.@network[$1].macaddr=$3"
}
macs() {  # STA MAC, then each saved network's
    printf '%s' "$(uci -q get wireless.sta.macaddr)"
    for _n in 0 1 2; do printf ' %s' "$(uci -q get "repeater.@network[$_n].macaddr")"; done
}
rotate_macs() { echo 1 > "$DIR/macn"; uci set wireless.sta.macaddr=old; ROTATE_STA_MACS; }

net 0 Shop r,old0; net 1 Home r,old1; net 2 Hotel r,old2
uci set wireless.sta.ssid=Home; rotate_macs
check "every saved network gets its own MAC" "new1 r,new2 r,new1 r,new3" "$(macs)"

net 0 Shop c,mine0; net 1 Home r,old1; net 2 Hotel ""
rotate_macs
check "chosen and unset MACs kept" "new1 c,mine0 r,new1 " "$(macs)"

net 1 Home c,mine1; net 2 Hotel r,old2
rotate_macs
check "fixed MAC on the network in use keeps the STA MAC" "old c,mine0 c,mine1 r,new2" "$(macs)"

net 1 Home ""
uci -q delete wireless.sta.ssid; rotate_macs
check "not connected: random ones still change" "new1 c,mine0  r,new2" "$(macs)"

uci set wireless.sta.ssid=Home; rotate_macs
check "network in use without a saved MAC gets the STA MAC" "new1 c,mine0 r,new1 r,new2" "$(macs)"

for _n in 0 1 2; do uci delete "repeater.@network[$_n]"; uci -q delete "repeater.@network[$_n].macaddr"; done
rotate_macs
check "no saved networks: STA MAC still changes" "new1   " "$(macs)"

# ── applying a changed repeater MAC
_REPEATER_SERVICE=service; _up=1
service() {
    echo "$1" >> "$DIR/order"
    case "$1" in stop) _up=0 ;; start) _up=1 ;; esac
}
ubus() { [ "$_up" = 1 ] && echo repeater; return 0; }
WIFI_RELOAD() {
    echo "reload station_off=$(uci -q get wireless.sta.disabled)" >> "$DIR/order"
    uci set wireless.sta.macaddr=regenerated
}
reload() {  # $1 = MAC to keep
    : > "$DIR/order"; uci set wireless.sta.disabled=0
    RELOAD_WIFI_AND_REPEATER "$1"
    echo "$(tr '\n' ',' < "$DIR/order") $(uci get wireless.sta.macaddr)"
}
uci set wireless.sta=wifi-iface
check "service stopped around the reload, station off, MAC kept" \
    "stop,reload station_off=1,start, newmac" "$(reload newmac)"
_up=0
check "no repeater service: reload only" "reload station_off=0, newmac" "$(reload newmac)"
_up=1; ubus() { echo repeater; }; : > "$DIR/logged"
check "service that will not stop is still restarted" \
    "stop,reload station_off=1,start, newmac" "$(reload newmac)"
check "no direct address change on the station" 0 "$(grep -c 'address "\$_' files/usr/bin/blue-merle)"

# ── inserted SIMs
gl_modem() {
    case "$4:$6" in
        1:AT+CPIN?) echo "$CPIN1" ;;
        2:AT+CPIN?) echo "$CPIN2" ;;
        1:AT+QCCID) echo "+QCCID: $ICCID1" ;;
        2:AT+QCCID) echo "+QCCID: $ICCID2" ;;
    esac
}
CPIN1="+CPIN: READY" CPIN2="+CPIN: READY" ICCID1=8901000000000000001F ICCID2=8901000000000000002
check "both cards listed" "8901000000000000001 8901000000000000002" "$(_inserted_iccids)"
CPIN2="+CME ERROR: 10"
check "empty slot is fine" "8901000000000000001" "$(_inserted_iccids)"
CPIN2=""
check "silent slot keeps records" fail "$(_inserted_iccids >/dev/null || echo fail)"
CPIN2="+CPIN: READY" ICCID2=""
check "unreadable card keeps records" fail "$(_inserted_iccids >/dev/null || echo fail)"

# ── duplicate IMEIs: the fake generator returns a fixed sequence
lua() { _n=$(cat "$DIR/n"); echo $((_n + 1)) > "$DIR/n"; sed -n "${_n}p" "$DIR/seq"; }
READ_IMEI() { echo 100000000000001; }
READ_IMEI_SLOT2() { echo 100000000000002; }
uci set blue-merle.factory.slot2_imei=222222222222222
printf '%s\n' 100000000000001 222222222222222 300000000000003 300000000000003 100000000000002 400000000000004 > "$DIR/seq"
echo 1 > "$DIR/n"
GEN_IMEI_PAIR random random
check "current, factory and twin IMEIs skipped" "300000000000003 400000000000004" "$_IMEI1 $_IMEI2"
printf '100000000000001\n%.0s' $(seq 1 25) > "$DIR/seq"; echo 1 > "$DIR/n"
check "gives up rather than reuse" fail "$(GEN_IMEI_PAIR random random || echo fail)"

# ── previous IMEIs across a SIM swap
_SWAP_PENDING="$DIR/pending"
SAVE_SWAP_STATE random random 1111 2222 500000000000005 600000000000006
check "swap state kept root only" 600 "$(stat -c %a "$_SWAP_PENDING")"
printf '%s\n' 500000000000005 700000000000007 600000000000006 800000000000008 > "$DIR/seq"
echo 1 > "$DIR/n"
GEN_IMEI_PAIR random random
check "IMEIs from before the swap skipped" "700000000000007 800000000000008" "$_IMEI1 $_IMEI2"
SAVE_SWAP_STATE random random "" "" 900000000000009 900000000000010
check "second swap keeps the real previous IMEIs" "500000000000005 600000000000006" \
    "$(_pending_value OLD_IMEI1) $(_pending_value OLD_IMEI2)"
rm "$_SWAP_PENDING"

# ── airplane mode
: > "$DIR/at"
_at() { echo "$1" >> "$DIR/at"; }
uci set glconfig.general.airplane_mode=1
MODEM_RESET_FOR_PRIVACY >/dev/null; _rc=$?
check "airplane mode: radio only turned off" "0 AT+CFUN=4" "$_rc $(tr '\n' ' ' < "$DIR/at" | sed 's/ $//')"

# ── what each operation clears
CLEAR_REPEATER() { echo repeater >> "$DIR/cleared"; }
PRUNE_SIM_RECORDS() { echo sims >> "$DIR/cleared"; }
CLEAR_SYSLOG() { echo syslog >> "$DIR/cleared"; }
CLEAR_WIFI_LOG() { echo wifi >> "$DIR/cleared"; }
SCRUB_ESIM_LOG() { echo esim >> "$DIR/cleared"; }
cleared() { : > "$DIR/cleared"; "$1"; tr '\n' ' ' < "$DIR/cleared" | sed 's/ $//'; }
check "rotation, settings off" syslog "$(cleared CLEAR_AFTER_IMEI_ROTATION)"
uci set blue-merle.options.clear_repeater=identity; uci set blue-merle.options.clear_sim_records=1
check "rotation, settings on" "repeater sims syslog" "$(cleared CLEAR_AFTER_IMEI_ROTATION)"
check "wireless rotation, identity only" "" "$(cleared CLEAR_AFTER_WIRELESS_ROTATION)"
uci set blue-merle.options.clear_repeater=all
check "wireless rotation, every rotation" repeater "$(cleared CLEAR_AFTER_WIRELESS_ROTATION)"
check "IMEI rotation, every rotation" "repeater sims syslog" "$(cleared CLEAR_AFTER_IMEI_ROTATION)"
uci set blue-merle.options.clear_repeater=bogus
check "unknown repeater setting is off" off "$(_repeater_mode)"
uci set blue-merle.options.clear_repeater=off; uci set blue-merle.options.clear_sim_records=0
check "restore clears all" "repeater sims wifi esim syslog" "$(cleared CLEAR_ALL_TRACES)"

exit "$FAILS"
