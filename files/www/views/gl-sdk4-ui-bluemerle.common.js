// Blue Merle page in GL's web interface: status and actions.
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
            warning: 'The Mudi writes temporary IMEIs and POWERS OFF. Swap the SIM while it is off.'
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
        return h('gl-button', { attrs: attrs, style: { margin: '0 8px 8px 0' }, on: { click: click } }, label);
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
                button(h, { type: chosen.type }, vm.start, 'Yes, ' + chosen.label),
                button(h, {}, function () { vm.pending = ''; }, 'Cancel')
            ];
        }
        return Object.keys(ACTIONS).map(function (key) {
            return button(h, { type: ACTIONS[key].type, disabled: vm.running },
                function () { vm.ask(key); }, ACTIONS[key].label);
        });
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
        top.push(h('div', { staticClass: 'btns' }, [button(h, {}, this.load, 'Refresh')]));

        var bottom = actions(h, this);
        if (this.note) { bottom.push(h('p', { style: { color: 'var(--text-regular)' } }, this.note)); }
        if (this.log) {
            var pre = { whiteSpace: 'pre-wrap', maxHeight: '320px', overflow: 'auto', color: 'var(--text-regular)' };
            bottom.push(h('pre', { style: pre }, this.log));
        }
        return h('div', { style: { padding: '20px 0' } }, [card(h, 'Blue Merle', top), card(h, 'Actions', bottom)]);
    }

    return {
        name: 'bluemerle',
        data: function () {
            return { status: null, error: '', pending: '', running: false, log: '', note: '', action: '' };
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
