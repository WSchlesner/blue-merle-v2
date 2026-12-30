# Sourced by run.sh: installs Blue-Merle into a throwaway container and fakes
# the parts of the router it talks to. Every identifier here is made up.
# Needs $REPO.

F_IMEI1=352000067890123
F_IMEI2=352000067890131
F_USB=a1b2c3d4
F_ULA=fdaa:bbbb:cccc::/48
F_STA_MAC=02:00:00:aa:00:01

_install_files() {
    mkdir -p /lib/blue-merle /usr/share/blue-merle /etc/config/cellular /etc/init.d \
        /stub /u /m /root/esim /data/vendor/wifi
    cp "$REPO"/files/lib/blue-merle/* /lib/blue-merle/
    cp "$REPO"/files/usr/share/blue-merle/*.json /usr/share/blue-merle/
    cp "$REPO"/files/usr/bin/blue-merle /usr/bin/blue-merle
    cp "$REPO"/files/usr/libexec/blue-merle /stub/libexec
}

# UCI values are one file per key under /u.
_stub_uci() {
    cat > /stub/uci <<'S'
#!/bin/sh
while :; do case "$1" in -q) shift;; -c) shift 2;; *) break;; esac; done
case "$1" in
    get) [ -f "/u/$2" ] && cat "/u/$2" ;;
    set) v=${2#*=}; echo "$v" > "/u/${2%%=*}" ;;
    delete) [ -f "/u/$2" ] && rm "/u/$2" ;;
    commit) : ;;
esac
S
}

# Keeps the two IMEIs in /m/7 and /m/11.
_stub_modem() {
    cat > /stub/gl_modem <<'S'
#!/bin/sh
u=$4; c=$6
case "$c" in
    AT+EGMR=1,*) f=${c#AT+EGMR=1,}; f=${f%%,*}; v=${c#*\"}; echo "${v%\"}" > /m/$f; echo OK ;;
    AT+EGMR=0,*) echo "+EGMR: \"$(cat /m/${c##*,})\""; echo OK ;;
    AT+CIMI) echo "00101000000000$u"; echo OK ;;
    AT+QCCID) echo "+QCCID: 8900000000000000000$u"; echo OK ;;
    'AT+CPIN?') echo "+CPIN: READY" ;;
    'AT+CEREG?') echo "+CEREG: 0,1" ;;
    'AT+CFUN?') echo "+CFUN: 1" ;;
    *) echo OK ;;
esac
S
}

_stub_services() {
    for n in ubus logger wifi ip pkill sleep; do printf '#!/bin/sh\nexit 0\n' > /stub/$n; done
    printf '#!/bin/sh\n[ "$1" != wpa_supplicant ]\n' > /stub/pidof
    printf '#!/bin/sh\necho "$*" >> /tmp/dmesg-calls\n' > /stub/dmesg
    printf '#!/bin/sh\n[ "$1" = list ] && [ ! -f /tmp/rep-stopped ] && echo repeater\nexit 0\n' > /stub/ubus
    # Records each call together with the station's state at that moment.
    cat > /etc/init.d/repeater <<'S'
#!/bin/sh
echo "$1 station_off=$(cat /u/wireless.sta.disabled 2>/dev/null)" >> /tmp/rep
[ "$1" = stop ] && touch /tmp/rep-stopped
[ "$1" = start ] && rm -f /tmp/rep-stopped
exit 0
S
    cp /stub/wifi /etc/init.d/gl_screen
    cp /stub/wifi /etc/init.d/log
    # Called by full path. Removed first: it is a link to busybox.
    rm -f /sbin/poweroff
    cp /stub/wifi /sbin/poweroff
    chmod +x /stub/* /etc/init.d/repeater /etc/init.d/gl_screen /etc/init.d/log /sbin/poweroff
}

_seed_identity() {
    echo "$F_IMEI1" > /m/7
    echo "$F_IMEI2" > /m/11
    echo "$F_USB" > /etc/adb_devid
    echo "$F_ULA" > /u/network.globals.ula_prefix
    echo station > /u/wireless.sta
    echo "$F_STA_MAC" > /u/wireless.sta.macaddr
    echo Home > /u/wireless.sta.ssid
    for i in wifi2g guest2g; do
        echo iface > /u/wireless.$i
        echo 02:00:00:bb:00:01 > /u/wireless.$i.macaddr
        echo SSID > /u/wireless.$i.ssid
        echo factory-key > /u/wireless.$i.key
    done
    echo router > '/u/system.@system[0].hostname'
}

# A persistent log with old identifiers, and Wi-Fi files naming a network.
_seed_traces() {
    echo /etc/sys_log > '/u/system.@system[0].log_file'
    echo 262144 > '/u/system.@system[0].log_size'
    echo 'old imsi 001010000000009' > /etc/sys_log
    echo 'old imei 352000067890123' > /tmp/sys_log
    for f in hostapd-wlan0.log wpa_supplicant-wlan4.log wpa_supplicant-wlan4.conf; do
        echo Home > /data/vendor/wifi/$f
    done
}

fake_router() {
    _install_files
    _stub_uci
    _stub_modem
    _stub_services
    export PATH=/stub:$PATH
    _seed_identity
    _seed_traces
}
