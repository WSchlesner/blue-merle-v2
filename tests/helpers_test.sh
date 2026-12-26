#!/bin/sh
# Host tests for the eSIM log scrub, LAN MAC helpers and radio state.
# Usage: sh tests/helpers_test.sh
cd "$(dirname "$0")/.." || exit 1
_BM_LIB=files/lib/blue-merle
. files/lib/blue-merle/functions.sh

FAILS=0
# $1 = name, $2 = expected, $3 = actual
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got '$3')"; FAILS=1; fi
}

DIR=$(mktemp -d)
trap 'rm -f "$DIR/log" "$DIR/sets" "$DIR/clock" "$DIR/cfun" "$DIR/busy" "$DIR/status" "$DIR/warning"; rmdir "$DIR"' EXIT

uci() {
    [ "$1" = -q ] && shift
    case "$1 $2" in
        "get blue-merle.factory.slot1_imei") echo 111111111111111 ;;
        "get blue-merle.factory.slot2_imei") echo 222222222222222 ;;
        "get network.@device[0].name") echo br-lan ;;
        "get network.@device[1].name") echo eth0 ;;
        "get network.@device[0].macaddr") echo aa:bb:cc:00:00:01 ;;
        "get "*) return 1 ;;
        "set "*) echo "$2" >> "$DIR/sets" ;;
    esac
}

_ESIM_LOG="$DIR/log"
printf 'imei:111111111111111\n222222222222222,333333333333333\neid 89049032000000000000000000000001 t 1798134315\n' > "$_ESIM_LOG"
_inode=$(ls -i "$_ESIM_LOG" | awk '{print $1}')
SCRUB_ESIM_LOG
check "every IMEI blanked, longer numbers kept" \
    "imei:000000000000000 000000000000000,000000000000000 eid 89049032000000000000000000000001 t 1798134315" \
    "$(tr '\n' ' ' < "$_ESIM_LOG" | sed 's/ $//')"
check "log rewritten in place" "$_inode" "$(ls -i "$_ESIM_LOG" | awk '{print $1}')"

check "LAN MAC read" aa:bb:cc:00:00:01 "$(READ_LAN_MAC)"
: > "$DIR/sets"
SET_LAN_MAC 02:00:00:00:00:09
check "both LAN devices set" \
    "network.@device[0].macaddr=02:00:00:00:00:09 network.@device[1].macaddr=02:00:00:00:00:09" \
    "$(tr '\n' ' ' < "$DIR/sets" | sed 's/ $//')"
: > "$DIR/sets"
SET_LAN_MAC ""
check "empty MAC changes nothing" "" "$(cat "$DIR/sets")"

for _case in "1:on" "4:off" "0:off"; do
    gl_modem() { printf '+CFUN: %s\nOK\n' "${_case%:*}"; }
    check "radio state for CFUN ${_case%:*}" "${_case#*:}" "$(READ_RADIO_STATE)"
done
gl_modem() { :; }
check "radio state with silent modem" unknown "$(READ_RADIO_STATE)"

# Cancel window: only "no tap" (exit 1) may go ahead.
_screen_splash() { :; }
_screen_restore_display() { :; }
logger() { :; }
for _case in "1:go" "0:stop" "2:stop" "127:stop"; do
    _tap_status=${_case%:*}
    fake_touch() { return "$_tap_status"; }
    eval "$(sed -n '/^_sim_swap_confirm()/,/^}/p' files/lib/blue-merle/functions.sh | sed 's#/usr/bin/blue-merle-touch#fake_touch#')"
    if _sim_swap_confirm >/dev/null; then _got=go; else _got=stop; fi
    check "confirm with touch status ${_tap_status}" "${_case#*:}" "$_got"
done

# Startup radio guard: fake modem state kept in files.
_GUARD_STATUS="$DIR/status"; _GUARD_WARNING="$DIR/warning"
_uptime() { _t=$(cat "$DIR/clock"); echo $((_t + 1)) > "$DIR/clock"; echo "$_t"; }
sleep() { :; }
_stamp() { cat "$DIR/clock"; }
_early_at() {
    case "$1" in
        'AT+CFUN?')
            _b=$(cat "$DIR/busy")
            if [ "$_b" -gt 0 ] && [ "$(cat "$DIR/cfun")" = 4 ]; then
                echo $((_b - 1)) > "$DIR/busy"; return 0
            fi
            printf '+CFUN: %s\r\nOK\n' "$(cat "$DIR/cfun")" ;;
        'AT+CFUN=4') [ "$STUCK" = 1 ] || echo 4 > "$DIR/cfun" ;;
    esac
}
guard() {  # $1 = starting CFUN, $2 = 1 if the radio ignores the command,
           # $3 = queries left unanswered while the radio turns off
    echo 100 > "$DIR/clock"; echo "$1" > "$DIR/cfun"; STUCK=$2
    echo "${3:-0}" > "$DIR/busy"
    RADIO_GUARD
    cat "$_GUARD_WARNING" 2>/dev/null | cut -c1-19
}
check "radio not started: off, no warning" "" "$(guard 0 0)"
check "modem busy after the command: no warning" "" "$(guard 0 0 3)"
check "radio already on: warns" "The radio was on br" "$(guard 1 0)"
check "a later clean startup clears the warning" "" "$(guard 0 0)"
check "radio stays on: warns" "The radio could not" "$(guard 1 1)"
check "status records before and after" "radio_before=1 radio_after=1" "$(cut -d' ' -f2,3 "$_GUARD_STATUS")"
check "status records when the command went out" "start=100 answered=102 sent=102" "$(cut -d' ' -f4- "$_GUARD_STATUS")"

# A startup that needs no guard drops the previous warning.
eval "$(grep -v '^\. ' "$(dirname "$0")/../files/etc/init.d/blue-merle-radio-guard")"
_airplane_mode_on() { return 1; }
echo old > "$_GUARD_WARNING"; start
check "normal startup drops an old warning" "gone" "$([ -f "$_GUARD_WARNING" ] && echo kept || echo gone)"

exit "$FAILS"
