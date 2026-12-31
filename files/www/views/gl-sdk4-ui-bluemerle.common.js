// Blue Merle page in GL's web interface: status, actions and settings.
// GL fetches this file, evaluates it and uses the result as a Vue component.
module.exports = (function () {
    var POLL_MS = 2000;
    var ACTIONS = {
        rotate: {
            label: 'Rotate IMEIs', type: 'primary',
            warning: 'Both SIM slots get new IMEIs. The mobile connection drops until the modem registers again.'
        },
        rotate_wireless: {
            label: 'Rotate Wireless/System', type: 'primary',
            warning: 'New Wi-Fi names, addresses and passwords. Wi-Fi devices are disconnected and need the new password.'
        },
        sim_swap: {
            label: 'SIM Swap', type: 'danger',
            warning: 'The Mudi writes temporary IMEIs and POWERS OFF, and this panel returns to the login page. '
                + 'Swap the SIM while the Mudi is off, then turn it on.'
        },
        restore: {
            label: 'Restore Factory', type: 'danger',
            warning: 'Your real factory identity comes back and is seen by your carrier. Randomization on boot is turned off.'
        }
    };
    var LABELS = [['version', 'Version'], ['imei1', 'SIM 1 IMEI'], ['imei2', 'SIM 2 / eSIM IMEI'],
        ['ssid', 'Wi-Fi name'], ['hostname', 'Hostname'], ['radio', 'Radio'],
        ['last_imei_rotate', 'Last IMEI rotation'], ['last_wireless_rotate', 'Last wireless rotation']];
    var RED = { color: '#d9534f' };
    // [setting, status field, label]
    var BOOT = ['randomize_on_boot', 'opt_boot', 'Randomize identity on boot'];
    var WIRELESS = [['randomize_mac', 'opt_mac', 'Rotate BSSIDs / MACs'],
        ['randomize_ssid', 'opt_ssid', 'Rotate Wi-Fi names'],
        ['randomize_password', 'opt_password', 'Rotate Wi-Fi password'],
        ['randomize_hostname', 'opt_hostname', 'Rotate hostname'],
        ['rotate_usb', 'opt_usb', 'Rotate USB serial'], ['rotate_ipv6', 'opt_ipv6', 'Rotate IPv6 prefix']];
    var TOUCH = ['touch_enabled', 'touch_enabled', 'Hold the clock for 2 seconds to start a SIM swap'];
    var SIMS = ['clear_sim_records', 'opt_clear_sim',
        'Forget records of SIMs not inserted, on IMEI rotation and SIM swap'];
    var MODES = [['random', 'Random'], ['deterministic', 'Deterministic (IMSI-keyed)'], ['static', 'Static (manual)']];
    // [setting, status field, label, choices]
    var PRIVACY = [
        ['log_level', 'log_level', 'Blue Merle log level',
            [['none', 'No Logs'], ['min', 'Min Logs'], ['verbose', 'Verbose Logs']]],
        ['syslog_store', 'syslog_store', 'System log',
            [['memory', 'Keep in memory only'], ['storage', 'Keep on storage, identifiers cleaned']]],
        ['clear_repeater', 'opt_clear_repeater', 'Forget saved repeater networks',
            [['off', 'Off'], ['identity', 'On IMEI rotation and SIM swap'],
                ['all', 'On every rotation, including at startup']]]];

    function request(method, args) {
        return window.$rpcRequest('call', ['sid', 'bluemerle', method, args || {}]).then(function (result) {
            if (!result || result.error) {
                throw new Error((result && result.error) || 'No answer from the router');
            }
            return result;
        });
    }

    function value(status, key) {
        if (key === 'radio') {
            var radio = { on: 'On', off: 'Off' }[status.radio] || 'Unknown';
            return status.airplane === '1' ? radio + ' (airplane mode)' : radio;
        }
        return status[key] || (key.indexOf('last_') === 0 ? 'Never' : '-');
    }

    var methods = {
        load: function () {
            var self = this;
            self.error = '';
            return request('get_status')
                .then(function (status) { self.status = status; })
                .catch(function (e) { self.error = e.message || 'The router did not answer'; });
        },
        // Picks up an operation that is already running.
        check: function () {
            var self = this;
            return request('get_log').then(function (r) {
                self.log = r.log;
                if (r.running) { self.follow(''); }
            }).catch(function () {});
        },
        save: function (key, field, value) {
            var self = this;
            self.saved = '';
            self.saveError = '';
            self.status[field] = value;
            return request('set_option', { key: key, value: value })
                .then(function () { return self.load(); })
                .then(function () { self.saved = 'Saved'; })
                .catch(function (e) {
                    var message = e.message || 'The router did not answer';
                    return self.load().then(function () { self.saveError = message; });
                });
        },
        ask: function (action) {
            this.pending = action;
            this.error = '';
        },
        start: function () {
            var self = this;
            var action = this.pending;
            this.pending = '';
            this.running = true;
            this.log = '';
            return request('start_action', { action: action })
                .then(function () { self.follow(action); })
                .catch(function (e) {
                    self.running = false;
                    self.error = e.message || 'The router did not answer';
                });
        },
        follow: function (action) {
            this.running = true;
            this.action = action;
            this.quiet = 0;
            this.lost = 0;
            this.note = action === 'sim_swap' ? 'The Mudi powers off when this finishes.' : '';
            this.schedule();
        },
        schedule: function () {
            clearTimeout(this.timer);
            this.timer = setTimeout(this.poll, POLL_MS);
        },
        poll: function () {
            var self = this;
            return request('get_log').then(function (r) {
                self.lost = 0;
                self.log = r.log;
                self.quiet = r.running ? 0 : self.quiet + 1;
                // Twice, so a job that has not appeared yet is not taken for finished.
                if (self.quiet < 2) { return self.schedule(); }
                self.running = false;
                self.note = 'Finished. Check the log below.';
                return self.load();
            }).catch(function () {
                // Rotations restart the local network for a moment.
                self.lost += 1;
                if (self.action === 'sim_swap' && self.lost > 3) {
                    self.note = 'The Mudi is off. Swap the SIM, then turn it on.';
                    return;
                }
                self.note = 'Waiting for the Mudi to answer...';
                self.schedule();
            });
        }
    };

    function button(h, attrs, click, label) {
        var style = { margin: '0 8px 8px 0' };
        if (attrs.type === 'danger') {
            // GL's theme has no red button of its own.
            style.background = style.borderColor = '#d9534f';
            style.color = '#fff';
            style.opacity = attrs.disabled ? '0.5' : '1';
        }
        return h('gl-button', { attrs: attrs, style: style, on: { click: click } }, label);
    }

    function row(h, buttons) {
        return h('div', { style: { display: 'flex', flexWrap: 'wrap' } }, buttons);
    }

    function heading(h, text) {
        return h('h4', { style: { margin: '18px 0 8px', color: 'var(--text-title)' } }, text);
    }

    function tick(h, vm, option) {
        var value = vm.status[option[1]];
        // Unticked only if saved as 0, except SIM records, ticked only if 1.
        var on = option[0] === 'clear_sim_records' ? value === '1' : value !== '0';
        // GL's panel has its own switch and no checkbox. The label needs the theme's color.
        var style = { display: 'flex', alignItems: 'center', padding: '4px 0', color: 'var(--text-regular)' };
        return h('div', { style: style }, [h('gl-switch', {
            attrs: { size: 'small', value: on },
            on: { change: function (checked) { return vm.save(option[0], option[1], checked ? '1' : '0'); } }
        }), h('span', { style: { marginLeft: '10px' } }, option[2])]);
    }

    function field(h, label, control) {
        return h('div', { style: { padding: '4px 0', color: 'var(--text-regular)' } },
            [h('span', { style: { display: 'inline-block', minWidth: '45%' } }, label), control]);
    }

    function select(h, vm, spec) {
        var choices = spec[3].map(function (c) {
            return h('el-option', { key: c[0], attrs: { value: c[0], label: c[1] } });
        });
        return field(h, spec[2], h('el-select', {
            attrs: { value: vm.status[spec[1]] },
            style: { width: '280px' },
            on: { change: function (value) { return vm.save(spec[0], spec[1], value); } }
        }, choices));
    }

    // Saved when the field is left or Enter is pressed.
    function input(h, vm, key, label) {
        return field(h, label, h('el-input', {
            attrs: { value: vm.status[key] },
            style: { width: '280px' },
            on: {
                input: function (value) { vm.status[key] = value; },
                change: function (value) { if (value) { return vm.save(key, key, value.trim()); } }
            }
        }));
    }

    function slot(h, vm, number, label) {
        var mode = 'imei_mode_slot' + number;
        var parts = [select(h, vm, [mode, mode, label, MODES])];
        if (vm.status[mode] === 'static') {
            parts.push(input(h, vm, 'static_imei_slot' + number, 'Static IMEI (15 digits)'));
        }
        return h('div', parts);
    }

    function settings(h, vm) {
        var ticks = function (option) { return tick(h, vm, option); };
        var body = [heading(h, 'Wireless/System rotation'), ticks(BOOT),
            h('div', { style: { paddingLeft: '22px' } }, WIRELESS.map(ticks)),
            heading(h, 'IMEI rotation'), slot(h, vm, 1, 'SIM 1'), slot(h, vm, 2, 'SIM 2 / eSIM'),
            input(h, vm, 'register_timeout', 'Re-attach timeout (10-600 seconds)'),
            heading(h, 'Touchscreen trigger'), ticks(TOUCH), heading(h, 'Privacy & Logging')];
        PRIVACY.forEach(function (spec) { body.push(select(h, vm, spec)); });
        body.push(ticks(SIMS));
        if (vm.saveError) { body.push(h('p', { style: RED }, vm.saveError)); }
        if (vm.saved) { body.push(h('p', { style: { color: '#1a7f3c' } }, vm.saved)); }
        return body;
    }

    function table(h, status) {
        var style = { width: '100%', borderCollapse: 'collapse', color: 'var(--text-regular)' };
        return h('table', { style: style }, LABELS.map(function (row) {
            return h('tr', [
                h('td', { style: { padding: '8px 0', width: '45%', color: 'var(--text-weak)' } }, row[1]),
                h('td', { style: { padding: '8px 0', fontFamily: 'monospace' } }, value(status, row[0]))
            ]);
        }));
    }

    function actions(h, vm) {
        var chosen = ACTIONS[vm.pending];
        if (chosen) {
            return [
                h('p', { style: { color: 'var(--text-regular)' } }, chosen.label + '? ' + chosen.warning),
                row(h, [button(h, { type: chosen.type }, vm.start, 'Yes, ' + chosen.label),
                    button(h, {}, function () { vm.pending = ''; }, 'Cancel')])
            ];
        }
        return [row(h, Object.keys(ACTIONS).map(function (key) {
            return button(h, { type: ACTIONS[key].type, disabled: vm.running },
                function () { vm.ask(key); }, ACTIONS[key].label);
        }))];
    }

    function card(h, title, body) {
        return h('gl-card', { attrs: { title: title }, style: { marginBottom: '20px' } },
            [h('div', { staticClass: 'card-main' }, body)]);
    }

    function render(h) {
        var s = this.status;
        var top = [];
        if (this.error) { top.push(h('p', { style: RED }, this.error)); }
        if (s && s.swap_pending === '1') {
            top.push(h('p', { style: RED }, 'A SIM swap is unfinished. It is retried the next time the Mudi starts.'));
        }
        if (s && s.last_error) { top.push(h('p', { style: RED }, 'Last error: ' + s.last_error)); }
        if (s) { top.push(table(h, s)); }
        top.push(h('div', { staticClass: 'btns' }, [button(h, { type: 'primary' }, this.load, 'Refresh')]));

        var bottom = actions(h, this);
        if (this.note) { bottom.push(h('p', { style: { color: 'var(--text-regular)' } }, this.note)); }
        if (this.log) {
            var pre = { whiteSpace: 'pre-wrap', maxHeight: '320px', overflow: 'auto', color: 'var(--text-regular)' };
            bottom.push(h('pre', { style: pre }, this.log));
        }
        var cards = [card(h, 'Blue Merle', top), card(h, 'Actions', bottom)];
        if (s) { cards.push(card(h, 'Settings', settings(h, this))); }
        return h('div', { style: { padding: '20px 0' } }, cards);
    }

    return {
        name: 'bluemerle',
        data: function () {
            return { status: null, error: '', pending: '', running: false, log: '', note: '', action: '', saved: '', saveError: '' };
        },
        created: function () {
            this.load();
            this.check();
        },
        beforeDestroy: function () {
            clearTimeout(this.timer);
        },
        methods: methods,
        render: render
    };
})();
