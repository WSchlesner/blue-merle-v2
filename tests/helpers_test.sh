#!/bin/sh
# Host tests for the eSIM log scrub, LAN MAC helpers and radio state.
# Usage: sh tests/helpers_test.sh
cd "$(dirname "$0")/.." || exit 1
. files/lib/blue-merle/functions.sh

FAILS=0
# $1 = name, $2 = expected, $3 = actual
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got '$3')"; FAILS=1; fi
}

DIR=$(mktemp -d)
trap 'rm -f "$DIR/log" "$DIR/sets"; rmdir "$DIR"' EXIT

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
printf 'imei:111111111111111\nimei:222222222222222\nimei:333333333333333\n' > "$_ESIM_LOG"
_inode=$(ls -i "$_ESIM_LOG" | awk '{print $1}')
SCRUB_FACTORY_IMEIS
check "factory IMEIs blanked, others kept" \
    "imei:000000000000000 imei:000000000000000 imei:333333333333333" "$(tr '\n' ' ' < "$_ESIM_LOG" | sed 's/ $//')"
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

exit "$FAILS"
