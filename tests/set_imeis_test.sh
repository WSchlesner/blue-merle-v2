#!/bin/sh
# Host test for SET_IMEIS: its result must follow the modem, not the WebUI refresh.
# Usage: sh tests/set_imeis_test.sh
cd "$(dirname "$0")/.." || exit 1
_BM_LIB=files/lib/blue-merle
. files/lib/blue-merle/functions.sh

A=111111111111111
B=222222222222222
WRITE_OK=1 STORE=1 UBUS_RC=0 FAILS=0

sleep() { :; }
ubus() { return "$UBUS_RC"; }
# Stub modem: remembers written IMEIs unless STORE=0.
gl_modem() {
    _cmd=$6
    case "$_cmd" in
        AT+EGMR=1,*)
            [ "$WRITE_OK" = 1 ] || { echo ERROR; return 0; }
            _value=${_cmd#*\"}; _value=${_value%\"}
            if [ "$STORE" = 1 ]; then
                case "$_cmd" in AT+EGMR=1,7,*) echo "$_value" > "$DIR/7" ;; *) echo "$_value" > "$DIR/11" ;; esac
            fi
            echo OK ;;
        AT+EGMR=0,7)  echo "+EGMR: \"$(cat "$DIR/7")\""; echo OK ;;
        AT+EGMR=0,11) echo "+EGMR: \"$(cat "$DIR/11")\""; echo OK ;;
        *) echo OK ;;
    esac
}

# $1 = name, $2 = expected status
check() {
    echo 000000000000000 > "$DIR/7"; echo 000000000000000 > "$DIR/11"
    SET_IMEIS "$A" "$B" >/dev/null 2>&1
    _rc=$?
    if [ "$_rc" = "$2" ]; then echo "PASS $1"; else echo "FAIL $1 (got $_rc)"; FAILS=1; fi
}

DIR=$(mktemp -d)
trap 'rm -f "$DIR/7" "$DIR/11"; rmdir "$DIR"' EXIT

check "write and refresh succeed" 0
UBUS_RC=4; check "refresh fails after a good write" 0; UBUS_RC=0
WRITE_OK=0; check "modem rejects the write" 1; WRITE_OK=1
STORE=0; check "modem says OK but keeps the old IMEI" 1; STORE=1
exit "$FAILS"
