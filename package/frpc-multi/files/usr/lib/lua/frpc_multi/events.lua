-- Pure state machine for frpc 0.66.0 logs; login does not prove forwarding.
local M = {}
local limit = 8192

function M.valid_id(id)
    return type(id) == 'string' and #id <= 64 and
        id:match('^[A-Za-z][A-Za-z0-9_]*$') ~= nil
end

function M.new(now)
    return {state = 'unknown', error_code = 'collector_unavailable', event_at = now,
        attempt = 0, pending = false, buffer = '', dropping = false}
end

function M.reset(s, now, code)
    s.state, s.error_code, s.event_at = 'unknown', code or 'unknown_event', now
    s.pending, s.buffer = false, ''
end

local function change(s, state, code, now)
    s.state, s.error_code, s.event_at = state, code, now
end

function M.line(s, line, now)
    if #line > limit or line:find('[%z\1-\31\127]') then
        M.reset(s, now)
        return
    end
    -- golib v0.5.1: millisecond timestamp, one-letter level, trimmed caller.
    local level, caller, message = line:match('^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.%d%d%d %[([TDIWE])%] %[(client/[%a]+%.go):%d+%] (.*)$')
    if not level then
        -- A continuation or malformed envelope may hide a lost control event.
        if not line:match('^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.%d%d%d %[[TDIWE]%] %[[^%]]+:%d+%] ') then
            M.reset(s, now)
        end
        return
    end
    if caller ~= 'client/service.go' and caller ~= 'client/control.go' then return end
    -- xlog adds the run ID prefix after the first successful login. Never retain it.
    if message:sub(1, 1) == '[' then
        message = message:match('^%[[^%[%]]*%] (.*)$')
        if not message then M.reset(s, now); return end
    end
    if caller == 'client/service.go' then
        if level == 'I' and message == 'try to connect to server...' then
            s.attempt, s.pending = s.attempt + 1, true
            local reason = s.error_code
            if reason == 'collector_unavailable' or reason == 'unknown_event' then reason = nil end
            change(s, s.attempt > 1 and 'reconnecting' or 'connecting', reason, now)
        elseif level == 'I' and message:match('^login to server success, get run id %[[^%[%]]*%]$') then
            -- A success without a complete current attempt cannot restore online evidence.
            if s.pending then change(s, 'online', nil, now) end
            s.pending = false
        elseif level == 'E' and message:match('^new control error: .+$') then
            s.pending = false
            change(s, 'error', 'control_init_failed', now)
        elseif level == 'W' then
            local reason = message:match('^connect to server error: (.+)$')
            if reason then
                local code = 'connect_failed'
                if reason == "token in login doesn't match token from configuration" then
                    code = 'auth_rejected'
                elseif reason == 'register control error' then code = 'login_rejected' end
                s.pending = false
                change(s, 'error', code, now)
            end
        end
    elseif level == 'D' and message == 'control message dispatcher exited' then
        s.pending = false
        change(s, 'reconnecting', 'control_closed', now)
    elseif level == 'W' and message == 'heartbeat timeout' then
        s.pending = false
        change(s, 'error', 'heartbeat_timeout', now)
    elseif level == 'E' then
        local reason = message:match('^pong message contains error: (.+)$')
        if reason then
            s.pending = false
            change(s, 'error', reason == "token in heartbeat doesn't match token from configuration" and
                'auth_rejected' or 'heartbeat_rejected', now)
        end
    end
end

function M.feed(s, chunk, now)
    if type(chunk) ~= 'string' then M.reset(s, now); return end
    local offset = 1
    while offset <= #chunk do
        local ending = chunk:find('\n', offset, true)
        local part = chunk:sub(offset, ending and ending - 1 or #chunk)
        if s.dropping then
            if ending then s.dropping = false end
        elseif #s.buffer + #part > limit then
            M.reset(s, now)
            s.dropping = not ending
        elseif ending then
            M.line(s, s.buffer .. part, now)
            s.buffer = ''
        else
            s.buffer = s.buffer .. part
        end
        if not ending then break end
        offset = ending + 1
    end
end

function M.snapshot(s)
    return {state = s.state, error_code = s.error_code, event_at = s.event_at, attempt = s.attempt}
end

return M
