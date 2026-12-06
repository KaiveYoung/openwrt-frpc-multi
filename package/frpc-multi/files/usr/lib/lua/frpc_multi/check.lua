local uci = require("uci")
local config = require("frpc_multi.config")

local function fail(message)
    io.stderr:write(message, "\n")
    os.exit(1)
end

-- The shell entry point owns this private temporary directory and its cleanup.
local directory = arg[1]
if #arg ~= 1 or not directory:match("^/var/run/frpc%-multi%-check%.[A-Za-z0-9]+$") then
    fail("Invalid checker directory.")
end

local cursor = uci.cursor()
-- Absolute-path loading disables libuci's saved-delta merge for this package.
if not cursor:load("/etc/config/frpc-multi") then
    fail("Unable to load frpc-multi UCI configuration.")
end

local sections = {}
cursor:foreach("frpc-multi", nil, function(section)
    sections[#sections + 1] = section
end)
cursor:unload("frpc-multi")

local configs, errors = config.generate(sections)
if not configs then
    for _, issue in ipairs(errors) do
        io.stderr:write(string.format("Section %d: %s (%s).\n", issue.section, issue.field, issue.code))
    end
    os.exit(1)
end

for id, content in pairs(configs) do
    if not id:match("^[A-Za-z][A-Za-z0-9_]*$") then
        fail("Invalid generated connection ID.")
    end
    local file = io.open(directory .. "/" .. id .. ".toml", "wb")
    if not file then
        fail("Unable to create candidate configuration.")
    end
    local written = file:write(content)
    local closed = file:close()
    if not written or not closed then
        fail("Unable to write candidate configuration.")
    end
end
