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
    factory_wifi2g_key = "secret",
})
local status = api.get_status()
check("only the status command is run", commands[1] == "/usr/libexec/blue-merle status 2>/dev/null")
check("shown fields are passed on", status.version == "1.1.0" and status.ssid == "HOME-0001")
check("Wi-Fi keys stay on the router",
    status.wifi2g_key == nil and status.guest2g_key == nil and status.factory_wifi2g_key == nil)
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

local callable = {}
for name in pairs(api) do callable[#callable + 1] = name end
table.sort(callable)
check("only these are callable", table.concat(callable, " ") == "get_log get_status set_option start_action")

os.exit(fails)
