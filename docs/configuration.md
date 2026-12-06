# Configuration Reference

This reference covers the supported UCI fields for `frpc 0.66.0`. Other frpc versions may have different defaults or behavior. See [architecture](architecture.md) for the runtime overview.

## Configuration Source and Identity

The only persistent configuration is `/etc/config/frpc-multi`. The service reads committed content without merging uncommitted LuCI/UCI drafts. Generated `/var/etc/frpc-multi/<id>.toml` files are runtime artifacts, not manually maintained configuration. The service does not read, migrate, or overwrite the legacy service's `/etc/config/frpc`.

| Section Type | Purpose |
| --- | --- |
| `global` | Global switch; distribution defaults are `global main` and `enabled '0'` |
| `server` | One connection, one independent frpc process |
| `proxy` | Publish a service through its owning connection |
| `visitor` | Access a remote STCP/SUDP service through its owning connection |

All sections must be named. IDs must match `[A-Za-z][A-Za-z0-9_]*`, be at most 64 characters, and be unique across types; anonymous sections are rejected. A child's `server` references the connection's stable ID, not its display name, array index, or remote name. LuCI does not allow existing IDs to change. Delete all children, including disabled ones, before deleting a connection.

The generator accepts at most one `global` and treats its absence as globally enabled; LuCI requires exactly one named `global`. Do not delete the distribution configuration's `main` to express disablement.

## Types and Defaults

In the tables below, "unset" means this project does not write the corresponding TOML field and leaves handling to the pinned frpc version. It is **not an empty string or numeric 0**, nor a promise of identical defaults across versions. Advanced boolean options in LuCI use three states: Default (omit from configuration) / Enabled / Disabled.

| Type | UCI Syntax and Restrictions |
| --- | --- |
| Boolean | `option field '1'` or `'0'`; strings such as `true`, `false`, and `yes` are rejected. The pure Lua interface also accepts booleans |
| Port | Decimal integer `1..65535`; no 0, automatic allocation, or negative ports |
| Integer | Decimal integer within the field's range; no fractions |
| Text | Valid nonempty UTF-8; general text allows escaped TAB/LF/CR but rejects other C0/C1 controls and DEL. Advanced text and map entries also forbid TAB/LF/CR; some required LuCI text fields reject whitespace-only values |
| Host | IP literal or ASCII DNS name; at most 253 characters overall and 63 per label, with no protocol prefix, path, or wildcard domain. Internationalized domain names must use ASCII form |
| IP | IP literal; no domain names, CIDR, interface names, or IPv6 zone IDs |
| list | Repeated `list field 'value'`, not a space-separated string. If present, it must be nonempty and contain no duplicates |
| map | UCI `list field 'key=value'`; detailed rules below |
| Certificate path | Restricted file paths under `/etc/frpc-multi/certs/` only; see the TLS subsection |

All sections, including disabled connections and proxy/visitor entries, are checked for allowed fields, types, required values, applicability, references, and name uniqueness. Disablement is not a way to save incomplete drafts. Remove inapplicable fields rather than setting them empty. Unknown fields are always rejected, not forwarded to frpc.

## Global and Common Fields

| Field | Section | Type | Default | Meaning |
| --- | --- | --- | --- | --- |
| `enabled` | All four types | Boolean | `1` | Packaged `global main` explicitly uses `0`; a child is emitted only when global, connection, and child switches are all enabled |
| `server` | proxy, visitor | Stable ID | Required | Local owning server section |
| `name` | proxy, visitor | Text | Required | frp protocol name; proxy names and visitor names must each be unique within a connection |
| `type` | proxy, visitor | Enum | Required by generator | Proxy: `tcp/udp/http/https/stcp/sudp`; Visitor: `stcp/sudp`. New LuCI entries default to `tcp` and `stcp`, respectively |

## Basic Connection Fields

| Field | Type | Default | Meaning and Applicability |
| --- | --- | --- | --- |
| `label` | Text | Unset | Display only; does not change identity or runtime TOML |
| `server_addr` | Host | Required | frps address, without `wss://` or a path |
| `server_port` | Port | Required | frps or WS/WSS endpoint port |
| `protocol` | Enum | `tcp` | `tcp`, `websocket`, `wss`; UI WS maps to `websocket`, not `ws` |
| `user` | Text | Unset | Client user namespace |
| `auth_method` | Enum | `token` | `token` or `oidc` |
| `token` | Text | Empty token | Omission or an empty string is allowed only in Token mode; remove this field entirely in OIDC mode |
| `tls_enable` | Boolean | `1` | TLS cannot be disabled for WSS |
| `tls_trusted_ca_file` | Certificate path | Unset | Trusted TLS CA, mapped to `transport.tls.trustedCaFile` |
| `tls_server_name` | Host | Unset | TLS verification name, mapped to `transport.tls.serverName` |

Connection transport and Proxy type are separate dimensions. A WSS connection can carry a TCP Proxy, for example; it does not automatically turn external TCP-port access into HTTPS. The server or its reverse proxy must actually support the selected WS/WSS endpoint. This project offers no custom WS paths or headers.

## Advanced Connection Fields

All fields here are `server` options and default to unset unless noted otherwise. TOML keys in the table explain exact mappings; do not enter them as UCI field names.

| UCI Field | Type/Range | TOML Key and Restrictions |
| --- | --- | --- |
| `auth_additional_scopes` | Enum list | `auth.additionalScopes`; only `HeartBeats`, `NewWorkConns`, not OIDC scope |
| `oidc_client_id` | Text | `auth.oidc.clientID`; required for OIDC |
| `oidc_client_secret` | Text/secret | `auth.oidc.clientSecret`; required for OIDC |
| `oidc_audience` | Text | `auth.oidc.audience` |
| `oidc_scope` | Text | `auth.oidc.scope`; not a list |
| `oidc_token_endpoint_url` | HTTP/HTTPS URL | `auth.oidc.tokenEndpointURL`; required for OIDC; no URL user information or fragment |
| `oidc_additional_endpoint_params` | map | `auth.oidc.additionalEndpointParams` |
| `oidc_trusted_ca_file` | Certificate path | `auth.oidc.trustedCaFile` |
| `oidc_insecure_skip_verify` | Boolean | `auth.oidc.insecureSkipVerify`; enabling disables OIDC endpoint certificate identity verification |
| `tls_cert_file` | Certificate path | `transport.tls.certFile`; paired with private key |
| `tls_key_file` | Certificate path/secret | `transport.tls.keyFile`; paired with client certificate |
| `tls_disable_custom_first_byte` | Boolean | `transport.tls.disableCustomTLSFirstByte` |
| `transport_proxy_url` | Proxy URL/may contain secrets | `transport.proxyURL`; only `http/socks5/ntlm`, explicit port, optional user information; no path or only trailing `/`; no query or fragment |
| `transport_dial_server_timeout` | Integer `1..2147483647` | `transport.dialServerTimeout`, seconds |
| `transport_dial_server_keepalive` | Integer `-1..2147483647` | `transport.dialServerKeepalive`, seconds; `-1` disables |
| `transport_connect_server_local_ip` | IP | `transport.connectServerLocalIP`, local source address |
| `transport_pool_count` | Integer `0..2147483647` | `transport.poolCount` |
| `transport_tcp_mux` | Boolean | `transport.tcpMux` |
| `transport_tcp_mux_keepalive_interval` | Integer `1..2147483647` | `transport.tcpMuxKeepaliveInterval`, seconds; cannot be set when TCPMux is explicitly disabled |
| `transport_heartbeat_interval` | Integer `-1..2147483647` | `transport.heartbeatInterval`, seconds; `-1` disables |
| `transport_heartbeat_timeout` | Integer `-1..2147483647` | `transport.heartbeatTimeout`, seconds; `-1` disables |
| `udp_packet_size` | Integer `1..65507` | `udpPacketSize` |
| `dns_server` | Host or host:port | `dnsServer`; IPv6 with a port uses `[IPv6]:port` |
| `nat_hole_stun_server` | Host or host:port | `natHoleStunServer`; does not add XTCP support |
| `log_level` | `trace/debug/info/warn/error` | `log.level`; accepted by the ordinary generator, forced to `debug` by the runtime service, read-only in LuCI |
| `log_disable_print_color` | Boolean | `log.disablePrintColor`; accepted by the ordinary generator, forced to `true` by the runtime service, read-only in LuCI |
| `metadatas` | map | `metadatas`; sent to the server, not purely local notes |

All `oidc_*` fields apply only to `auth_method 'oidc'` and are rejected in Token mode even if empty. OIDC uses OAuth2 Client Credentials, not interactive browser login. HTTP endpoints transmit Client Secret and tokens in plaintext; HTTPS with normal certificate verification is recommended. Connection proxy URLs do not support `https` or `socks5h`; do not infer support from other HTTP clients.

Heartbeat validation uses the pinned version's effective defaults: TCPMux is considered enabled when omitted. If interval/timeout are omitted or set to `0`, effective values are `-1/-1` with TCPMux enabled and `30/90` seconds with it disabled. When both effective values are positive, timeout must not be less than interval. The project still does not fill in defaults for other unset fields.

### TLS Paths and Verification

Paths for `tls_trusted_ca_file`, `tls_cert_file`, `tls_key_file`, and `oidc_trusted_ca_file` must start with `/etc/frpc-multi/certs/`. The suffix may contain only ASCII letters, digits, underscores, dots, slashes, and hyphens; any `..`, `//`, `/./`, trailing `/`, or `/.` is rejected. Arbitrary file paths, inline PEM, and file/exec ValueSource are not accepted.

When disabling connection TLS, remove `tls_trusted_ca_file`, `tls_server_name`, `tls_cert_file`, `tls_key_file`, and `tls_disable_custom_first_byte`. The OIDC CA belongs to an independent HTTP authentication channel and is not replaced by the connection TLS switch.

Passing path validation establishes only a valid string, not that files exist, are readable, contain matching/unexpired certificates, or complete a handshake. Administrators must deploy certificates/private keys separately and restrict permissions. TLS, WSS, or Logged in status does not establish verified server identity; identity verification is not guaranteed without a trusted CA.

## Basic Proxy Fields

In addition to common fields, the following apply to `proxy`.

| Field | Type | Default | Applicability |
| --- | --- | --- | --- |
| `local_ip` | Host | `127.0.0.1` | Ordinary local forwarding; forbidden in plugin mode |
| `local_port` | Port | Required | Ordinary local forwarding; forbidden in plugin mode |
| `remote_port` | Port | Required | TCP, UDP only |
| `custom_domains` | Domain list | Unset | HTTP, HTTPS only; at least this or subdomain is required; duplicate checks ignore case and trailing dots |
| `subdomain` | Single DNS label | Unset | HTTP, HTTPS only, no dots; availability depends on frps configuration |
| `secret_key` | Text/secret | Required | STCP, SUDP only; must be nonempty |
| `allow_users` | Text list | Unset | STCP, SUDP only |
| `plugin_type` | Enum | Ordinary forwarding | Omitted, empty string, or `none` means ordinary forwarding; `socks5`, `http_proxy` are available only for TCP/STCP |
| `plugin_auth_enable` | Boolean | `1` | Plugin mode only; `0` explicitly allows anonymous access |
| `plugin_username` | Text | Required with authentication | Authenticated plugins only; SOCKS5 at most 255 UTF-8 bytes, HTTP proxy usernames must not contain colons |
| `plugin_password` | Text/secret | Required with authentication | Authenticated plugins only; SOCKS5 at most 255 UTF-8 bytes |

TCP/UDP must not retain domain or private-proxy fields; HTTP/HTTPS must not retain remote-port or private-proxy fields; STCP/SUDP must not retain remote-port or domain fields.

Plugins let frpc provide a SOCKS5/HTTP forward proxy itself without another local proxy service; they are mutually exclusive with `local_ip/local_port`. Ordinary mode must not retain plugin authentication fields, and anonymous plugins must not retain usernames/passwords. SOCKS5 emits `plugin.username/password`; HTTP proxy emits `plugin.httpUser/httpPassword`. STCP `secret_key` and plugin authentication are separate layers.

SOCKS5 username/password and HTTP Basic do not encrypt credentials themselves. Connection TLS protects only frpc-to-frps traffic, not automatically external clients accessing public proxy ports. Prefer STCP or trusted networks and avoid open anonymous proxies.

## Advanced Proxy Fields

These optional fields are omitted by default. All apply to `proxy`, subject to type restrictions.

| UCI Field | Type/Range | TOML Key and Applicability |
| --- | --- | --- |
| `use_encryption` | Boolean | `transport.useEncryption`, all Proxy types |
| `use_compression` | Boolean | `transport.useCompression`, all Proxy types |
| `bandwidth_limit` | Text with unit | `transport.bandwidthLimit`, all types; nonnegative decimal plus `KB` or `MB` |
| `bandwidth_limit_mode` | `client/server` | `transport.bandwidthLimitMode`, all types |
| `proxy_protocol_version` | `v1/v2` | `transport.proxyProtocolVersion`; TCP, HTTP, HTTPS, STCP only; backend support required |
| `load_balancer_group` | Text | `loadBalancer.group`; TCP, HTTP, HTTPS only |
| `load_balancer_group_key` | Text/secret | `loadBalancer.groupKey`; TCP, HTTP, HTTPS only; group must also be present |
| `health_check_type` | `tcp/http` | `healthCheck.type`; ordinary TCP, HTTP, HTTPS, STCP only; not plugins, UDP, or SUDP |
| `health_check_timeout_seconds` | Integer `1..2147483647` | `healthCheck.timeoutSeconds`; check type must be set |
| `health_check_max_failed` | Integer `1..2147483647` | `healthCheck.maxFailed`; check type must be set |
| `health_check_interval_seconds` | Integer `1..2147483647` | `healthCheck.intervalSeconds`; check type must be set |
| `health_check_url` | Path starting with `/` | `healthCheck.path`; required for HTTP checks, not a complete URL |
| `health_check_http_headers` | header map | `healthCheck.httpHeaders`; HTTP checks only; encoded as an array of `{name,value}` |
| `locations` | Path list | `locations`; HTTP Proxy only; each starts with `/` |
| `http_user` | Text | `httpUser`; HTTP only, paired with password, no colons |
| `http_password` | Text/secret | `httpPassword`; HTTP only, paired with username |
| `host_header_rewrite` | Text | `hostHeaderRewrite`; HTTP only |
| `request_headers_set` | header map | `requestHeaders.set`; HTTP only |
| `response_headers_set` | header map | `responseHeaders.set`; HTTP only |
| `route_by_http_user` | Text | `routeByHTTPUser`; HTTP only, no colons |
| `metadatas` | map | `metadatas`; all Proxy types |
| `annotations` | map | `annotations`; all Proxy types, with additional annotation key and size restrictions |

Bandwidth limits convert to bytes using 1024/1048576. `0KB/0MB` means unlimited; a positive converted value must be at least 1 byte and at most `2147483647` to prevent overflow on 32-bit devices. LuCI accepts values such as `500KB` and `1.5MB`; the generator also accepts an integer followed immediately by a decimal point, but conventional decimal notation is recommended.

Load balancing is not automatic failover between connections. Failed health checks may unregister a proxy; the pinned version accumulates failures, so the count must not be described as strictly consecutive failures. HTTP-specific fields do not apply to transparent HTTPS TLS forwarding. Header `add/remove` and `http2` fields are not offered.

## Visitor Fields

In addition to common fields, the following apply to `visitor`. XTCP, fallback, and negative listening ports are not offered.

| Field | Type | Default | Meaning |
| --- | --- | --- | --- |
| `server_name` | Text | Required | Target remote Proxy name, not the local owning connection ID |
| `server_user` | Text | Unset | Target remote user |
| `secret_key` | Text/secret | Required | Key matching the target STCP/SUDP Proxy |
| `bind_addr` | IP | `127.0.0.1` | Local listening address; no domain names |
| `bind_port` | Port | Required | Local listening port |
| `use_encryption` | Boolean | Unset | `transport.useEncryption` |
| `use_compression` | Boolean | Unset | `transport.useCompression` |

Visitor and target Proxy must match in frps, type, name, user authorization, and key. LAN or wildcard listening expands local access; a tunnel key is not access control for the local listener. The generator checks listening conflicts only among enabled visitors of the same transport type in the current set, distinguishing STCP/TCP from SUDP/UDP, normalizing IPv4-mapped IPv6, and conservatively treating `::` as dual-stack. It does not fully detect external service occupancy; runtime bind results are authoritative.

## Lists and Maps

Ordinary lists include `custom_domains`, `allow_users`, `auth_additional_scopes`, and `locations`. Output is sorted by value, duplicate values are rejected, and a single string cannot replace multiple entries.

Map fields are `metadatas`, `annotations`, `oidc_additional_endpoint_params`, and the three HTTP header fields. Each entry splits at the first `=`; values may be empty and contain further equals signs. Keys must be nonempty and at most 253 bytes. Ordinary keys match `[A-Za-z0-9_][A-Za-z0-9_./-]*`; HTTP header keys use HTTP token characters and case-insensitive duplicate checks. Other map duplicate checks are case-sensitive. All map entries forbid control characters.

The name part of `annotations` is at most 63 bytes, starts and ends with an alphanumeric character, and permits alphanumerics, `_`, `.`, and `-` internally. It may have a lowercase DNS prefix and `/`; the prefix must not have a trailing dot. Combined key and value size is at most 262144 bytes. Map output is sorted by key, with each key separately TOML-quoted; dots in keys do not create extra configuration tables.

```uci
list metadatas 'environment=example'
list metadatas 'note=a=b'
list request_headers_set 'X-Example=synthetic'
```

The last entry is only for HTTP Proxy; do not put this standalone fragment in an inapplicable section.

## Example

This example has **the global switch and every entry disabled**. Replace `example.invalid`, ports, and the placeholder key with your own settings before enabling entries. Fields must remain complete and valid even when disabled. Configure a trusted CA and server name when certificate identity verification is required.

```uci
config global 'main'
        option enabled '0'

config server 'example_server'
        option enabled '0'
        option label 'Example Connection'
        option server_addr 'example.invalid'
        option server_port '7000'
        option protocol 'tcp'
        option auth_method 'token'
        option tls_enable '1'
        list metadatas 'environment=example'

config proxy 'example_tcp'
        option enabled '0'
        option server 'example_server'
        option name 'example-service'
        option type 'tcp'
        option local_ip '127.0.0.1'
        option local_port '8080'
        option remote_port '18080'

config visitor 'example_visitor'
        option enabled '0'
        option server 'example_server'
        option name 'example-visit'
        option type 'stcp'
        option server_name 'synthetic-provider'
        option secret_key 'SYNTHETIC-NOT-A-REAL-SECRET'
        option bind_addr '127.0.0.1'
        option bind_port '18081'
```

## Save, Apply, and Temporary Actions

The LuCI entry is Services → FRP Multi-Connection. Add/edit dialogs and the page's Save action only save drafts; they do not commit or start connections. Save & Apply saves forms, commits only `frpc-multi`, then invokes this service's `apply`; it does not invoke global UCI apply or reload networking/firewall. Do not substitute the global pending-changes bar for this page's apply process.

Commit and runtime apply are not one transaction. If validation or startup fails after commit, persistent UCI still contains the new values while old instances may continue or have rolled back. Use overview synchronization state to determine the outcome; Saved alone does not mean effective.

Local commands:

```sh
/usr/sbin/frpc-multi-check
/usr/sbin/frpc-multi status
/usr/sbin/frpc-multi apply
/usr/sbin/frpc-multi action example_server start
/usr/sbin/frpc-multi action example_server stop
/usr/sbin/frpc-multi action example_server restart
```

`frpc-multi-check` checks only committed content and enabled connections' native TOML without starting processes; it strictly requires `/usr/bin/frpc --version` to be `0.66.0`. `apply` does not perform UCI commit. Temporary actions use committed configuration and cannot start entries disabled globally or at connection level. Temporary `start/restart` still validates the full configuration and all enabled candidates but switches only the selected instance; `restart` forces that instance to restart.

Temporary `stop` neither changes `enabled` nor deletes persistent configuration; the next apply or service start may restore it. For persistent disablement, change `enabled`, save, and apply. The init script's `start/reload/restart` all perform idempotent `apply`, not forced restart of every instance. Local-only `stop-all` stops all this service's clients and observers and is not exposed over RPC.

<a id="状态含义"></a>

## Status Meanings

Process, connection, and apply status are three independent dimensions. LuCI refreshes every 5 seconds and pauses polling during modifying actions.

| Connection State | Meaning |
| --- | --- |
| `disabled` | No running process, and committed global or connection configuration is disabled |
| `stopped` | No running process; connection enabled with no apply error requiring error display |
| `unknown` | Process running without available, matching, fresh connection evidence; not a detected failure |
| `connecting` | Current process's first connection attempt observed |
| `online` | Successful login log received for the current attempt, with no subsequent invalidation observed; UI calls this Logged in |
| `reconnecting` | Control connection disconnected or a subsequent connection attempt started |
| `error` | Connection/login event failed, or an apply error exists while not running; inspect the respective reasons |

An old running process continues to show its actual connection evidence even after disabled configuration is committed; it is not falsely marked disabled. `online` does not establish successful Proxy registration, Visitor keys, forwarding, certificate identity, or apply synchronization.

| Apply State | Meaning |
| --- | --- |
| `synced` | Backend considers effective TOML consistent with committed configuration, with no disabled instances pending stop or recorded apply errors; does not guarantee an online process |
| `pending` | Differences such as unapplied/invalid configuration or old instances needing stop |
| `rollback` | Old configuration and process restored after local startup failure; new UCI was not automatically reverted |
| `error` | Apply, runtime directory, service query, rollback, or similar failure; inspect fixed error codes |

`last_error` is an apply diagnostic; `connection_error` diagnoses connection evidence. Counts include configured disabled children, not online proxies. Stale evidence, missing observers, or mismatched process identity downgrade status to unknown. `connection_event_age` is seconds since the latest state event, not uptime or network latency.

## Security and Unavailable Features

Tokens, access keys, plugin passwords, OIDC Secret, URL credentials, headers, and backups may contain secrets. LuCI password masking is not encryption; persistent UCI and runtime TOML store plaintext and require restricted permissions. Do not put them in public issues, screenshots, or repositories.

Arbitrary TOML, `includes`, `start`, `webServer.*`, `log.to`, file/exec ValueSource, arbitrary plugins, XTCP, TCPMUX Proxy, and KCP/QUIC connections are not offered. `transport_tcp_mux` controls connection multiplexing, not TCPMUX Proxy. The service does not automatically open firewalls, guarantee conflict-free system ports, or provide raw log browsing.
