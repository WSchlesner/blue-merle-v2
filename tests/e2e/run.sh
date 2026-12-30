#!/bin/sh
# End-to-end run of the real scripts against a fake router and modem.
# The steps build on each other, so their order matters.
# Usage: through tests/ci.sh, which runs in a throwaway container.
if [ "${BM_THROWAWAY_CONTAINER:-}" != 1 ]; then
    echo "end-to-end: writes under /etc and /lib - run tests/ci.sh in a container (see README)" >&2
    exit 2
fi
cd "$(dirname "$0")/../.." || exit 1
REPO=$(pwd)
. tests/e2e/fake_router.sh

OUT=/tmp/step.out
PENDING=/etc/blue-merle.sim-swap-pending
STATIC1=352000111111112
STATIC2=352000222222220
BAD_STATIC=352000111111113
FAILS=0

# $1 = name, $2 = got, $3 = expected
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; return; fi
    echo "FAIL $1 (got '$2', expected '$3')"; FAILS=1
}
# $1 = name, rest = command that must succeed
expect() {
    _name=$1; shift
    if "$@"; then echo "PASS $_name"; else echo "FAIL $_name"; FAILS=1; fi
}
# Run a step that must succeed; its output is kept in $OUT.
run() {
    _step=$1; shift
    "$@" > "$OUT" 2>&1
    _rc=$?
    check "$_step: exit status" "$_rc" 0
    [ "$_rc" = 0 ] || tail -20 "$OUT"
    if grep -E ': not found|syntax error' "$OUT"; then
        echo "FAIL $_step: shell error in the output"; FAILS=1
    fi
}

bm() { ash /usr/bin/blue-merle "$@"; }
web() { ash /stub/libexec "$@"; }
differs() { [ "$1" != "$2" ]; }
opt() { cat "/u/$1" 2>/dev/null; }
imei1() { cat /m/7; }
imei2() { cat /m/11; }
imeis() { echo "$(imei1)/$(imei2)"; }
usb() { cat /etc/adb_devid; }
ula() { opt network.globals.ula_prefix; }
sta_mac() { opt wireless.sta.macaddr; }
log_file() { opt 'system.@system[0].log_file'; }
valid_imei() { lua /lib/blue-merle/luhn.lua valid "$1"; }
# Value of field $1 in the JSON on stdin.
json() { K=$1 lua -e 'print(require("cjson").decode(io.read("*a"))[os.getenv("K")])'; }
# $1 = init script, $2 = action. As in rc.common, the script's own functions
# replace these defaults.
init_run() {
    ash -c "start() { return 0; }; boot() { start; }; . '$REPO/files/etc/init.d/$1'; $2"
}
# How many processes the touch service would hand to procd.
touch_instances() {
    ash -c "procd_open_instance() { echo opened; }; procd_set_param() { :; }
        procd_close_instance() { :; }
        . '$REPO/files/etc/init.d/blue-merle-touch'; start_service" | grep -c opened
}
identity() { echo "$(usb) $(ula) $(opt wireless.wifi2g.ssid) $(opt wireless.wifi2g.macaddr)"; }
# The second half of a SIM swap, as it runs at the next startup.
sim_swap_stage2() {
    ( . "$REPO/files/etc/init.d/blue-merle-sim-swap"; _wait_for_at() { return 0; }; start )
}

t_install() {
    run "install" bm install
    check "factory IMEIs are saved" \
        "$(opt blue-merle.factory.slot1_imei)/$(opt blue-merle.factory.slot2_imei)" "$F_IMEI1/$F_IMEI2"
    check "config is root-only" "$(stat -c %a /etc/config/blue-merle)" 600
    check "log moves to memory" "$(log_file)" /tmp/sys_log
    expect "old log in flash is removed" [ ! -f /etc/sys_log ]
}

t_stray_arguments() {
    _before=$(imeis)
    for _bad in "rotate static" "rotate -static" "sim-swap now" "rotate-wireless please" \
        "restore now"; do
        # shellcheck disable=SC2086 # the words are separate arguments
        bm $_bad > "$OUT" 2>&1
        check "$_bad: is refused" "$?" 1
    done
    for _cmd in "rotate -h" "sim-swap -h" "--help"; do
        # shellcheck disable=SC2086
        run "$_cmd" bm $_cmd
        expect "$_cmd shows the help" grep -q '^Usage' "$OUT"
    done
    check "stray arguments leave the IMEIs alone" "$(imeis)" "$_before"
    expect "stray arguments start no SIM swap" [ ! -f $PENDING ]
}

t_random() {
    run "random rotation" bm rotate
    expect "slot 1 IMEI changed" differs "$(imei1)" "$F_IMEI1"
    expect "slot 2 IMEI changed" differs "$(imei2)" "$F_IMEI2"
    expect "the two IMEIs differ" differs "$(imei1)" "$(imei2)"
    expect "slot 1 check digit is right" valid_imei "$(imei1)"
    expect "slot 2 check digit is right" valid_imei "$(imei2)"
}

t_static() {
    web "set:static_imei_slot1=$BAD_STATIC" > "$OUT" 2>&1
    check "wrong check digit is refused" "$(cat "$OUT")" '{"error":"IMEI check digit is wrong"}'
    check "refused value is not saved" "$(opt blue-merle.options.static_imei_slot1)" ""
    run "save static IMEI 1" web "set:static_imei_slot1=$STATIC1"
    run "save static IMEI 2" web "set:static_imei_slot2=$STATIC2"
    run "static rotation" bm rotate --static
    check "static IMEIs are written" "$(imeis)" "$STATIC1/$STATIC2"
}

t_deterministic() {
    run "deterministic rotation" bm rotate --deterministic
    _first=$(imeis)
    expect "each SIM gets its own IMEI" differs "$(imei1)" "$(imei2)"
    run "random rotation in between" bm rotate
    run "deterministic rotation again" bm rotate --deterministic
    check "deterministic IMEIs repeat" "$(imeis)" "$_first"
}

t_wireless() {
    _usb=$(usb) _ula=$(ula) _mac=$(sta_mac)
    run "wireless rotation" bm rotate-wireless
    expect "USB serial changed" differs "$(usb)" "$_usb"
    expect "IPv6 prefix changed" differs "$(ula)" "$_ula"
    expect "station MAC changed" differs "$(sta_mac)" "$_mac"
}

t_wireless_unticked() {
    run "turn USB serial rotation off" web set:rotate_usb=0
    run "turn IPv6 rotation off" web set:rotate_ipv6=0
    _usb=$(usb) _ula=$(ula)
    run "wireless rotation with both off" bm rotate-wireless
    check "USB serial is kept" "$(usb)" "$_usb"
    check "IPv6 prefix is kept" "$(ula)" "$_ula"
}

t_log_setting() {
    run "keep the log in storage" web set:syslog_store=storage
    check "log goes to storage" "$(log_file)" /etc/sys_log
    check "log size is restored" "$(opt 'system.@system[0].log_size')" 262144
    run "keep the log in memory" web set:syslog_store=memory
    check "log goes back to memory" "$(log_file)" /tmp/sys_log
    expect "log in flash is removed" [ ! -f /etc/sys_log ]
}

t_restore() {
    run "restore factory" bm restore --keep-options
    check "factory IMEIs are back" "$(imeis)" "$F_IMEI1/$F_IMEI2"
    check "factory USB serial is back" "$(usb)" "$F_USB"
    check "factory IPv6 prefix is back" "$(ula)" "$F_ULA"
    check "log setting is back" "$(log_file)" /etc/sys_log
}

t_status() {
    run "status for the admin page" web status
    check "status reports the IMEI" "$(json imei1 < "$OUT")" "$F_IMEI1"
    check "status reports installed" "$(json installed < "$OUT")" true
    run "status on the command line" bm status
    expect "status lists the USB serial" grep -qF "USB Serial: $(usb)" "$OUT"
    expect "status lists the IPv6 prefix" grep -qF "IPv6 Prefix: $(ula)" "$OUT"
    check "status lists the USB and IPv6 options" "$(grep -cE 'rotate_(usb|ipv6):' "$OUT")" 2
}

t_clear_repeater() {
    run "forget repeater networks" web set:clear_repeater=all
    echo Home > /u/wireless.sta.ssid
    run "wireless rotation that clears" bm rotate-wireless
    check "joined network is forgotten" "$(opt wireless.sta.ssid)" ""
}

t_sim_swap() {
    _before=$(imeis)
    run "SIM swap" bm sim-swap
    _temp=$(imeis)
    expect "temporary IMEIs are written" differs "$_temp" "$_before"
    check "swap state is root-only" "$(stat -c %a $PENDING)" 600
    run "SIM swap second stage" sim_swap_stage2
    expect "new IMEIs after the swap" differs "$(imeis)" "$_temp"
    expect "IMEIs differ from before the swap" differs "$(imeis)" "$_before"
    expect "swap state is cleared" [ ! -f $PENDING ]
}

t_airplane_restore() {
    echo 1 > /u/glconfig.general.airplane_mode
    run "restore in airplane mode" bm restore
    check "factory IMEIs are back in airplane mode" "$(imeis)" "$F_IMEI1/$F_IMEI2"
    expect "radio is left off" grep -q "airplane mode is on" "$OUT"
    rm /u/glconfig.general.airplane_mode
}

t_wifi_traces() {
    for _f in hostapd-wlan0.log wpa_supplicant-wlan4.log wpa_supplicant-wlan4.conf; do
        expect "$_f names no network" [ ! -s "/data/vendor/wifi/$_f" ]
    done
    expect "kernel log is cleared" [ -s /tmp/dmesg-calls ]
}

t_saved_networks() {
    _i=0
    for _s in Shop Home; do
        echo network > "/u/repeater.@network[$_i]"
        echo "$_s" > "/u/repeater.@network[$_i].ssid"
        echo "r,02:00:00:00:00:0$_i" > "/u/repeater.@network[$_i].macaddr"
        _i=$((_i + 1))
    done
    echo Home > /u/wireless.sta.ssid
    echo 1 > /u/blue-merle.options.randomize_mac
    run "wireless rotation with saved networks" bm rotate-wireless
    _shop=$(opt 'repeater.@network[0].macaddr')
    _home=$(opt 'repeater.@network[1].macaddr')
    expect "other network gets a new MAC" differs "$_shop" "r,02:00:00:00:00:00"
    check "joined network matches the station" "$_home" "r,$(sta_mac)"
    expect "networks do not share a MAC" differs "$_shop" "$_home"
}

t_repeater_service() {
    _want="stop station_off=1,start station_off=1,"
    : > /tmp/rep
    run "rotation with the repeater running" bm rotate-wireless
    check "repeater is stopped, then started (rotation)" "$(tr '\n' ',' < /tmp/rep)" "$_want"
    : > /tmp/rep
    run "restore with the repeater running" bm restore
    check "repeater is stopped, then started (restore)" "$(tr '\n' ',' < /tmp/rep)" "$_want"
    check "factory station MAC is back" "$(sta_mac)" "$F_STA_MAC"
}

t_startup() {
    echo 1 > /u/blue-merle.options.randomize_on_boot
    echo 1 > /u/blue-merle.options.rotate_usb
    _usb=$(usb)
    run "USB startup service" init_run blue-merle-usb boot
    _new=$(usb)
    expect "new USB serial at startup" differs "$_new" "$_usb"
    run "wireless startup service" init_run blue-merle-wireless boot
    check "wireless startup keeps that serial" "$(usb)" "$_new"
}

# OpenWrt's package install hook runs 'start' on every service in the package.
t_package_install() {
    echo 1 > /u/blue-merle.options.randomize_on_boot
    _before=$(identity)
    run "USB service at install" init_run blue-merle-usb start
    run "wireless service at install" init_run blue-merle-wireless start
    check "package install keeps the identity" "$(identity)" "$_before"
    echo 0 > /u/blue-merle.options.touch_enabled
    check "a turned-off trigger stays off" "$(touch_instances)" 0
    echo 1 > /u/blue-merle.options.touch_enabled
    check "a turned-on trigger starts" "$(touch_instances)" 1
}

# The page's toggle must save the choice before it starts the service.
t_touch_toggle() {
    printf '#!/bin/sh\necho "$1 $(cat /u/blue-merle.options.touch_enabled)" >> /tmp/touch\n' \
        > /etc/init.d/blue-merle-touch
    chmod +x /etc/init.d/blue-merle-touch
    echo 0 > /u/blue-merle.options.touch_enabled
    run "turn the trigger on" web set:touch_enabled=1
    check "the service starts with the new choice" "$(tr '\n' ',' < /tmp/touch)" \
        "enable 1,start 1,"
}

fake_router
for t in install stray_arguments random static deterministic wireless wireless_unticked log_setting \
    restore status clear_repeater sim_swap airplane_restore wifi_traces \
    saved_networks repeater_service package_install touch_toggle \
    startup; do
    "t_$t"
done
exit "$FAILS"
