local events = require('frpc_multi.events')
local M = {}
local root = '/var/etc/frpc-multi/.observe'

local function private(stat, kind, mode)
    return stat and stat.type == kind and stat.uid == 0 and stat.modedec == mode
end

function M.run(id, config_path)
    if not events.valid_id(id) then return false end
    local fs, nixio = require('nixio.fs'), require('nixio')
    local normal = '/var/etc/frpc-multi/' .. id .. '.toml'
    local path = config_path or normal
    if path ~= normal then
        if type(path) ~= 'string' or not path:match('^/var/run/frpc%-multi%-status%-test%.[A-Za-z0-9]+/' .. id .. '%.toml$') then
            return false
        end
        local parent = path:match('^(.*)/[^/]+$')
        if not private(fs.lstat(parent), 'dir', 700) then return false end
    end
    if not private(fs.lstat(root), 'dir', 700) or not private(fs.lstat(path), 'reg', 600) then return false end
    nixio.umask('077')
    local pid = nixio.getpid()
    local fifo = root .. '/' .. id .. '.' .. pid .. '.fifo'
    local previous = fs.lstat(fifo)
    if previous then
        if not private(previous, 'fifo', 600) or not fs.unlink(fifo) then return false end
    end
    if not fs.mkfifo(fifo, '600') then return false end
    local created = fs.lstat(fifo)
    if not private(created, 'fifo', 600) then return false end
    -- Keep a read end alive across exec: collector respawn cannot cause SIGPIPE.
    -- Config must use console, never the rotating file logger (which replaces FIFOs).
    local output = nixio.open(fifo, nixio.open_flags('rdwr', 'nonblock'))
    if not output then return false end
    local opened = output:stat()
    if not private(opened, 'fifo', 600) or opened.ino ~= created.ino or opened.dev ~= created.dev then
        output:close()
        return false
    end
    local null = nixio.open('/dev/null', nixio.open_flags('wronly'))
    if not null then output:close(); return false end
    local redirected = nixio.dup(output, nixio.stdout) and nixio.dup(null, nixio.stderr)
    output:close()
    null:close()
    if not redirected or not nixio.setenv('FRP_MULTI_PID', tostring(pid)) then return false end
    -- exec preserves the PID so procd tracks frpc itself rather than a wrapper process.
    nixio.exec('/usr/bin/frpc', '-c', path)
    return false
end

if ... ~= 'frpc_multi.runner' then
    if not arg or #arg ~= 1 then os.exit(2) end
    local ok, result = pcall(M.run, arg[1])
    os.exit(ok and result and 0 or 1)
end

return M
