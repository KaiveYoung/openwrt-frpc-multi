-- Apply policy is separate from platform I/O; callers must hold the shared CLI lock.
local config = require('frpc_multi.config')
local M = {}

function M.valid_id(id)
    return type(id) == 'string' and #id <= 64 and
        id:match('^[A-Za-z][A-Za-z0-9_]*$') ~= nil
end

local function enabled(value)
    return value ~= false and value ~= '0'
end

local function metadata(sections)
    local servers, global = {}, true
    for _, s in ipairs(sections) do
        if s['.type'] == 'global' then global = enabled(s.enabled) end
        if s['.type'] == 'server' and M.valid_id(s['.name']) then
            servers[s['.name']] = {enabled = enabled(s.enabled), proxy_count = 0, visitor_count = 0}
        end
    end
    for _, s in ipairs(sections) do
        local server = servers[s.server]
        if server and (s['.type'] == 'proxy' or s['.type'] == 'visitor') then
            local key = s['.type'] .. '_count'
            server[key] = server[key] + 1
        end
    end
    return servers, global
end

local function sorted(map)
    local keys = {}
    for id in pairs(map) do if M.valid_id(id) then keys[#keys + 1] = id end end
    table.sort(keys)
    return keys
end

local function failure(code, errors)
    return {ok = false, error = code, errors = errors}
end

function M.new(platform)
    local p, self = platform, {}

    function self.status()
        local raw, sections = p.snapshot()
        if not raw then return {servers = {}, enabled = false, error = 'config_read_failed'} end
        local desired = config.generate(sections, true)
        local servers, global = metadata(sections)
        local instances = p.instances()
        local collectors = p.collector_ids()
        local state = p.state()
        local files = p.files()
        for id in pairs(instances or {}) do
            if M.valid_id(id) and not servers[id] then servers[id] = {enabled = false, proxy_count = 0, visitor_count = 0} end
        end
        for id in pairs(files) do
            if not servers[id] then servers[id] = {enabled = false, proxy_count = 0, visitor_count = 0} end
        end
        for id in pairs(collectors or {}) do
            if M.valid_id(id) and not servers[id] then servers[id] = {enabled = false, proxy_count = 0, visitor_count = 0} end
        end
        local rows = {}
        for _, id in ipairs(sorted(servers)) do
            local s = servers[id]
            local instance = instances and instances[id]
            local running = instance and instance.running == true or false
            local current = p.read(id)
            local pending = not desired or current ~= desired[id] or
                (not global or not s.enabled) and (instance ~= nil or collectors and collectors[id] ~= nil)
            local last_error = state.errors[id]
            local apply_state = state.apply[id] == 'error' and 'error' or
                (pending and (state.apply[id] or 'pending') or 'synced')
            if not desired then last_error = 'invalid_config' end
            if not instances or not collectors then last_error = 'service_unavailable'; apply_state = 'error' end
            local connection = 'stopped'
            local observed
            if running then
                observed = p.connection(id, instance)
                local states = {unknown = true, connecting = true, online = true, reconnecting = true, error = true}
                connection = states[observed.state] and observed.state or 'unknown'
            elseif not global or not s.enabled then connection = 'disabled'
            elseif last_error then connection = 'error' end
            rows[#rows + 1] = {server_id = id, process_running = running,
                pid = running and tonumber(instance.pid) or nil, connection_state = connection,
                apply_state = apply_state, last_error = last_error,
                connection_error = observed and observed.error_code,
                connection_event_age = observed and observed.event_age,
                connection_evidence = observed and observed.evidence == 'client_log' and 'client_log' or nil,
                proxy_count = s.proxy_count, visitor_count = s.visitor_count}
        end
        return {version = '0.3.1', servers = rows, enabled = global,
            error = (not instances or not collectors) and 'service_unavailable' or nil}
    end

    local function launch(id)
        if not p.start(id) then return false end
        -- Only process existence is observed, never remote login success.
        local running = false
        for attempt = 1, 10 do
            p.wait()
            local instances = p.instances()
            if not instances then return false end
            running = instances[id] and instances[id].running == true or false
        end
        return running
    end

    local function apply(selected, force)
        if not p.prepare() then return failure('runtime_unavailable') end
        local raw, sections = p.snapshot()
        if not raw then return failure('config_read_failed') end
        local desired, errors = config.generate(sections, true)
        if not desired then return failure('invalid_config', errors) end
        if selected and not desired[selected] then return failure('disabled') end
        local instances = p.instances()
        local collectors = p.collector_ids()
        if not instances or not collectors then return failure('service_unavailable') end
        local staged = {}
        local function cleanup()
            for id in pairs(staged) do p.discard(id) end
        end
        -- Validate the complete snapshot even for one connection before switching any instance.
        for _, id in ipairs(sorted(desired)) do
            staged[id] = true
            if not p.stage(id, desired[id]) then cleanup(); return failure('candidate_write_failed') end
            if not p.verify(id) then cleanup(); return failure('verify_failed') end
        end
        if p.source() ~= raw then cleanup(); return failure('config_changed') end
        local state = p.state()
        local targets = {}
        if selected then targets[selected] = true
        else
            for id in pairs(desired) do targets[id] = true end
            for id in pairs(instances) do if M.valid_id(id) then targets[id] = true end end
            for id in pairs(p.files()) do targets[id] = true end
            for id in pairs(collectors) do if M.valid_id(id) then targets[id] = true end end
        end
        -- Journal before replacement so interrupted applies cannot pair new files with old processes.
        for _, id in ipairs(sorted(targets)) do
            local instance = instances[id]
            if p.read(id) ~= desired[id] or force or desired[id] and
                (not instance or instance.running ~= true) or not desired[id] and (instance or collectors[id]) then
                state.apply[id], state.errors[id] = 'error', 'apply_interrupted'
            end
        end
        if not p.save_state(state) then cleanup(); return failure('state_write_failed') end
        local ok = true
        for _, id in ipairs(sorted(targets)) do
            local old, new = p.read(id), desired[id]
            local changed = old ~= new
            local instance = instances[id]
            local running = instance and instance.running == true
            local retry = state.apply[id] == 'error'
            state.errors[id], state.apply[id] = nil, nil
            if not new then
                if not p.stop(id) then
                    ok = false; state.errors[id] = 'stop_failed'; state.apply[id] = 'error'
                elseif not p.remove(id) then
                    ok = false; state.errors[id] = 'runtime_write_failed'; state.apply[id] = 'error'
                else state.stopped[id] = nil end
            elseif changed or force or not running or retry then
                local published = not changed or p.publish(id)
                if not published then
                    ok = false; state.errors[id] = 'runtime_write_failed'; state.apply[id] = 'error'
                elseif (instance or collectors[id]) and not p.stop(id) then
                    -- The previous process still owns the old configuration.
                    if changed then p.restore(id, old) end
                    ok = false; state.errors[id] = 'stop_failed'; state.apply[id] = 'error'
                elseif not launch(id) then
                    -- Roll back this instance only on local startup failure, not remote login failure.
                    ok = false
                    local stopped = p.stop(id)
                    local restored = stopped and p.restore(id, old)
                    local recovered = restored and old and launch(id)
                    state.errors[id] = (recovered or not old and restored) and 'startup_failed' or 'rollback_failed'
                    state.apply[id] = recovered and 'rollback' or 'error'
                else state.stopped[id] = nil end
            else state.stopped[id] = nil end
        end
        cleanup()
        if not p.save_state(state) then return failure('state_write_failed') end
        local result = {ok = ok, servers = self.status().servers}
        if not ok then result.error = 'apply_failed' end
        return result
    end

    function self.apply() return apply() end

    function self.action(id, verb)
        if not M.valid_id(id) or (verb ~= 'start' and verb ~= 'stop' and verb ~= 'restart') then
            return failure('invalid_argument')
        end
        local raw, sections = p.snapshot()
        if not raw then return failure('config_read_failed') end
        local servers = metadata(sections)
        if not servers[id] then return failure('unknown_server') end
        if verb ~= 'stop' then
            local result = apply(id, verb == 'restart')
            return {ok = result.ok, error = result.error}
        end
        if not p.prepare() then return failure('runtime_unavailable') end
        local instances = p.instances()
        if not instances or not p.collector_ids() then return failure('service_unavailable') end
        if not p.stop(id) then return failure('stop_failed') end
        local state = p.state()
        state.stopped[id], state.errors[id], state.apply[id] = true, nil, nil
        if not p.save_state(state) then return failure('state_write_failed') end
        return {ok = true}
    end

    function self.stop_all()
        if not p.prepare() then return failure('runtime_unavailable') end
        local instances = p.instances()
        local collectors = p.collector_ids()
        if not instances or not collectors then return failure('service_unavailable') end
        local targets = {}
        for id in pairs(instances) do targets[id] = true end
        for id in pairs(collectors) do targets[id] = true end
        local state, ok = p.state(), true
        for _, id in ipairs(sorted(targets)) do
            if p.stop(id) then state.stopped[id] = true else ok = false end
        end
        if not p.save_state(state) then return failure('state_write_failed') end
        if not ok then return failure('stop_failed') end
        return {ok = true}
    end

    return self
end

return M
