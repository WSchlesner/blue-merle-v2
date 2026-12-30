#!/bin/sh
# Host tests for the USB serial: rotation, applying it to an idle port, and the
# startup script.
# Usage: sh tests/usb_test.sh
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

_USB_SERIAL_FILE="$DIR/adb"; _BM_CONFIG="$DIR/cfg"
_USB_GADGET="$DIR/g1"; _USB_CONTROLLERS="$DIR/udc"; _USB_MODE="$DIR/mode"
_live="$DIR/g1/strings/0x409/serialnumber"
mkdir -p "$DIR/g1/strings/0x409" "$DIR/udc/ctl0"; : > "$_BM_CONFIG"
uci set blue-merle.factory.slot1_imei=111111111111111

# ── rotation
echo a1b2c3d4 > "$_USB_SERIAL_FILE"
ROTATE_USB_SERIAL
_new=$(cat "$_USB_SERIAL_FILE")
check "serial changed" yes "$([ "$_new" != a1b2c3d4 ] && echo "$_new" | grep -qxE '[0-9a-f]{8}' && echo yes)"
check "original saved first" a1b2c3d4 "$(uci get blue-merle.factory.usb_serial)"
uci set blue-merle.options.rotate_usb=0
ROTATE_USB_SERIAL
check "unticked serial kept" "$_new" "$(cat "$_USB_SERIAL_FILE")"
uci delete blue-merle.options.rotate_usb

# ── applying it to the port
# Records each attach or detach with the serial the port held at that moment.
_write_controller() {
    echo "${1:-detach}:$(cat "$_live")" >> "$DIR/writes"
    echo "$1" > "$_USB_GADGET/UDC"
}
# $1 = controller in use, $2 = its state, $3 = port mode
port() {
    echo "$1" > "$_USB_GADGET/UDC"; echo "$2" > "$DIR/udc/ctl0/state"; echo "$3" > "$_USB_MODE"
    echo old00000 > "$_live"; echo new11111 > "$_USB_SERIAL_FILE"
    : > "$DIR/writes"; : > "$DIR/logged"
}
result() { echo "$(cat "$_live") $(cat "$_USB_GADGET/UDC") $(tr '\n' ' ' < "$DIR/writes")"; }

port ctl0 "not attached" none; APPLY_USB_SERIAL
check "idle port: detach, set, attach" "new11111 ctl0 detach:old00000 ctl0:new11111 " "$(result)"
for _state in attached powered default addressed configured suspended; do
    port ctl0 "$_state" peripheral; APPLY_USB_SERIAL
    check "computer $_state: left alone" "old00000 ctl0 " "$(result)"
done
check "reason logged" 1 "$(($(grep -c 'after a restart' "$DIR/logged")))"
port ctl0 "not attached" host; APPLY_USB_SERIAL
check "port running a device: left alone" "old00000 ctl0 " "$(result)"
port "" "not attached" none; APPLY_USB_SERIAL
check "gadget not attached to a controller: left alone" "old00000  " "$(result)"
port ctl0 "not attached" none; rm "$DIR/udc/ctl0/state"; APPLY_USB_SERIAL
check "state unreadable: left alone" "old00000 ctl0 " "$(result)"
port ctl0 "not attached" none; echo new11111 > "$_live"; APPLY_USB_SERIAL
check "already current: no reconnect" "new11111 ctl0 " "$(result)"
_USB_GADGET="$DIR/none"; APPLY_USB_SERIAL
check "no gadget: nothing to do" 0 "$?"
_USB_GADGET="$DIR/g1"

# ── reconnecting
_write_controller() {
    echo x >> "$DIR/writes"
    [ -z "$1" ] && { : > "$_USB_GADGET/UDC"; return 0; }
    [ "$(($(wc -l < "$DIR/writes")))" -ge "$_WORKS_AT" ] && echo "$1" > "$_USB_GADGET/UDC"
}
port ctl0 "not attached" none; _WORKS_AT=3; APPLY_USB_SERIAL
check "second attempt succeeds, no warning" "ctl0 3 0" \
    "$(cat "$_USB_GADGET/UDC") $(($(wc -l < "$DIR/writes"))) $(($(grep -c reconnect "$DIR/logged")))"
port ctl0 "not attached" none; _WORKS_AT=99; APPLY_USB_SERIAL
check "three attempts, then a warning" "4 1" \
    "$(($(wc -l < "$DIR/writes"))) $(($(grep -c 'could not reconnect' "$DIR/logged")))"

# ── command-line status
eval "$(sed -n '/^_print_system_ids()/,/^}/p' files/usr/bin/blue-merle)"
ids() { _print_system_ids | tr '\n' '|'; }
uci set network.globals.ula_prefix=fdaa:bbbb:cccc::/48
echo new11111 > "$_USB_SERIAL_FILE"; echo new11111 > "$_live"
check "status: serial and prefix" \
    "  USB Serial: new11111|  IPv6 Prefix: fdaa:bbbb:cccc::/48|" "$(ids)"
echo old00000 > "$_live"
check "status: a waiting serial is pointed out" 1 "$(ids | grep -c 'still reports old00000')"
rm "$_live" "$_USB_SERIAL_FILE"; uci delete network.globals.ula_prefix
check "status: missing values" "  USB Serial: [none]|  IPv6 Prefix: [none]|" "$(ids)"

# ── startup script
eval "$(grep -v '^\. ' files/etc/init.d/blue-merle-usb)"
check "starts before GL's USB setup (04)" yes "$([ "$((1$START))" -lt 104 ] && echo yes)"
# $1 = randomize_on_boot, $2 = rotate_usb
startup() {
    uci set "blue-merle.options.randomize_on_boot=$1"; uci set "blue-merle.options.rotate_usb=$2"
    echo a1b2c3d4 > "$_USB_SERIAL_FILE"; boot
    [ "$(cat "$_USB_SERIAL_FILE")" = a1b2c3d4 ] && echo kept || echo changed
}
check "startup rotation on" changed "$(startup 1 1)"
check "startup rotation off" kept "$(startup 0 1)"
check "USB serial unticked" kept "$(startup 1 0)"

exit "$FAILS"
