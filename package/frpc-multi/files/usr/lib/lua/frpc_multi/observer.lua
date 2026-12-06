-- Drain each private FIFO into bounded, sanitized state records without retaining raw logs.
local events = require('frpc_multi.events')
local M = {}
local root = '/var/etc/frpc-multi/.observe'

local function private(stat, kind, mode)
    return stat and stat.type == kind and stat.uid == 0 and stat.modedec == mode
end

local state_names = {unknown = true, connecting = true, online = true, reconnecting = true, error = true}
local error_codes = {unknown_event = true, collector_unavailable = true, connect_failed = true,
    auth_rejected = true, login_rejected = true, control_init_failed = true, control_closed = true,
    heartbeat_timeout = true, heartbeat_rejected = true}
local fields = {version = true, service = true, boot_id = true, pid = true, starttime = true,
    collector_pid = true, collector_starttime = true, observed_at = true, state = true,
    error_code = true, event_at = true, attempt = true}

local function previous_valid(record)
    if type(record) ~= 'table' or record.version ~= 1 or not state_names[record.state] then return false end
    for key in pairs(record) do if not fields[key] then return false end end
    if record.error_code ~= nil and not error_codes[record.error_code] then return false end
    for _, key in ipairs({'pid', 'collector_pid', 'attempt'}) do
        local n = record[key]
        if type(n) ~= 'number' or n % 1 ~= 0 or n < (key == 'attempt' and 0 or 1) then return false end
    end
    for _, key in ipairs({'starttime', 'collector_starttime'}) do
        if type(record[key]) ~= 'string' or not record[key]:match('^%d+$') then return false end
    end
    for _, key in ipairs({'observed_at', 'event_at'}) do
        local n = record[key]
        if type(n) ~= 'number' or n ~= n or n < 0 or n == math.huge then return false end
    end
    return record.event_at <= record.observed_at
end

function M.starttime(text)
    if type(text) ~= 'string' then return nil end
    local tail = text:match('^%d+ %(.+%) (.+)$')
    if not tail then return nil end
    local i = 0
    for word in tail:gmatch('%S+') do
        i = i + 1
        if i == 20 then return word:match('^%d+$') end
    end
end

function M.new(id, service)
    service = service or 'frpc-multi'
    if not events.valid_id(id) or service ~= 'frpc-multi' and service ~= 'frpc-multi-status-test' then
        return nil
    end
    local fs, nixio = require('nixio.fs'), require('nixio')
    local json, ubus = require('luci.jsonc'), require('ubus')
    if not private(fs.lstat(root), 'dir', 700) then return nil end
    nixio.umask('077')
    local collector_pid = nixio.getpid()
    local collector_starttime = M.starttime(fs.readfile('/proc/' .. collector_pid .. '/stat'))
    local boot_id = (fs.readfile('/proc/sys/kernel/random/boot_id') or ''):match('^([%x%-]+)%s*$')
    if not collector_starttime or not boot_id or #boot_id ~= 36 then return nil end
    local path = root .. '/' .. id .. '.json'
    local tmp = path .. '.new.' .. collector_pid
    local self = {}
    local fd, pid, starttime, inode, device, machine, discarding

    local function uptime()
        return tonumber((fs.readfile('/proc/uptime') or ''):match('^(%d+%.%d+) '))
    end

    local function identity()
        local connection = ubus.connect()
        if not connection then return nil end
        local ok, response, code = pcall(connection.call, connection, 'service', 'list', {name = service})
        connection:close()
        if not ok or code ~= nil and code ~= 0 or type(response) ~= 'table' then return nil end
        local entry = response[service]
        entry = type(entry) == 'table' and entry.instances
        entry = type(entry) == 'table' and entry[id]
        local current = type(entry) == 'table' and entry.running == true and entry.pid
        if type(current) ~= 'number' or current < 1 or current > 2147483647 or current % 1 ~= 0 then return nil end
        local started = M.starttime(fs.readfile('/proc/' .. current .. '/stat'))
        if started then return current, started end
    end

    function self.close()
        if fd then fd:close(); fd = nil end
    end

    function self.recover()
        if machine then events.reset(machine, uptime() or machine.event_at, 'collector_unavailable') end
        discarding = true
        if private(fs.lstat(root), 'dir', 700) and private(fs.lstat(path), 'reg', 600) then
            fs.unlink(path)
        end
    end

    local function save(now)
        if not private(fs.lstat(root), 'dir', 700) then return false end
        local old, temporary = fs.lstat(path), fs.lstat(tmp)
        if old and not private(old, 'reg', 600) or temporary and not private(temporary, 'reg', 600) then return false end
        if temporary and not fs.unlink(tmp) then return false end
        local record = events.snapshot(machine)
        record.version, record.service, record.boot_id = 1, service, boot_id
        record.pid, record.starttime = pid, starttime
        record.collector_pid, record.collector_starttime = collector_pid, collector_starttime
        record.observed_at = now
        local content = json.stringify(record)
        if type(content) ~= 'string' then return false end
        local file = nixio.open(tmp, nixio.open_flags('wronly', 'creat', 'excl'), '600')
        if not file then return false end
        local written, closed = file:writeall(content), file:close()
        if written ~= #content or not closed then fs.unlink(tmp); return false end
        if not fs.rename(tmp, path) then fs.unlink(tmp); return false end
        return true
    end

    function self.step()
        local now = uptime()
        if not now then return false end
        local current, started = identity()
        if current ~= pid or started ~= starttime then
            self.close()
            pid, starttime, machine, discarding = current, started, events.new(now), false
            -- A restarted collector must not replay queued events from its predecessor.
            local old = fs.lstat(path)
            if old then
                local previous
                if private(old, 'reg', 600) then
                    local ok, value = pcall(json.parse, fs.readfile(path) or '')
                    if ok then previous = value end
                end
                discarding = not previous_valid(previous) or
                    previous.service ~= service or previous.boot_id ~= boot_id or
                    previous.pid == pid and previous.starttime == starttime
            end
        end
        if not pid then return true end
        local fifo = root .. '/' .. id .. '.' .. pid .. '.fifo'
        local stat = fs.lstat(fifo)
        -- Match the actual stdout inode/device; a replaced FIFO must not inherit evidence.
        local output = fs.stat('/proc/' .. pid .. '/fd/1')
        if not private(fs.lstat(root), 'dir', 700) or not private(stat, 'fifo', 600) or
            not private(output, 'fifo', 600) or output.ino ~= stat.ino or output.dev ~= stat.dev then
            if fd then discarding = true end
            self.close()
            events.reset(machine, now, 'collector_unavailable')
        else
            if fd and (stat.ino ~= inode or stat.dev ~= device) then
                self.close()
                events.reset(machine, now)
                discarding = true
            end
            if not fd then
                fd = nixio.open(fifo, nixio.open_flags('rdwr', 'nonblock'))
                local opened = fd and fd:stat()
                if not private(opened, 'fifo', 600) or opened.ino ~= stat.ino or opened.dev ~= stat.dev then
                    self.close()
                else inode, device = stat.ino, stat.dev end
            end
            if fd then
                local ready, poll_error = nixio.poll({{fd = fd, events = nixio.poll_flags('in')}}, 800)
                now = uptime() or now
                if ready == nil or ready == false and poll_error ~= nil then
                    events.reset(machine, now, 'collector_unavailable')
                    discarding = true
                else
                    local exhausted = true
                    for _ = 1, 64 do
                        local chunk, code = fd:read(4096)
                        -- nixio returns false,11 when a nonblocking read has drained the queue.
                        if (chunk == nil or chunk == false) and code == 11 then
                            exhausted = false
                            if discarding then events.reset(machine, now); discarding = false end
                            break
                        elseif type(chunk) ~= 'string' or #chunk == 0 then
                            events.reset(machine, now, 'collector_unavailable')
                            discarding, exhausted = true, false
                            break
                        elseif not discarding then events.feed(machine, chunk, now) end
                    end
                    if exhausted then events.reset(machine, now); discarding = true end
                end
            else events.reset(machine, now, 'collector_unavailable') end
        end
        -- Recheck after poll: an old FIFO must never publish success for a new PID generation.
        local final_pid, final_started = identity()
        if final_pid ~= pid or final_started ~= starttime then
            self.close()
            pid, starttime = nil, nil
            return true
        end
        if not save(uptime() or now) then self.recover() end
        return true
    end

    return self
end

function M.run(id, service)
    local worker = M.new(id, service)
    if not worker then return false end
    local nixio = require('nixio')
    while true do
        local ok, result = pcall(worker.step)
        if not ok or not result then
            if not pcall(worker.recover) then worker.close(); return false end
        end
        -- Also bound retries when procd has no process or the FIFO is not ready yet.
        nixio.nanosleep(0, 100000000)
    end
end

if ... ~= 'frpc_multi.observer' then
    if not arg or #arg ~= 1 then os.exit(2) end
    local ok, result = pcall(M.run, arg[1])
    os.exit(ok and result and 0 or 1)
end

return M
