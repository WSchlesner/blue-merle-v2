// The GL page must not start anything without a confirmation, and must follow
// an operation until it has finished.
const fs = require('fs');

const calls = [];
let running = true;
global.window = {
    $rpcRequest: (kind, params) => {
        const [, , method, args] = params;
        calls.push([method, args.action]);
        const replies = {
            get_status: { version: '1.1.0', radio: 'on' },
            get_log: { log: 'blue-merle: done.', running },
            start_action: { started: true },
        };
        return Promise.resolve(replies[method]);
    },
};

const file = 'files/www/views/gl-sdk4-ui-bluemerle.common.js';
const component = new Function('module', 'return eval(' + JSON.stringify(fs.readFileSync(file, 'utf8')) + ')')({});
const vm = component.data();
for (const name of Object.keys(component.methods)) vm[name] = component.methods[name].bind(vm);
const scheduled = [];
vm.schedule = () => scheduled.push(1);

const h = (tag, data, children) => ({ tag, data, children });
const nodes = (node, out = []) => {
    if (Array.isArray(node)) node.forEach((n) => nodes(n, out));
    else if (node && typeof node === 'object') {
        out.push(node);
        nodes(node.children !== undefined ? node.children : node.data, out);
    }
    return out;
};
const buttons = () => nodes(component.render.call(vm, h)).filter((n) => n.tag === 'gl-button');
const press = (label) => buttons().find((n) => n.children === label).data.on.click();
const started = () => calls.filter((c) => c[0] === 'start_action').map((c) => c[1]);

let failed = 0;
const check = (name, ok) => {
    console.log((ok ? 'PASS ' : 'FAIL ') + name);
    if (!ok) failed = 1;
};

(async () => {
    await vm.load();
    for (const label of ['Rotate IMEIs', 'Rotate Wireless/System', 'SIM Swap', 'Restore Factory']) {
        press(label);
        press('Cancel');
    }
    check('choosing and cancelling starts nothing', started().length === 0);

    press('SIM Swap');
    check('a confirmation is shown first', buttons().some((n) => n.children === 'Yes, SIM Swap'));
    press('Cancel');

    press('Rotate IMEIs');
    await press('Yes, Rotate IMEIs');
    check('confirming starts that action only', started().join() === 'rotate');
    check('actions are disabled while it runs',
        buttons().filter((n) => n.data.attrs.disabled).length === 4);

    await vm.poll();
    running = false;
    await vm.poll();
    check('one quiet answer is not enough', vm.running === true);
    await vm.poll();
    check('it finishes after two', vm.running === false && vm.log === 'blue-merle: done.');
    process.exit(failed);
})();
