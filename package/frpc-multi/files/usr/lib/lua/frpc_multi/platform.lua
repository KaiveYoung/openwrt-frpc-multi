-- OpenWrt adapter for private runtime files, libuci snapshots and targeted procd operations.
local fs = require('nixio.fs')
local nixio = require('nixio')
local json = require('luci.jsonc')
local uci = require('uci')
local ubus = require('ubus')
local valid_id = require('frpc_multi.manager').valid_id
local M = {}
local root = '/var/etc/frpc-multi'
local source = '/etc/config/frpc-multi'
local candidate = root .. '/.candidate'
local observe = root .. '/.observe'
local collector_service = 'frpc-multi-observer'
local starttime

local function regular(path)
    local stat = fs.lstat(path)
    return stat and stat.type == 'reg'
end

local function directory(path)
    local stat = fs.lstat(path)
    if not stat then
        if not fs.mkdir(path, '700') then return false end
        stat = fs.lstat(path)
    end
    return stat and stat.type == 'dir' and stat.uid == 0 and fs.chmod(path, '700')
end

local function write(path, content)
    local stat = fs.lstat(path)
    if stat and stat.type ~= 'reg' then return false end
    local file = nixio.open(path, 'w', '600')
    if not file then return false end
    local written = file:writeall(content)
    local closed = file:close()
    return written == #content and closed and fs.chmod(path, '600') ~= nil
end

local function remove(path)
    if not fs.lstat(path) then return true end
    if not regular(path) then return false end
    return fs.unlink(path) ~= nil
end

local function call(method, args)
    local connection = ubus.connect()
    if not connection then return nil end
    local ok, result, code = pcall(connection.call, connection, 'service', method, args)
    connection:close()
    if not ok or code ~= nil and code ~= 0 then return nil end
    -- libubus can return nil,nil on a successful call without a response body.
    return result or {}
end

function M.source() return fs.readfile(source) end

function M.snapshot()
    local raw = M.source()
    if not raw then return nil end
    local cursor = uci.cursor()
    -- Absolute-path loading excludes saved deltas; compare source bytes to reject torn snapshots.
    if not cursor:load(source) then return nil end
    local sections = {}
    local ok = cursor:foreach('frpc-multi', nil, function(s) sections[#sections + 1] = s end)
    cursor:unload('frpc-multi')
    if not ok or M.source() ~= raw then return nil end
    return raw, sections
end

function M.prepare()
    nixio.umask('077')
    local parent = fs.stat('/var/etc')
    if not parent and not fs.mkdir('/var/etc', '755') then return false end
    return directory(root) and directory(candidate) and directory(observe)
end

function M.read(id)
    local path = root .. '/' .. id .. '.toml'
    if regular(path) then return fs.readfile(path) end
end

function M.files()
    local result = {}
    local iterator = fs.dir(root)
    if iterator then
        for name in iterator do
            local id = name:match('^(.*)%.toml$')
            if valid_id(id) then result[id] = true end
        end
    end
    return result
end

function M.stage(id, content) return write(candidate .. '/' .. id .. '.toml', content) end
function M.discard(id) return remove(candidate .. '/' .. id .. '.toml') end
function M.publish(id) return fs.rename(candidate .. '/' .. id .. '.toml', root .. '/' .. id .. '.toml') end
function M.remove(id) return remove(root .. '/' .. id .. '.toml') end
function M.restore(id, content)
    if not content then return M.remove(id) end
    return M.stage(id, content) and M.publish(id)
end

function M.verify(id)
    -- Both executable and candidate path are fixed/validated; discard native diagnostics.
    local code = os.execute('/usr/bin/frpc verify --strict-config -c ' ..
        candidate .. '/' .. id .. '.toml >/dev/null 2>&1')
    return code == 0
end

local function service_instances(name)
    local result = call('list', {name = name})
    if type(result) ~= 'table' then return nil end
    local service = result[name]
    if service == nil then return {} end
    if type(service) ~= 'table' then return nil end
    local instances = service.instances
    if instances == nil then return {} end
    if type(instances) ~= 'table' then return nil end
    for _, instance in pairs(instances) do if type(instance) ~= 'table' then return nil end end
    return instances
end

function M.instances() return service_instances('frpc-multi') end

local function collectors()
    return service_instances(collector_service)
end

function M.collector_ids()
    local instances = collectors()
    if not instances then return nil end
    local ids = {}
    for id in pairs(instances) do if valid_id(id) then ids[id] = true end end
    return ids
end

function M.start(id)
    if not valid_id(id) or not M.prepare() then return false end
    if call('add', {name = collector_service,
        instances = {[id] = {command = {'/usr/bin/lua', '/usr/lib/lua/frpc_multi/observer.lua', id},
            respawn = {'3600', '1', '0'}, stdout = false, stderr = false, term_timeout = 1}}}) == nil then return false end
    local ready = false
    for _ = 1, 20 do
        local instances = collectors()
        if not instances then return false end
        if instances[id] and instances[id].running == true then ready = true; break end
        M.wait()
    end
    if not ready then return false end
    return call('add', {name = 'frpc-multi', script = '/etc/init.d/frpc-multi',
        instances = {[id] = {command = {'/usr/bin/lua', '/usr/lib/lua/frpc_multi/runner.lua', id},
            respawn = {'3600', '5', '5'}, stdout = false, stderr = false, term_timeout = 1}}}) ~= nil
end

local function stop_instance(service, id, list)
    local before = list()
    if not before then return false end
    if not before[id] then return true end
    local pid = tonumber(before[id].pid)
    local identity = starttime(pid)
    if call('delete', {name = service, instance = id}) == nil then return false end
    -- procd may retain the dying instance until SIGTERM/timeout has completed.
    for _ = 1, 20 do
        local instances = list()
        if not instances then return false end
        if not instances[id] and (not identity or starttime(pid) ~= identity) then return true end
        M.wait()
    end
    return false
end

function M.stop(id)
    if not valid_id(id) then return false end
    if not stop_instance('frpc-multi', id, M.instances) or
        not stop_instance(collector_service, id, collectors) then return false end
    local stat = fs.lstat(observe)
    if not stat then return true end
    if stat.type ~= 'dir' or stat.uid ~= 0 then return false end
    local parent = fs.lstat(root)
    if not parent or parent.type ~= 'dir' or parent.uid ~= 0 then return false end
    local iterator = fs.dir(observe)
    if not iterator then return false end
    local ok = true
    for name in iterator do
        if name == id .. '.json' or name:match('^' .. id .. '%.%d+%.fifo$') or
            name:match('^' .. id .. '%.json%.new%.%d+$') then
            local path = observe .. '/' .. name
            local entry = fs.lstat(path)
            if not entry or entry.uid ~= 0 or (entry.type ~= 'reg' and entry.type ~= 'fifo') or
                not fs.unlink(path) then ok = false end
        end
    end
    return ok
end

function M.wait() nixio.nanosleep(0, 100000000) end

local connection_states = {unknown = true, connecting = true, online = true, reconnecting = true, error = true}
local connection_errors = {auth_rejected = true, login_rejected = true, connect_failed = true,
    control_init_failed = true, control_closed = true, heartbeat_timeout = true,
    heartbeat_rejected = true, unknown_event = true, collector_unavailable = true}
local observation_fields = {version = true, service = true, boot_id = true, pid = true,
    starttime = true, collector_pid = true, collector_starttime = true, observed_at = true,
    state = true, error_code = true, event_at = true, attempt = true}

local function integer(value)
    return type(value) == 'number' and value >= 0 and value < math.huge and value % 1 == 0
end

starttime = function(pid)
    if not integer(pid) or pid == 0 then return nil end
    local text = fs.readfile('/proc/' .. pid .. '/stat')
    local rest = text and text:match('^%d+ %(.+%) (.+)$')
    if not rest then return nil end
    local fields = {}
    for value in rest:gmatch('%S+') do fields[#fields + 1] = value end
    if fields[1] == 'Z' or fields[1] == 'X' then return nil end
    return fields[20]
end

local function private(stat, kind, mode)
    return stat and stat.type == kind and stat.uid == 0 and stat.modedec == mode
end

function M.connection(id, instance)
    -- Match the boot and both process generations; a PID alone can be reused.
    local function unknown(code) return {state = 'unknown', error_code = code} end
    if not valid_id(id) or type(instance) ~= 'table' or instance.running ~= true then
        return unknown('observation_mismatch')
    end
    local workers = collectors()
    if not workers then return unknown('collector_unavailable') end
    local worker = workers[id]
    if not worker then return unknown('observer_not_started') end
    local worker_pid = tonumber(worker.pid)
    local worker_start = worker.running == true and starttime(worker_pid)
    if not worker_start then return unknown('collector_unavailable') end
    if not private(fs.lstat(root), 'dir', 700) or not private(fs.lstat(observe), 'dir', 700) then
        return unknown('observation_invalid')
    end
    local pid = tonumber(instance.pid)
    if not integer(pid) or pid == 0 then return unknown('observation_mismatch') end
    local fifo = fs.lstat(observe .. '/' .. id .. '.' .. pid .. '.fifo')
    if not fifo then return unknown('observer_not_started') end
    if not private(fifo, 'fifo', 600) then return unknown('observation_invalid') end
    local path = observe .. '/' .. id .. '.json'
    local stat = fs.lstat(path)
    if not stat then return unknown('observation_missing') end
    if not private(stat, 'reg', 600) or not integer(stat.size) or stat.size > 4096 then
        return unknown('observation_invalid')
    end
    local raw = fs.readfile(path)
    if type(raw) ~= 'string' or #raw > 4096 then return unknown('observation_invalid') end
    local ok, data = pcall(json.parse, raw)
    if not ok or type(data) ~= 'table' then return unknown('observation_invalid') end
    for key in pairs(data) do if not observation_fields[key] then return unknown('observation_invalid') end end
    if data.version ~= 1 or data.service ~= 'frpc-multi' or type(data.boot_id) ~= 'string' or
        not integer(data.pid) or not integer(data.collector_pid) or
        type(data.starttime) ~= 'string' or not data.starttime:match('^%d+$') or
        type(data.collector_starttime) ~= 'string' or not data.collector_starttime:match('^%d+$') or
        type(data.observed_at) ~= 'number' or type(data.event_at) ~= 'number' or
        not integer(data.attempt) or type(data.state) ~= 'string' or not connection_states[data.state] or
        data.error_code ~= nil and (type(data.error_code) ~= 'string' or not connection_errors[data.error_code]) then
        return unknown('observation_invalid')
    end
    local boot = fs.readfile('/proc/sys/kernel/random/boot_id')
    if not boot or data.boot_id ~= boot:match('^(%S+)') or data.pid ~= pid or
        data.starttime ~= starttime(pid) or data.collector_pid ~= worker_pid or
        data.collector_starttime ~= worker_start then return unknown('observation_mismatch') end
    local uptime = fs.readfile('/proc/uptime')
    local now = uptime and tonumber(uptime:match('^(%S+)'))
    if not now or not (data.observed_at >= 0 and data.observed_at <= now) or
        not (data.event_at >= 0 and data.event_at <= data.observed_at) then
        return unknown('observation_invalid')
    end
    -- observed_at is the collector heartbeat, not the last login event of a quiet connection.
    if now - data.observed_at > 6 then return unknown('observation_stale') end
    return {state = data.state, error_code = data.error_code,
        event_age = now - data.event_at, evidence = 'client_log'}
end

local error_codes = {startup_failed = true, rollback_failed = true, stop_failed = true,
    runtime_write_failed = true, apply_interrupted = true}

function M.state()
    local result = {stopped = {}, errors = {}, apply = {}}
    local path = root .. '/.state'
    if not regular(path) then return result end
    local data = json.parse(fs.readfile(path) or '')
    if type(data) ~= 'table' then return result end
    for _, key in ipairs({'stopped', 'errors', 'apply'}) do
        if type(data[key]) == 'table' then
            for id, value in pairs(data[key]) do
                if valid_id(id) and (key == 'stopped' and value == true or
                    key == 'errors' and error_codes[value] or
                    key == 'apply' and (value == 'rollback' or value == 'error')) then
                    result[key][id] = value
                end
            end
        end
    end
    return result
end

function M.save_state(state)
    return write(root .. '/.state.new', json.stringify(state)) and
        fs.rename(root .. '/.state.new', root .. '/.state') ~= nil
end

return M
