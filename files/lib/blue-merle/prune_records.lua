-- blue-merle v2: remove GL's records of SIMs that are not inserted.
-- Usage: lua prune_records.lua <file> <iccid>...
-- Handles sim_map.json (keys are ICCIDs) and history_apn_database.json
-- ({"apns":[{"iccid":...}]}). The file is rewritten in place only on change.

local cjson = require("cjson")

local path = arg[1]
if not path or not arg[2] then
    io.stderr:write("usage: prune_records.lua <file> <iccid>...\n")
    os.exit(1)
end

-- GL stores some ICCIDs with the trailing F padding.
local function digits(s)
    return (tostring(s):gsub("%D", ""))
end

local keep = {}
for i = 2, #arg do
    keep[digits(arg[i])] = true
end

local file = assert(io.open(path, "r"))
local data = cjson.decode(file:read("*a"))
file:close()

local changed = false
local out

if data.apns then
    local kept = {}
    for _, entry in ipairs(data.apns) do
        if keep[digits(entry.iccid)] then
            kept[#kept + 1] = entry
        else
            changed = true
        end
    end
    data.apns = kept
    -- cjson would write an empty list as an object.
    out = #kept == 0 and '{"apns":[]}' or cjson.encode(data)
else
    local stale = {}
    for key in pairs(data) do
        if not keep[digits(key)] then stale[#stale + 1] = key end
    end
    for _, key in ipairs(stale) do
        data[key] = nil
        changed = true
    end
    out = cjson.encode(data)
end

if changed then
    file = assert(io.open(path, "w"))
    file:write(out)
    file:close()
end
