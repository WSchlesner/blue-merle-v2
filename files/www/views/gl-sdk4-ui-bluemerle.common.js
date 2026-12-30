// Blue Merle page in GL's web interface (status only).
// GL fetches this file, evaluates it and uses the result as a Vue component.
module.exports = {
    name: 'bluemerle',
    data: function () {
        return { status: null, error: '', loading: false };
    },
    created: function () {
        this.load();
    },
    methods: {
        load: function () {
            var self = this;
            self.loading = true;
            self.error = '';
            window.$rpcRequest('call', ['sid', 'bluemerle', 'get_status', {}])
                .then(function (result) {
                    if (!result || result.error) {
                        self.error = (result && result.error) || 'No answer from the router';
                    } else {
                        self.status = result;
                    }
                })
                .catch(function () { self.error = 'The router did not answer'; })
                .then(function () { self.loading = false; });
        },
        rows: function () {
            var s = this.status;
            var radio = { on: 'On', off: 'Off' }[s.radio] || 'Unknown';
            return [
                ['Version', s.version],
                ['SIM 1 IMEI', s.imei1],
                ['SIM 2 / eSIM IMEI', s.imei2],
                ['Wi-Fi name', s.ssid],
                ['Hostname', s.hostname],
                ['Radio', s.airplane === '1' ? radio + ' (airplane mode)' : radio],
                ['Last IMEI rotation', s.last_imei_rotate || 'Never'],
                ['Last wireless rotation', s.last_wireless_rotate || 'Never']
            ];
        }
    },
    render: function (h) {
        var body = [];
        if (this.error) {
            body.push(h('p', { style: { color: '#d9534f' } }, this.error));
        }
        if (this.status && this.status.swap_pending === '1') {
            body.push(h('p', 'A SIM swap is unfinished. It is retried the next time the Mudi starts.'));
        }
        if (this.status && this.status.last_error) {
            body.push(h('p', { style: { color: '#d9534f' } }, 'Last error: ' + this.status.last_error));
        }
        if (this.status) {
            body.push(h('table', { style: { width: '100%', borderCollapse: 'collapse', color: 'var(--text-regular)' } },
                this.rows().map(function (row) {
                    return h('tr', [
                        h('td', { style: { padding: '8px 0', width: '45%', color: 'var(--text-weak)' } }, row[0]),
                        h('td', { style: { padding: '8px 0', fontFamily: 'monospace' } }, row[1] || '-')
                    ]);
                })));
        }
        body.push(h('div', { staticClass: 'btns', style: { marginTop: '16px' } }, [
            h('gl-button', {
                attrs: { type: 'primary', disabled: this.loading },
                on: { click: this.load }
            }, this.loading ? 'Loading...' : 'Refresh')
        ]));
        return h('div', { style: { padding: '20px 0' } }, [
            h('gl-card', { attrs: { title: 'Blue Merle' } }, [h('div', { staticClass: 'card-main' }, body)])
        ]);
    }
};
