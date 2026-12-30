-- The GL web interface may only receive the fields its page shows.
local cjson = require("cjson")

local reply
package.loaded["ngx.pipe"] = {
    spawn = function()
        return {
            set_timeouts = function() end,
            stdout_read_all = function() return reply end,
        }
    end,
}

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
check("shown fields are passed on", status.version == "1.1.0" and status.ssid == "HOME-0001")
check("Wi-Fi keys stay on the router",
    status.wifi2g_key == nil and status.guest2g_key == nil and status.factory_wifi2g_key == nil)
check("factory identity stays on the router", status.factory_i1 == nil)

reply = "not json"
check("an unreadable answer is reported", api.get_status().error ~= nil)

local callable = 0
for _ in pairs(api) do callable = callable + 1 end
check("only get_status is callable", callable == 1)

os.exit(fails)
