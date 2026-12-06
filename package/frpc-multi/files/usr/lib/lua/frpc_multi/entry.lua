local json = require('luci.jsonc')
local manager = require('frpc_multi.manager')
local M = {}

local function output(result)
    io.stdout:write(json.stringify(result), '\n')
    os.exit((result.ok == false or result.error ~= nil) and 1 or 0)
end

function M.main(args)
    local ok, result = pcall(function()
        local service = manager.new(require('frpc_multi.platform'))
        if #args == 1 and args[1] == 'status' then return service.status() end
        if #args == 1 and args[1] == 'apply' then return service.apply() end
        if #args == 1 and args[1] == 'stop-all' then return service.stop_all() end
        if #args == 3 and args[1] == 'action' then return service.action(args[2], args[3]) end
        return {ok = false, error = 'invalid_argument'}
    end)
    output(ok and result or {ok = false, error = 'internal_error'})
end

function M.rpc(args)
    if #args == 1 and args[1] == 'list' then
        io.write('{"status":{},"apply":{},"action":{"server_id":"","action":""}}\n')
        return
    end
    if #args ~= 2 or args[1] ~= 'call' then output({ok = false, error = 'invalid_argument'}) end
    local method = args[2]
    if method ~= 'status' and method ~= 'apply' and method ~= 'action' then
        output({ok = false, error = 'invalid_argument'})
    end
    local input = io.stdin:read(4097) or ''
    if #input > 4096 or not input:match('^%s*{') then output({ok = false, error = 'invalid_argument'}) end
    local data = json.parse(input)
    if type(data) ~= 'table' then output({ok = false, error = 'invalid_argument'}) end
    -- Transport session metadata is not an action argument; rpcd ACLs still authorize access.
    data.ubus_rpc_session = nil
    for key in pairs(data) do
        if method ~= 'action' or (key ~= 'server_id' and key ~= 'action') then
            output({ok = false, error = 'invalid_argument'})
        end
    end
    -- Exec only the fixed CLI and allowed arguments, sharing its lock without a shell.
    local nixio = require('nixio')
    if method == 'action' then
        if not manager.valid_id(data.server_id) or
            (data.action ~= 'start' and data.action ~= 'stop' and data.action ~= 'restart') then
            output({ok = false, error = 'invalid_argument'})
        end
        nixio.exec('/usr/sbin/frpc-multi', 'action', data.server_id, data.action)
    else nixio.exec('/usr/sbin/frpc-multi', method) end
    output({ok = false, error = 'exec_failed'})
end

return M
