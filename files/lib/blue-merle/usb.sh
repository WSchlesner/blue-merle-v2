#!/usr/bin/env ash
# blue-merle v2 - the USB serial number a connected computer sees.
# Sourced by privacy.sh, which provides _rand_hex and _save_factory_ids.

# GL copies this file to the USB gadget at startup.
_USB_SERIAL_FILE=/etc/adb_devid
_USB_GADGET=/sys/kernel/config/usb_gadget/g1
_USB_CONTROLLERS=/sys/class/udc
# Reads "host" while the port is running a drive or other USB device.
_USB_MODE=/sys/bus/platform/devices/a600000.ssusb/mode

_set_usb_serial() {
    [ -n "$1" ] && [ -f "$_USB_SERIAL_FILE" ] || return 0
    printf '%s\n' "$1" > "$_USB_SERIAL_FILE"
}

ROTATE_USB_SERIAL() {
    _save_factory_ids
    _opt_enabled rotate_usb && [ -s "$_USB_SERIAL_FILE" ] \
        && _set_usb_serial "$(_rand_hex 4)"
    return 0
}

# Nothing plugged in: no computer is attached and the port is not a host.
_usb_idle() {  # $1 = controller
    [ -n "$1" ] \
        && [ "$(cat "$_USB_CONTROLLERS/$1/state" 2>/dev/null)" = "not attached" ] \
        && [ "$(cat "$_USB_MODE" 2>/dev/null)" != host ]
}

# $1 = controller to attach the gadget to, empty to detach it.
_write_controller() { echo "$1" > "$_USB_GADGET/UDC" 2>/dev/null; }

_attached_to() { [ "$(cat "$_USB_GADGET/UDC" 2>/dev/null)" = "$1" ]; }

_attach_usb() {  # $1 = controller
    local _tries=0
    while [ "$_tries" -lt 3 ]; do
        _write_controller "$1"
        _attached_to "$1" && return 0
        sleep 1
        _tries=$((_tries + 1))
    done
    return 1
}

# The gadget copies the serial when it is attached to its controller, so it is
# detached and attached again - only with nothing plugged in, so no connection
# is ever dropped. Otherwise the new serial applies at the next restart.
APPLY_USB_SERIAL() {
    local _serial _udc _live="$_USB_GADGET/strings/0x409/serialnumber"
    _serial=$(cat "$_USB_SERIAL_FILE" 2>/dev/null)
    [ -n "$_serial" ] && [ -f "$_live" ] || return 0
    [ "$(cat "$_live")" != "$_serial" ] || return 0
    _udc=$(cat "$_USB_GADGET/UDC" 2>/dev/null)
    if ! _usb_idle "$_udc"; then
        _log info "USB serial applies after a restart: USB is in use"
        return 0
    fi
    _write_controller ""
    echo "$_serial" > "$_live"
    _attach_usb "$_udc" || _log warning "USB: could not reconnect; restart the router"
}
