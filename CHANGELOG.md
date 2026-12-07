# Changelog

User-visible changes by source version, not a record of published releases. Release assets, when available, are listed in [GitHub Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases).

## 0.3.1 - 2026-12-07

- Shortened connection action buttons and kept them on one line, retaining temporary-action tooltips and accessible labels.
- Added English and Simplified Chinese interface screenshots, README navigation, and a configuration model overview.

## 0.3.0 - 2026-12-06

- Added English source UI strings and a separate `luci-i18n-frpc-multi-zh-cn` Simplified Chinese language package for SDK, IPK, and APK builds.
- Added per-connection login status tied to the current frpc process, with five-second LuCI refreshes and connecting, reconnecting, error, and unknown states.
- Added advanced connection, Proxy, and Visitor fields for authentication, TLS, transport, and proxy settings.
- Pinned status collection to `frpc 0.66.0` without exposing its management API or raw logs.
- Made source deployment require an explicit SSH target with strict host-key verification and removed personal build paths.
- Added Lua 5.1 syntax checks, pinned CI actions, and a matching dated changelog requirement for release tags.

## 0.2.0 - 2026-12-05

- Added simultaneous connections managed by procd, UCI-to-TOML conversion, strict validation, idempotent apply, and rollback on local failure.
- Added a LuCI configuration interface and restricted rpcd actions.
- Added TCP/WS/WSS transports, TCP/UDP/HTTP/HTTPS/STCP/SUDP Proxies, and STCP/SUDP Visitors. Subsequent updates added `socks5` and `http_proxy` plugins.
