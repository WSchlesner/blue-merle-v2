-- The GL web interface may only receive the fields its page shows.
local cjson = require("cjson")

local reply, busy, commands = "", "", {}
io.popen = function(cmd)
    commands[#commands + 1] = cmd
    local out = cmd:find("^pgrep") and busy or reply
    return { read = function() return out end, close = function() end }
end

local api = dofile("files/usr/lib/oui-httpd/rpc/bluemerle")
local fails = 0
local function check(name, ok)
    print((ok and "PASS " or "FAIL ") .. name)
    if not ok then fails = 1 end
end

reply = cjson.encode({
    version = "1.1.0", imei1 = "352000111111112", ssid = "HOME-0001",
    wifi2g_key = "secret", guest2g_key = "secret", factory_i1 = "352000222222220",
    factory_wifi2g_key = "secret", warning = "radio was on",
})
local status = api.get_status()
check("only the status command is run", commands[1] == "/usr/libexec/blue-merle status 2>/dev/null")
check("shown fields are passed on", status.version == "1.1.0" and status.ssid == "HOME-0001")
check("Wi-Fi keys stay on the router",
    status.wifi2g_key == nil and status.guest2g_key == nil and status.factory_wifi2g_key == nil)
check("the startup radio warning is passed on", status.warning == "radio was on")
check("factory identity stays on the router", status.factory_i1 == nil)

reply = "not json"
check("an unreadable answer is reported", api.get_status().error ~= nil)

reply, commands = '{"started":true}\n', {}
check("a listed action starts", api.start_action({ action = "rotate" }).started == true)
check("its command is the backend's", commands[2]:find("exec /usr/libexec/blue-merle rotate ", 1, true) ~= nil)

commands = {}
for _, bad in ipairs({ "status", "set:log_level=none", "rotate; touch /tmp/x", "" }) do
    check("refused: '" .. bad .. "'", api.start_action({ action = bad }).error ~= nil)
end
check("refused actions run nothing", #commands == 0 and api.start_action().error ~= nil)

busy, commands = "1234\n", {}
check("nothing starts while a job runs", api.start_action({ action = "restore" }).error ~= nil and #commands == 1)
reply = "blue-merle: done."
local log = api.get_log()
check("the log says it is running", log.running == true and log.log == "blue-merle: done.")

busy, reply, commands = "", '{"saved":true}\n', {}
check("a setting is saved", api.set_option({ key = "log_level", value = "none" }).saved == true)
check("through the backend's set command",
    commands[1]:find("exec /usr/libexec/blue-merle 'set:log_level=none' ", 1, true) ~= nil)
commands = {}
for _, bad in ipairs({ { "factory", "1" }, { "log_level", "none'; id; '" }, { "log_level", "" },
    { "log_level", "a b" }, { "static_imei_slot1", "$(id)" } }) do
    check("refused: " .. bad[1] .. " = '" .. bad[2] .. "'",
        api.set_option({ key = bad[1], value = bad[2] }).error ~= nil)
end
check("refused settings run nothing", #commands == 0)
reply = '{"error":"timeout must be 10-600 seconds"}\n'
check("the backend's reason is shown",
    api.set_option({ key = "register_timeout", value = "5" }).error == "timeout must be 10-600 seconds")

busy, commands = "", {}
reply = '{"wifi2g_key":"k1","factory_i1":"f1","factory_wifi2g_key":"fk","ssid":"s","reg1":"home","slot1":"310"}'
local keys, factory, network = api.get_passwords(), api.get_factory(), api.get_network()
check("passwords alone", keys.wifi2g_key == "k1" and keys.ssid == nil and keys.factory_i1 == nil)
check("factory values and IMSI", factory.factory_i1 == "f1" and factory.imsi1 == "310" and factory.wifi2g_key == nil)
check("network state without the IMSI", network.reg1 == "home" and network.slot1 == nil)
busy, commands = "99\n", {}
check("no SIM commands while a job runs",
    api.get_network().error ~= nil and api.get_factory().imsi1 == nil)
for _, command in ipairs(commands) do
    check("not run: " .. command:sub(1, 5), not command:find("blue-merle imsi", 1, true))
end

local callable = {}
for name in pairs(api) do callable[#callable + 1] = name end
table.sort(callable)
check("only these are callable", table.concat(callable, " ") == "get_factory get_log get_network get_passwords get_status set_option start_action")

os.exit(fails)
