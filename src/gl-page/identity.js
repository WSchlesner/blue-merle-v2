// The status and identity tables of the Blue Merle page. Joined in front of page.js, which uses it.
var BlueMerleIdentity = (function () {
    // [label, current value, factory value]
    var ROWS = [['SIM 1 IMEI', 'imei1', 'factory_i1'], ['SIM 2 / eSIM IMEI', 'imei2', 'factory_i2'],
        ['Wi-Fi name', 'ssid', 'factory_ssid'], ['Guest Wi-Fi name', 'guest_ssid', 'factory_guest_ssid'],
        ['2.4 GHz BSSID', 'mac_2g', 'factory_mac_2g'], ['5 GHz BSSID', 'mac_5g', 'factory_mac_5g'],
        ['6 GHz BSSID', 'mac_6g', 'factory_mac_6g'], ['Repeater MAC', 'mac_sta', 'factory_mac_sta'],
        ['2.4 GHz guest BSSID', 'mac_guest2g', 'factory_mac_guest2g'],
        ['5 GHz guest BSSID', 'mac_guest5g', 'factory_mac_guest5g'],
        ['6 GHz guest BSSID', 'mac_guest6g', 'factory_mac_guest6g'],
        ['LAN MAC', 'mac_lan', 'factory_mac_lan'], ['Hostname', 'hostname', 'factory_host'],
        ['USB serial', 'usb_serial', 'factory_usb'], ['IPv6 local prefix', 'ula', 'factory_ula']];
    var PASSWORDS = [['Wi-Fi password', 'wifi2g_key', 'factory_wifi2g_key'],
        ['Guest Wi-Fi password', 'guest2g_key', 'factory_guest2g_key']];
    var LABELS = [['version', 'Version'], ['radio', 'Radio'],
        ['last_imei_rotate', 'Last IMEI rotation'], ['last_wireless_rotate', 'Last wireless rotation']];
    var HIDDEN = '\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022';

    // Passwords and factory values are only asked for when their button is pressed.
    function methods(request) {
        function toggle(vm, field, method) {
            vm.idError = '';
            if (vm[field]) {
                vm[field] = null;
                return Promise.resolve();
            }
            return request(method)
                .then(function (result) { vm[field] = result; })
                .catch(function (e) { vm.idError = e.message || 'The router did not answer'; });
        }
        return {
            toggleKeys: function () { return toggle(this, 'keys', 'get_passwords'); },
            toggleFactory: function () { return toggle(this, 'factory', 'get_factory'); },
            loadNetwork: function () {
                var self = this;
                return request('get_network')
                    .then(function (network) { self.network = network; })
                    .catch(function () { self.network = null; });
            }
        };
    }

    function line(h, label, cells) {
        var first = h('td', { style: { padding: '5px 12px 5px 0', color: 'var(--text-weak)' } }, label);
        return h('tr', [first].concat(cells.map(function (text) {
            return h('td', { style: { padding: '5px 12px 5px 0', fontFamily: 'monospace' } }, text);
        })));
    }

    function network(vm, slot) {
        var n = vm.network;
        if (!n) { return '-'; }
        return [n['reg' + slot], n['operator' + slot], n['signal' + slot]].filter(Boolean).join(', ') || '-';
    }

    function imsi(value) {
        return value === '__failed__' ? 'Could not read' : value || '-';
    }

    function rows(h, vm) {
        var factory = vm.factory;
        var pair = function (current, original) { return factory ? [current, original] : [current]; };
        var out = factory ? [line(h, '', ['Current', 'Factory'])] : [];
        ROWS.forEach(function (row) {
            var current = vm.status[row[1]] || '-';
            var live = vm.status.usb_live;
            if (row[1] === 'usb_serial' && live && live !== current) {
                current += ' (after USB reconnects)';
            }
            out.push(line(h, row[0], pair(current, factory && factory[row[2]] || '-')));
        });
        PASSWORDS.forEach(function (row) {
            var current = vm.keys ? vm.keys[row[1]] || '-' : HIDDEN;
            var original = vm.keys ? factory && factory[row[2]] || '-' : HIDDEN;
            out.push(line(h, row[0], pair(current, original)));
        });
        [1, 2].forEach(function (slot) {
            out.push(line(h, 'SIM ' + slot + ' network', pair(network(vm, slot), '')));
            if (factory) { out.push(line(h, 'SIM ' + slot + ' IMSI', pair(imsi(factory['imsi' + slot]), ''))); }
        });
        return out;
    }

    function body(h, vm) {
        var button = function (label, click) {
            return h('gl-button', { style: { margin: '12px 8px 0 0' }, on: { click: click } }, label);
        };
        var style = { width: '100%', borderCollapse: 'collapse', color: 'var(--text-regular)' };
        var out = [h('div', { style: { overflowX: 'auto' } }, [h('table', { style: style }, rows(h, vm))]),
            h('div', { style: { display: 'flex', flexWrap: 'wrap' } }, [
                button(vm.keys ? 'Hide passwords' : 'Show passwords', vm.toggleKeys),
                button(vm.factory ? 'Hide factory values' : 'Show factory values', vm.toggleFactory)])];
        if (vm.idError) { out.push(h('p', { style: { color: '#d9534f' } }, vm.idError)); }
        return out;
    }

    function value(status, key) {
        if (key === 'radio') {
            var radio = { on: 'On', off: 'Off' }[status.radio] || 'Unknown';
            return status.airplane === '1' ? radio + ' (airplane mode)' : radio;
        }
        return status[key] || (key.indexOf('last_') === 0 ? 'Never' : '-');
    }

    function summary(h, status) {
        var style = { width: '100%', borderCollapse: 'collapse', color: 'var(--text-regular)' };
        return h('table', { style: style }, LABELS.map(function (row) {
            return h('tr', [
                h('td', { style: { padding: '8px 0', width: '45%', color: 'var(--text-weak)' } }, row[1]),
                h('td', { style: { padding: '8px 0', fontFamily: 'monospace' } }, value(status, row[0]))
            ]);
        }));
    }

    return { methods: methods, body: body, summary: summary };
})();
