# Troubleshooting

Investigate in the order configuration → apply → process → login → Proxy/Visitor → actual payload. Success at one layer does not establish success at another. Do not output raw UCI, TOML, or logs while troubleshooting; diagnostic material should contain only fixed error codes and synthetic reproductions.

## Missing Page or Insufficient Permissions

Confirm that both project packages and LuCI dependencies are installed. The menu entry is Services → FRP Multi-Connection. After installation, rpcd must load the new plugin and ACL; log in again first to avoid using an old session without the new permissions. The browser path is `/cgi-bin/luci/admin/services/frpc-multi`.

If the page is still missing, an administrator should check that plugin, menu, and ACL files are complete and package versions match. Do not grant arbitrary ubus, file, or shell permissions as a workaround, or mistake a menu permission problem for configuration generation failure.

## Configuration Validation Fails

```sh
/usr/sbin/frpc-multi-check
```

This command checks only committed content, which may differ from LuCI drafts; changes saved but not committed do not reach the checker. First verify that `/usr/bin/frpc --version` is exactly `0.66.0`.

Backend errors normally provide a section index, field, and fixed error code without echoing input values. Check the following against the [configuration reference](configuration.md):

- Sections are named and IDs are unique; child `server` references point to real connections.
- Disabled entries are complete, with no inapplicable fields left after a type change.
- Lists use UCI `list`, not space-separated strings; maps have no duplicate keys.
- Ports are valid integers, STCP/SUDP have keys, and HTTP/HTTPS have domains or a subdomain.
- OIDC/Token are mutually exclusive, client certificates and private keys are paired, and CA paths are within the restricted directory.

Do not pass unknown fields directly into TOML or disable safety checks to make validation pass. Suppressing frpc diagnostics during native parsing is a deliberate tradeoff to prevent secret disclosure.

## Saved but Not Applied

The page's Save action only saves drafts; Save & Apply commits this configuration package and invokes runtime apply. These are not a single transaction. If apply fails, the new UCI may remain while old instances continue running or have rolled back.

```sh
/usr/sbin/frpc-multi status
```

Check `apply_state`, `last_error`, and page notifications. `pending` indicates runtime differences; `rollback` means the old configuration is in use after local startup failure; `error` indicates an apply or system query error. `config_changed` means persistent configuration changed during apply; stop concurrent writes, then check and apply again. Do not overwrite runtime TOML or restore old UCI manually merely to remove the difference.

`apply_interrupted` is a conservative interruption marker, not confirmation that configuration was applied. Before applying again, check persistent configuration and device resources, especially for concurrent actions from another management session.

## Process Not Running or Repeatedly Exiting

Confirm that both global and connection switches are enabled. Check for a temporary stop, invalid configuration, candidate validation failure, or local startup failure. Check storage, memory, certificate paths, and runtime directory permissions. Static validation cannot detect every system port conflict.

The init `restart` action only performs idempotent apply and may not restart an existing valid instance. To force a single connection restart, first confirm the interruption scope, then use `frpc-multi action <id> restart`. Do not use `killall frpc`, which may affect other services.

## Process Running but Connection Unknown

`unknown` does not mean a disconnection has been confirmed. A new process, missing observer, stale observation, mismatched identity generation, or lack of a new complete login attempt after observer restart all conservatively produce unknown status. Check the fixed `connection_error`; do not manually mark a connection online based on old logs or a PID.

After the observer recovers, a healthy process that produces no new login event may remain unknown. If confirmation is needed, restart that connection during a planned interruption window, rather than restarting all connections. If unknown status recurs under high load, check device resources; excessive log volume can disrupt observation.

## Login Failure or Repeated Reconnection

Check server address/port, reachability, Token/OIDC, server version, and transport endpoint. WS uses `websocket`; WSS requires an endpoint that actually supports WSS. An ordinary frps TLS port is not equivalent to WSS.

For TLS errors, check the trusted CA, server name, certificate validity period, and device clock; do not simply disable certificate verification. There is a delay between a network black hole and frpc's native keepalive detection; the page is not an instantaneous network probe.

## Logged In but Traffic Fails

Logged in only establishes a control-connection login event. It does not guarantee remote ports, proxy names, backend services, domain routing, Visitor authorization, or successful data transfer.

- TCP/UDP: check the local service, frps remote port, and external network access conditions.
- HTTP/HTTPS: check the frps virtual host endpoint, domains/subdomain, and routing; HTTP-specific fields do not apply to transparent HTTPS forwarding.
- STCP/SUDP: check the same target frps, Proxy name, `server_user`, `allow_users`, and `secret_key`; local `server` is not the remote Proxy name.
- Plugins: check independent plugin authentication; the STCP key and SOCKS/HTTP credentials are separate layers. Avoid anonymous public access as an authentication troubleshooting method.
- Health checks, load balancing, bandwidth limits, and PROXY Protocol: check actual backend capabilities and pinned-version semantics, not just successful configuration parsing.

For public reports, use the [issue template](../.github/ISSUE_TEMPLATE/bug_report.yml) and record a minimal reproduction, per-layer results, and redacted errors. Follow the [security policy](../SECURITY.md) for vulnerabilities or credential disclosure.
