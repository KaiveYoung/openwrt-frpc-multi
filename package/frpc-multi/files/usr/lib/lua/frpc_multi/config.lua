-- Pure Lua 5.1, frpc 0.66.0. No UCI, filesystem or process access.
-- generate({{['.name']='main', ['.type']='server', ...}, ...})
-- returns {[server_id]=toml}, or nil, {{section=index, field=constant, code=constant}}.
-- Validation stops at the first error; errors is always an array.
-- All sections (even disabled ones) are validated. enabled defaults to true.
-- Input lists must be dense arrays. Unknown options are rejected, not forwarded.
-- Empty/missing token is supported in token mode; OIDC forbids residual token.
-- Advanced options follow the fixed frp v0.66.0 pkg/config/v1 schema.
-- Plugins replace local forwarding on TCP/STCP; authentication defaults to true.
-- Bind checks cover this generated set only, conservatively treating :: as
-- dual-stack. Bind addresses are IP literals; hosts/domains use ASCII DNS names.
local M = {}

local function fail(index, field, code)
    error({section = index, field = field, code = code}, 0)
end

local function array(value, index, field)
    if type(value) ~= 'table' or getmetatable(value) ~= nil then
        fail(index, field, 'expected_list')
    end
    local count = 0
    for k in pairs(value) do
        if type(k) ~= 'number' or k < 1 or k % 1 ~= 0 then
            fail(index, field, 'expected_list')
        end
        count = count + 1
    end
    for i = 1, count do
        if value[i] == nil then fail(index, field, 'expected_list') end
    end
    return count
end

local function text(value, index, field, optional)
    if value == nil and optional then return nil end
    if type(value) ~= 'string' or value == '' then
        fail(index, field, 'expected_string')
    end
    -- Validate UTF-8 (including overlong forms, surrogates and Unicode range).
    -- TAB/LF/CR are escaped below; other C0/C1 controls and DEL are rejected.
    local i = 1
    while i <= #value do
        local b = value:byte(i)
        local n, cp, min = 1, b, 0
        if b >= 194 and b <= 223 then n, cp, min = 2, b - 192, 128
        elseif b >= 224 and b <= 239 then n, cp, min = 3, b - 224, 2048
        elseif b >= 240 and b <= 244 then n, cp, min = 4, b - 240, 65536
        elseif b >= 128 then fail(index, field, 'invalid_utf8') end
        for j = 1, n - 1 do
            local c = value:byte(i + j)
            if not c or c < 128 or c > 191 then fail(index, field, 'invalid_utf8') end
            cp = cp * 64 + c - 128
        end
        if cp < min or cp > 1114111 or (cp >= 55296 and cp <= 57343) then
            fail(index, field, 'invalid_utf8')
        end
        if (cp < 32 and cp ~= 9 and cp ~= 10 and cp ~= 13) or
            (cp >= 127 and cp <= 159) then fail(index, field, 'control_character') end
        i = i + n
    end
    return value
end

local function boolean(value, index, field)
    if value == nil or value == true or value == '1' then return true end
    if value == false or value == '0' then return false end
    fail(index, field, 'expected_boolean')
end

local function port(value, index, field)
    if type(value) == 'string' then
        if not value:match('^%d+$') then fail(index, field, 'expected_port') end
        value = tonumber(value)
    end
    if type(value) ~= 'number' or value ~= value or value < 1 or
        value > 65535 or value % 1 ~= 0 then fail(index, field, 'expected_port') end
    return value
end

local function id(value, index, field)
    if type(value) ~= 'string' or #value > 64 or
        not value:match('^[A-Za-z][A-Za-z0-9_]*$') then
        fail(index, field, 'invalid_id')
    end
    return value
end

local function ipv4(s)
    local a, b, c, d = s:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
    if not a then return nil end
    local parts = {a, b, c, d}
    for i, v in ipairs(parts) do
        if #v > 3 or (#v > 1 and v:sub(1, 1) == '0') or tonumber(v) > 255 then return nil end
        parts[i] = tonumber(v)
    end
    return table.concat(parts, '.')
end

local function ip(s)
    local v4 = ipv4(s)
    if v4 then return 'v4', v4, v4 == '0.0.0.0' end
    if not s:find(':', 1, true) or s:find('[^%x:%.]') then return nil end
    -- Convert an IPv4 tail before expanding IPv6 zero compression.
    if s:find('.', 1, true) then
        local prefix, tail = s:match('^(.*:)([^:]+)$')
        local tail4 = tail and ipv4(tail)
        if not tail4 then return nil end
        local a, b, c, d = tail4:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
        s = prefix .. string.format('%x:%x', a * 256 + b, c * 256 + d)
    end
    local first = s:find('::', 1, true)
    if first and s:find('::', first + 2, true) then return nil end
    local function groups(part)
        local result = {}
        if part == '' then return result end
        if part:sub(1, 1) == ':' or part:sub(-1) == ':' then return nil end
        for v in part:gmatch('[^:]+') do
            if #v > 4 then return nil end
            result[#result + 1] = tonumber(v, 16)
        end
        return result
    end
    local left = groups(first and s:sub(1, first - 1) or s)
    local right = groups(first and s:sub(first + 2) or '')
    if not left or not right then return nil end
    local count = #left + #right
    if (first and count >= 8) or (not first and count ~= 8) then return nil end
    if first then for _ = 1, 8 - count do left[#left + 1] = 0 end end
    for _, v in ipairs(right) do left[#left + 1] = v end
    local zero = true
    for _, v in ipairs(left) do if v ~= 0 then zero = false end end
    -- IPv4-mapped addresses share the IPv4 bind namespace.
    if left[1] == 0 and left[2] == 0 and left[3] == 0 and left[4] == 0 and
        left[5] == 0 and left[6] == 65535 then
        local mapped = string.format('%d.%d.%d.%d', math.floor(left[7] / 256),
            left[7] % 256, math.floor(left[8] / 256), left[8] % 256)
        return 'v4', mapped, mapped == '0.0.0.0'
    end
    return 'v6', table.concat(left, ':'), zero
end

local function domain(value, index, field)
    text(value, index, field)
    if #value > 253 then fail(index, field, 'invalid_domain') end
    local name = value:gsub('%.$', '')
    if name == '' or name:sub(1, 1) == '.' or name:sub(-1) == '.' or name:find('..', 1, true) then
        fail(index, field, 'invalid_domain')
    end
    for label in name:gmatch('[^.]+') do
        if #label > 63 or not label:match('^[A-Za-z0-9][A-Za-z0-9%-]*$') or
            label:sub(-1) == '-' then fail(index, field, 'invalid_domain') end
    end
    return value
end

local function host(value, index, field)
    text(value, index, field)
    if ip(value) then return value end
    if value:match('^[%d%.]+$') then fail(index, field, 'invalid_host') end
    return domain(value, index, field)
end

local function list(value, index, field, domains)
    if value == nil then return nil end
    local count = array(value, index, field)
    if count == 0 then fail(index, field, 'empty_list') end
    local result, seen = {}, {}
    for _, v in ipairs(value) do
        if domains then domain(v, index, field) else text(v, index, field) end
        local key = domains and v:lower():gsub('%.$', '') or v
        if seen[key] then fail(index, field, 'duplicate_value') end
        seen[key] = true
        result[#result + 1] = v
    end
    table.sort(result)
    return result
end

local fields = {
    global = {enabled = true},
    server = {enabled = true, label = true, server_addr = true, server_port = true,
        protocol = true, user = true, token = true, tls_enable = true,
        tls_trusted_ca_file = true, tls_server_name = true},
    proxy = {enabled = true, server = true, name = true, type = true,
        local_ip = true, local_port = true, remote_port = true,
        custom_domains = true, subdomain = true, secret_key = true, allow_users = true,
        plugin_type = true, plugin_auth_enable = true, plugin_username = true, plugin_password = true},
    visitor = {enabled = true, server = true, name = true, type = true,
        server_name = true, server_user = true, secret_key = true,
        bind_addr = true, bind_port = true}
}
local metadata = {['.type'] = true, ['.name'] = true, ['.anonymous'] = true, ['.index'] = true}
local proxy_types = {tcp = true, udp = true, http = true, https = true, stcp = true, sudp = true}

local function quote(s)
    -- frpc renders Go templates before parsing TOML. Encode opening delimiters
    -- at the TOML layer so user values cannot execute template expressions.
    return '"' .. s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\t', '\\t'):
        gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('{{', '\\u007b\\u007b') .. '"'
end

local function clean(value, index, field)
    text(value, index, field)
    if value:find('[%z\1-\31\127]') then fail(index, field, 'control_character') end
    return value
end

local function cert(value, index, field)
    text(value, index, field)
    if not value:match('^/etc/frpc%-multi/certs/[A-Za-z0-9_./%-]+$') or
        value:find('..', 1, true) or value:find('//', 1, true) or
        value:sub(-1) == '/' or value:find('/./', 1, true) or value:sub(-2) == '/.' then
        fail(index, field, 'invalid_cert_path')
    end
    return value
end

local function integer(value, index, field, min, max)
    if type(value) == 'string' then
        if not value:match('^%-?%d+$') then fail(index, field, 'expected_integer') end
        value = tonumber(value)
    end
    if type(value) ~= 'number' or value ~= value or value < min or value > max or
        value % 1 ~= 0 then fail(index, field, 'expected_integer') end
    return value
end

local function url(value, index, field, proxy)
    clean(value, index, field)
    local scheme, authority, rest = value:match('^([a-z0-9]+)://([^/?#]+)(.*)$')
    local supported = proxy and {http=true, socks5=true, ntlm=true} or {http=true, https=true}
    if not scheme or not supported[scheme] or
        value:find('%s') or value:find('\\', 1, true) or value:find('#', 1, true) then
        fail(index, field, 'invalid_url')
    end
    if value:gsub('%%%x%x', ''):find('%%') then fail(index, field, 'invalid_url') end
    if proxy then
        if rest ~= '' and rest ~= '/' then fail(index, field, 'invalid_url') end
        authority = authority:match('^[^@]+@(.+)$') or authority
    elseif authority:find('@', 1, true) then fail(index, field, 'invalid_url') end
    local address, number
    if authority:sub(1, 1) == '[' then
        address, number = authority:match('^%[([^%]]+)%]:(%d+)$')
        if not address then address = authority:match('^%[([^%]]+)%]$') end
        if not address or not ip(address) then fail(index, field, 'invalid_url') end
    else
        address, number = authority:match('^([^:]+):(%d+)$')
        if not address then
            if authority:find(':', 1, true) then fail(index, field, 'invalid_url') end
            address = authority
        end
        host(address, index, field)
    end
    if proxy and not number then fail(index, field, 'invalid_url') end
    if number then port(number, index, field) end
    return value
end

local function header_key(key)
    return key:match("^[!#$%%&'*+%.%^_`|~%w%-]+$") ~= nil
end

local function map(value, index, field, headers)
    local count = array(value, index, field)
    if count == 0 then fail(index, field, 'empty_list') end
    local result, seen, size = {}, {}, 0
    for _, entry in ipairs(value) do
        clean(entry, index, field)
        local key, val = entry:match('^([^=]+)=(.*)$')
        if not key or #key > 253 or (headers and not header_key(key)) or
            (not headers and not key:match('^[A-Za-z0-9_][A-Za-z0-9_./%-]*$')) then
            fail(index, field, 'invalid_map_key')
        end
        if field == 'annotations' then
            local prefix, name = key:match('^(.-)/([^/]+)$')
            name = name or key
            if #name > 63 or not name:match('^[A-Za-z0-9][A-Za-z0-9_.%-]*$') or
                not name:sub(-1):match('[A-Za-z0-9]') then fail(index, field, 'invalid_map_key') end
            if prefix then
                if prefix:sub(-1) == '.' or prefix ~= prefix:lower() then
                    fail(index, field, 'invalid_map_key')
                end
                domain(prefix, index, field)
            end
        end
        local identity = headers and key:lower() or key
        if seen[identity] then fail(index, field, 'duplicate_value') end
        seen[identity] = true
        size = size + #key + #val
        result[#result + 1] = {key = key, value = val}
    end
    if field == 'annotations' and size > 262144 then fail(index, field, 'annotations_too_large') end
    table.sort(result, function(a, b) return a.key < b.key end)
    return result
end

-- Ordered, typed optional whitelist. Bounds are product limits, not Go int limits.
local advanced = {
    server = {
        {'auth_additional_scopes', 'auth.additionalScopes', 'scopes'},
        {'oidc_client_id', 'auth.oidc.clientID', 'text'},
        {'oidc_client_secret', 'auth.oidc.clientSecret', 'text'},
        {'oidc_audience', 'auth.oidc.audience', 'text'},
        {'oidc_scope', 'auth.oidc.scope', 'text'},
        {'oidc_token_endpoint_url', 'auth.oidc.tokenEndpointURL', 'url'},
        {'oidc_additional_endpoint_params', 'auth.oidc.additionalEndpointParams', 'map'},
        {'oidc_trusted_ca_file', 'auth.oidc.trustedCaFile', 'cert'},
        {'oidc_insecure_skip_verify', 'auth.oidc.insecureSkipVerify', 'bool'},
        {'tls_cert_file', 'transport.tls.certFile', 'cert'},
        {'tls_key_file', 'transport.tls.keyFile', 'cert'},
        {'tls_disable_custom_first_byte', 'transport.tls.disableCustomTLSFirstByte', 'bool'},
        {'transport_proxy_url', 'transport.proxyURL', 'proxy_url'},
        {'transport_dial_server_timeout', 'transport.dialServerTimeout', 'int', 1, 2147483647},
        {'transport_dial_server_keepalive', 'transport.dialServerKeepalive', 'int', -1, 2147483647},
        {'transport_connect_server_local_ip', 'transport.connectServerLocalIP', 'ip'},
        {'transport_pool_count', 'transport.poolCount', 'int', 0, 2147483647},
        {'transport_tcp_mux', 'transport.tcpMux', 'bool'},
        {'transport_tcp_mux_keepalive_interval', 'transport.tcpMuxKeepaliveInterval', 'int', 1, 2147483647},
        {'transport_heartbeat_interval', 'transport.heartbeatInterval', 'int', -1, 2147483647},
        {'transport_heartbeat_timeout', 'transport.heartbeatTimeout', 'int', -1, 2147483647},
        {'udp_packet_size', 'udpPacketSize', 'int', 1, 65507},
        {'dns_server', 'dnsServer', 'endpoint'},
        {'nat_hole_stun_server', 'natHoleStunServer', 'endpoint'},
        {'log_level', 'log.level', 'enum', {trace=true, debug=true, info=true, warn=true, error=true}},
        {'log_disable_print_color', 'log.disablePrintColor', 'bool'},
        {'metadatas', 'metadatas', 'map'}
    },
    proxy = {
        {'use_encryption', 'transport.useEncryption', 'bool'},
        {'use_compression', 'transport.useCompression', 'bool'},
        {'bandwidth_limit', 'transport.bandwidthLimit', 'bandwidth'},
        {'bandwidth_limit_mode', 'transport.bandwidthLimitMode', 'enum', {client=true, server=true}},
        {'proxy_protocol_version', 'transport.proxyProtocolVersion', 'enum', {v1=true, v2=true}},
        {'load_balancer_group', 'loadBalancer.group', 'text'},
        {'load_balancer_group_key', 'loadBalancer.groupKey', 'text'},
        {'health_check_type', 'healthCheck.type', 'enum', {tcp=true, http=true}},
        {'health_check_timeout_seconds', 'healthCheck.timeoutSeconds', 'int', 1, 2147483647},
        {'health_check_max_failed', 'healthCheck.maxFailed', 'int', 1, 2147483647},
        {'health_check_interval_seconds', 'healthCheck.intervalSeconds', 'int', 1, 2147483647},
        {'health_check_url', 'healthCheck.path', 'path'},
        {'health_check_http_headers', 'healthCheck.httpHeaders', 'headers'},
        {'locations', 'locations', 'paths'},
        {'http_user', 'httpUser', 'text'},
        {'http_password', 'httpPassword', 'text'},
        {'host_header_rewrite', 'hostHeaderRewrite', 'text'},
        {'request_headers_set', 'requestHeaders.set', 'header_map'},
        {'response_headers_set', 'responseHeaders.set', 'header_map'},
        {'route_by_http_user', 'routeByHTTPUser', 'text'},
        {'metadatas', 'metadatas', 'map'},
        {'annotations', 'annotations', 'map'}
    },
    visitor = {
        {'use_encryption', 'transport.useEncryption', 'bool'},
        {'use_compression', 'transport.useCompression', 'bool'}
    }
}
fields.server.auth_method = true
for kind, specs in pairs(advanced) do
    for _, spec in ipairs(specs) do fields[kind][spec[1]] = true end
end

local function optional_options(s, n)
    n.advanced = {}
    for _, spec in ipairs(advanced[n.kind] or {}) do
        local key, toml, kind = spec[1], spec[2], spec[3]
        local value, index = s[key], n.index
        if value ~= nil then
            if kind == 'bool' then value = boolean(value, index, key)
            elseif kind == 'int' then value = integer(value, index, key, spec[4], spec[5])
            elseif kind == 'enum' then
                if type(value) ~= 'string' or not spec[4][value] then fail(index, key, 'invalid_value') end
            elseif kind == 'cert' then value = cert(value, index, key)
            elseif kind == 'url' or kind == 'proxy_url' then value = url(value, index, key, kind == 'proxy_url')
            elseif kind == 'map' or kind == 'header_map' or kind == 'headers' then
                value = map(value, index, key, kind ~= 'map')
            elseif kind == 'paths' or kind == 'scopes' then
                value = list(value, index, key)
                for _, item in ipairs(value) do
                    clean(item, index, key)
                    if kind == 'scopes' then
                        if item ~= 'HeartBeats' and item ~= 'NewWorkConns' then fail(index, key, 'invalid_value') end
                    elseif item:sub(1, 1) ~= '/' then fail(index, key, 'invalid_path') end
                end
            elseif kind == 'ip' then
                clean(value, index, key)
                if not ip(value) then fail(index, key, 'expected_ip_literal') end
            elseif kind == 'endpoint' then
                clean(value, index, key)
                local address, number = value:match('^%[([^%]]+)%]:(%d+)$')
                if not address then address, number = value:match('^([^:]+):(%d+)$') end
                if address then host(address, index, key); port(number, index, key)
                else host(value, index, key) end
            elseif kind == 'bandwidth' then
                clean(value, index, key)
                local number, unit = value:match('^(%d+%.?%d*)([KM]B)$')
                if not number or not tonumber(number) or tonumber(number) > 2147483647 or
                    (unit ~= 'KB' and unit ~= 'MB') then fail(index, key, 'invalid_bandwidth') end
                local bytes = tonumber(number) * (unit == 'KB' and 1024 or 1048576)
                -- The target armv7 frpc casts bytes to int for its limiter burst.
                if bytes > 2147483647 or (bytes > 0 and bytes < 1) then
                    fail(index, key, 'invalid_bandwidth')
                end
            else
                clean(value, index, key)
                if kind == 'path' and value:sub(1, 1) ~= '/' then fail(index, key, 'invalid_path') end
            end
            n.advanced[#n.advanced + 1] = {key = toml, value = value, kind = kind}
        end
    end
end

local function generate(sections, observe)
    if observe ~= nil and type(observe) ~= 'boolean' then fail(0, 'observe', 'expected_boolean') end
    array(sections, 0, 'sections')
    local servers, children, ids, global, normalized = {}, {}, {}, true, {}
    local has_global = false
    for index, s in ipairs(sections) do
        if type(s) ~= 'table' or getmetatable(s) ~= nil then fail(index, 'section', 'expected_table') end
        local kind = s['.type']
        if type(kind) ~= 'string' or not fields[kind] then fail(index, 'section', 'invalid_type') end
        local sid = id(s['.name'], index, 'id')
        if s['.anonymous'] ~= nil and s['.anonymous'] ~= false then fail(index, 'id', 'anonymous_section') end
        if ids[sid] then fail(index, 'id', 'duplicate_id') end
        ids[sid] = true
        for k in pairs(s) do
            if not fields[kind][k] and not metadata[k] then fail(index, 'options', 'unknown_option') end
        end
        local n = {id = sid, kind = kind, index = index, enabled = boolean(s.enabled, index, 'enabled')}
        normalized[#normalized + 1] = n
        if kind == 'global' then
            if has_global then fail(index, 'section', 'duplicate_global') end
            has_global, global = true, n.enabled
        elseif kind == 'server' then
            n.addr = host(s.server_addr, index, 'server_addr')
            n.port = port(s.server_port, index, 'server_port')
            n.protocol = s.protocol == nil and 'tcp' or s.protocol
            if n.protocol ~= 'tcp' and n.protocol ~= 'websocket' and n.protocol ~= 'wss' then
                fail(index, 'protocol', 'invalid_protocol')
            end
            text(s.label, index, 'label', true)
            n.user = text(s.user, index, 'user', true)
            n.auth_method = s.auth_method == nil and 'token' or s.auth_method
            if n.auth_method ~= 'token' and n.auth_method ~= 'oidc' then fail(index, 'auth_method', 'invalid_value') end
            if n.auth_method == 'oidc' then
                if s.token ~= nil then fail(index, 'token', 'inapplicable_option') end
                for _, key in ipairs({'oidc_client_id', 'oidc_client_secret', 'oidc_token_endpoint_url'}) do
                    text(s[key], index, key)
                end
            else
                n.token = (s.token == nil or s.token == '') and '' or text(s.token, index, 'token')
                for _, spec in ipairs(advanced.server) do
                    if spec[1]:match('^oidc_') and s[spec[1]] ~= nil then
                        fail(index, spec[1], 'inapplicable_option')
                    end
                end
            end
            n.tls = boolean(s.tls_enable, index, 'tls_enable')
            if not n.tls and n.protocol == 'wss' then fail(index, 'tls_enable', 'wss_requires_tls') end
            if s.tls_trusted_ca_file ~= nil then n.ca = cert(s.tls_trusted_ca_file, index, 'tls_trusted_ca_file') end
            if s.tls_server_name ~= nil then n.tls_name = host(s.tls_server_name, index, 'tls_server_name') end
            if not n.tls and (n.ca or n.tls_name) then fail(index, 'tls_enable', 'tls_options_disabled') end
            for _, key in ipairs({'tls_cert_file', 'tls_key_file', 'tls_disable_custom_first_byte'}) do
                if not n.tls and s[key] ~= nil then fail(index, key, 'tls_options_disabled') end
            end
            if (s.tls_cert_file ~= nil) ~= (s.tls_key_file ~= nil) then
                fail(index, s.tls_cert_file == nil and 'tls_cert_file' or 'tls_key_file', 'certificate_pair_required')
            end
            servers[sid] = n
        else
            n.server = id(s.server, index, 'server')
            n.name = text(s.name, index, 'name')
            n.type = s.type
            if type(n.type) ~= 'string' or not proxy_types[n.type] or
                (kind == 'visitor' and n.type ~= 'stcp' and n.type ~= 'sudp') then
                fail(index, 'type', 'invalid_type')
            end
            if kind == 'proxy' then
                if s.plugin_type ~= nil and s.plugin_type ~= '' and s.plugin_type ~= 'none' then
                    if s.plugin_type ~= 'socks5' and s.plugin_type ~= 'http_proxy' then
                        fail(index, 'plugin_type', 'invalid_plugin_type')
                    end
                    n.plugin = s.plugin_type
                end
                if n.plugin then
                    if n.type ~= 'tcp' and n.type ~= 'stcp' then
                        fail(index, 'type', 'plugin_requires_stream_proxy')
                    end
                    for _, key in ipairs({'local_ip', 'local_port'}) do
                        if s[key] ~= nil then fail(index, key, 'inapplicable_option') end
                    end
                    if boolean(s.plugin_auth_enable, index, 'plugin_auth_enable') then
                        n.plugin_username = text(s.plugin_username, index, 'plugin_username')
                        n.plugin_password = text(s.plugin_password, index, 'plugin_password')
                        if n.plugin == 'socks5' then
                            for _, key in ipairs({'plugin_username', 'plugin_password'}) do
                                if #n[key] > 255 then fail(index, key, 'plugin_credential_too_long') end
                            end
                        elseif n.plugin_username:find(':', 1, true) then
                            fail(index, 'plugin_username', 'invalid_plugin_username')
                        end
                    else
                        for _, key in ipairs({'plugin_username', 'plugin_password'}) do
                            if s[key] ~= nil then fail(index, key, 'inapplicable_option') end
                        end
                    end
                else
                    for _, key in ipairs({'plugin_auth_enable', 'plugin_username', 'plugin_password'}) do
                        if s[key] ~= nil then fail(index, key, 'inapplicable_option') end
                    end
                    n.local_ip = host(s.local_ip == nil and '127.0.0.1' or s.local_ip, index, 'local_ip')
                    n.local_port = port(s.local_port, index, 'local_port')
                end
                local allowed = {}
                if n.type == 'tcp' or n.type == 'udp' then
                    n.remote_port = port(s.remote_port, index, 'remote_port')
                    allowed.remote_port = true
                elseif n.type == 'http' or n.type == 'https' then
                    n.domains = list(s.custom_domains, index, 'custom_domains', true)
                    if s.subdomain ~= nil then
                        n.subdomain = domain(s.subdomain, index, 'subdomain')
                        if n.subdomain:find('.', 1, true) then fail(index, 'subdomain', 'invalid_subdomain') end
                    end
                    if not n.domains and not n.subdomain then fail(index, 'custom_domains', 'domain_required') end
                    allowed.custom_domains, allowed.subdomain = true, true
                else
                    n.secret = text(s.secret_key, index, 'secret_key')
                    n.users = list(s.allow_users, index, 'allow_users', false)
                    allowed.secret_key, allowed.allow_users = true, true
                end
                for _, key in ipairs({'remote_port', 'custom_domains', 'subdomain', 'secret_key', 'allow_users'}) do
                    if s[key] ~= nil and not allowed[key] then fail(index, key, 'inapplicable_option') end
                end
            else
                n.server_name = text(s.server_name, index, 'server_name')
                n.server_user = text(s.server_user, index, 'server_user', true)
                n.secret = text(s.secret_key, index, 'secret_key')
                n.bind_addr = text(s.bind_addr == nil and '127.0.0.1' or s.bind_addr, index, 'bind_addr')
                n.family, n.bind_key, n.wild = ip(n.bind_addr)
                if not n.family then fail(index, 'bind_addr', 'expected_ip_literal') end
                n.bind_port = port(s.bind_port, index, 'bind_port')
            end
            children[#children + 1] = n
        end
        optional_options(s, n)
        if kind == 'server' then
            local function effective(key, default)
                if s[key] == nil or tonumber(s[key]) == 0 then return default end
                return tonumber(s[key])
            end
            local mux = s.transport_tcp_mux == nil or boolean(s.transport_tcp_mux, index, 'transport_tcp_mux')
            local interval = effective('transport_heartbeat_interval', mux and -1 or 30)
            local timeout = effective('transport_heartbeat_timeout', mux and -1 or 90)
            if timeout > 0 and interval > 0 and timeout < interval then
                fail(index, 'transport_heartbeat_timeout', 'heartbeat_timeout_too_short')
            end
            if not mux and s.transport_tcp_mux_keepalive_interval ~= nil then
                fail(index, 'transport_tcp_mux_keepalive_interval', 'inapplicable_option')
            end
        elseif kind == 'proxy' then
            for _, key in ipairs({'locations', 'http_user', 'http_password', 'host_header_rewrite',
                'request_headers_set', 'response_headers_set', 'route_by_http_user'}) do
                if n.type ~= 'http' and s[key] ~= nil then fail(index, key, 'inapplicable_option') end
            end
            if s.proxy_protocol_version ~= nil and n.type ~= 'tcp' and n.type ~= 'http' and
                n.type ~= 'https' and n.type ~= 'stcp' then fail(index, 'proxy_protocol_version', 'inapplicable_option') end
            if s.load_balancer_group_key ~= nil and s.load_balancer_group == nil then
                fail(index, 'load_balancer_group', 'group_required')
            end
            if n.type ~= 'tcp' and n.type ~= 'http' and n.type ~= 'https' then
                for _, key in ipairs({'load_balancer_group', 'load_balancer_group_key'}) do
                    if s[key] ~= nil then fail(index, key, 'inapplicable_option') end
                end
            end
            if (s.http_user ~= nil) ~= (s.http_password ~= nil) then
                fail(index, s.http_user == nil and 'http_user' or 'http_password', 'http_auth_pair_required')
            end
            for _, key in ipairs({'http_user', 'route_by_http_user'}) do
                if s[key] and s[key]:find(':', 1, true) then fail(index, key, 'invalid_http_user') end
            end
            for _, spec in ipairs(advanced.proxy) do
                local key = spec[1]
                if key:match('^health_check_') and s[key] ~= nil then
                    if n.plugin then fail(index, key, 'health_check_plugin_conflict') end
                    if n.type == 'udp' or n.type == 'sudp' then fail(index, key, 'inapplicable_option') end
                    if key ~= 'health_check_type' and s.health_check_type == nil then
                        fail(index, 'health_check_type', 'health_check_type_required')
                    end
                    if (key == 'health_check_url' or key == 'health_check_http_headers') and
                        s.health_check_type ~= 'http' then fail(index, key, 'inapplicable_option') end
                end
            end
            if s.health_check_type == 'http' and s.health_check_url == nil then
                fail(index, 'health_check_url', 'health_check_path_required')
            end
        end
    end
    local names, listeners = {}, {}
    for _, n in ipairs(children) do
        if not servers[n.server] then fail(n.index, 'server', 'missing_server') end
        local key = n.server .. ':' .. n.kind
        names[key] = names[key] or {}
        if names[key][n.name] then fail(n.index, 'name', 'duplicate_name') end
        names[key][n.name] = true
        if global and n.enabled and servers[n.server].enabled and n.kind == 'visitor' then
            for _, old in ipairs(listeners) do
                if n.type == old.type and n.bind_port == old.bind_port and
                    ((n.family == old.family and (n.wild or old.wild or n.bind_key == old.bind_key)) or
                    (n.family == 'v6' and n.wild) or (old.family == 'v6' and old.wild)) then
                    fail(n.index, 'bind_port', 'listener_conflict')
                end
            end
            listeners[#listeners + 1] = n
        end
    end
    table.sort(normalized, function(a, b) return a.id < b.id end)
    table.sort(children, function(a, b) return a.id < b.id end)
    local result = {}
    for _, n in ipairs(normalized) do
        if n.kind == 'server' and global and n.enabled then
            local lines = {}
            local function put(key, value, kind)
                if value == nil then return end
                local encoded
                if type(value) == 'string' then encoded = quote(value)
                elseif type(value) == 'boolean' then encoded = value and 'true' or 'false'
                elseif type(value) == 'number' then encoded = string.format('%d', value)
                elseif kind == 'map' or kind == 'header_map' or kind == 'headers' then
                    local items = {}
                    for _, entry in ipairs(value) do
                        if kind == 'headers' then
                            items[#items + 1] = '{ name = ' .. quote(entry.key) .. ', value = ' .. quote(entry.value) .. ' }'
                        else
                            items[#items + 1] = quote(entry.key) .. ' = ' .. quote(entry.value)
                        end
                    end
                    encoded = kind == 'headers' and ('[' .. table.concat(items, ', ') .. ']') or
                        ('{ ' .. table.concat(items, ', ') .. ' }')
                else
                    local items = {}
                    for _, v in ipairs(value) do items[#items + 1] = quote(v) end
                    encoded = '[' .. table.concat(items, ', ') .. ']'
                end
                lines[#lines + 1] = key .. ' = ' .. encoded
            end
            local function put_advanced(item)
                for _, option in ipairs(item.advanced) do
                    if not (observe and item.kind == 'server' and
                        (option.key == 'log.level' or option.key == 'log.disablePrintColor')) then
                        put(option.key, option.value, option.kind)
                    end
                end
            end
            put('serverAddr', n.addr)
            put('serverPort', n.port)
            put('user', n.user)
            put('loginFailExit', false)
            put('log.to', 'console')
            if observe then
                -- runner redirects console to its private FIFO; file logging rotates FIFOs into files.
                put('log.level', 'debug')
                put('log.disablePrintColor', true)
            end
            put('auth.method', n.auth_method)
            put('auth.token', n.token)
            put('transport.protocol', n.protocol)
            put('transport.tls.enable', n.tls)
            put('transport.tls.trustedCaFile', n.ca)
            put('transport.tls.serverName', n.tls_name)
            put_advanced(n)
            -- Emit each array-of-tables contiguously, with stable IDs within it.
            for _, kind in ipairs({'proxy', 'visitor'}) do
                for _, c in ipairs(children) do
                    if c.server == n.id and c.enabled and c.kind == kind then
                        lines[#lines + 1] = '\n[[' .. (kind == 'proxy' and 'proxies' or 'visitors') .. ']]'
                        put('name', c.name)
                        put('type', c.type)
                        if kind == 'proxy' then
                            put('localIP', c.local_ip)
                            put('localPort', c.local_port)
                            put('remotePort', c.remote_port)
                            put('customDomains', c.domains)
                            put('subdomain', c.subdomain)
                            put('secretKey', c.secret)
                            put('allowUsers', c.users)
                            put('plugin.type', c.plugin)
                            if c.plugin == 'socks5' then
                                put('plugin.username', c.plugin_username)
                                put('plugin.password', c.plugin_password)
                            elseif c.plugin == 'http_proxy' then
                                put('plugin.httpUser', c.plugin_username)
                                put('plugin.httpPassword', c.plugin_password)
                            end
                        else
                            put('serverName', c.server_name)
                            put('serverUser', c.server_user)
                            put('secretKey', c.secret)
                            put('bindAddr', c.bind_addr)
                            put('bindPort', c.bind_port)
                        end
                        put_advanced(c)
                    end
                end
            end
            result[n.id] = table.concat(lines, '\n') .. '\n'
        end
    end
    return result
end

function M.generate(sections, observe)
    local ok, result = pcall(generate, sections, observe)
    if ok then return result end
    if type(result) == 'table' then return nil, {result} end
    -- Never expose an unexpected Lua exception containing caller-controlled data.
    return nil, {{section = 0, field = 'sections', code = 'invalid_input'}}
end

return M
