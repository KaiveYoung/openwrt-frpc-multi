**English** | [简体中文](README.zh-CN.md)

# openwrt-frpc-multi

An OpenWrt frpc multi-connection manager with a native LuCI interface. Multiple server connections run simultaneously as independent procd instances, each with its own Proxies and Visitors.

Uses upstream [frp](https://github.com/fatedier/frp) without modifying its protocol or binary. This is not an official frp or OpenWrt project.

Source: [KaiveYoung/openwrt-frpc-multi](https://github.com/KaiveYoung/openwrt-frpc-multi). Version **0.3.0 is in development and not yet released**. Check [Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases) for published packages; if no release is available, build from source as described below.

## Features

- TCP, WebSocket, and WSS connection transports; TCP, UDP, HTTP, HTTPS, STCP, and SUDP Proxies; STCP/SUDP Visitors.
- Built-in `socks5` and `http_proxy` plugins for TCP/STCP Proxies, with authentication required by default.
- Token/OIDC authentication, TLS, rate limits, health checks, and other typed configuration fields.
- UCI configuration converted to validated TOML; unchanged instances are not restarted, with rollback on local startup failure.
- Per-connection start/stop/restart, process and login status, English UI, and an optional Simplified Chinese language package.

Transport and Proxy type are separate choices: WSS can carry a TCP Proxy. A running process or successful login does not guarantee working application traffic.

## Requirements

The **0.3.0** development version targets **frpc 0.66.0**. The checker rejects other frpc versions; administrators must keep the runtime binary aligned. frpc is not bundled.

Requires OpenWrt with procd/rpcd, Lua 5.1, UCI/ubus Lua bindings, LuCI JSON/nixio libraries, `flock`, and LuCI JavaScript forms. Packages support opkg/IPK and apk/APKv3 formats. Architecture labels `all`/`noarch` do not guarantee firmware compatibility. Compatibility across OpenWrt derivatives, newer dependencies, and every advanced configuration is not guaranteed; SDK builds and the full device package lifecycle remain unverified.

## Quick Start

Read [Installation and Build](docs/installation.md) for dependencies, package selection, backups, and rollback. On a build host with GNU make/tar, gzip, and LuCI's `po2lmo`:

```sh
git clone https://github.com/KaiveYoung/openwrt-frpc-multi.git
cd openwrt-frpc-multi
make
```

Packages are written to `bin/packages/`. Set `PO2LMO=/absolute/path/po2lmo` if needed. For APK output, use `make apk` with apk-tools 3 (`apk mkpkg`), `fakeroot`, and GNU findutils. Packages are unsigned by default; checksums verify integrity, not publisher authenticity.

For an opkg device, transfer the matching IPKs and install them using your actual paths:

```sh
opkg install /path/to/frpc-multi_0.3.0-1_all.ipk /path/to/luci-app-frpc-multi_0.3.0-1_all.ipk
opkg install /path/to/luci-i18n-frpc-multi-zh-cn_0.3.0-1_all.ipk
```

The language package is optional and follows LuCI's selected language. APK installation is covered in the installation guide. Installation may reload rpcd. The initial configuration is disabled and empty; existing FRP services are not imported or disabled.

1. Open **Services > FRP Multi-Connection** in LuCI; log in again if permissions have not refreshed.
2. Add a connection with a unique stable ID, server hostname or IP (not a `wss://` URL), port, transport, and authentication.
3. Add Proxies or Visitors to that connection. STCP/SUDP require matching remote configuration, names, and keys.
4. Enable the connection and global switch, then **Save & Apply**. Disabled entries must also be valid.
5. Check status and confirm forwarding with actual application requests.

Edit persistent configuration through LuCI or `/etc/config/frpc-multi`, not generated `/var/etc/frpc-multi/*.toml` files.

## Command Line

```sh
frpc-multi-check
frpc-multi status
frpc-multi apply
frpc-multi action example start
frpc-multi action example stop
frpc-multi action example restart
```

Replace `example` with a connection ID. The checker validates committed configuration without starting connections. Temporary actions do not change UCI; stopped connections may resume on apply or boot. `/etc/init.d/frpc-multi restart` is an idempotent apply, not a forced restart of all instances.

## Security

- Configuration and backups contain plaintext secrets; UI masking is not encryption. Redact credentials from reports, screenshots, and logs.
- TLS must be configured with a trusted CA and hostname for server verification. WSS requires a WSS-capable endpoint.
- SOCKS/HTTP proxy authentication does not encrypt the client link. Prefer trusted networks or STCP; do not expose anonymous public proxies.
- The service requires device administration privileges. It does not manage frps, change firewall rules, or overwrite `/etc/config/frpc` or `/etc/init.d/frpc`.

## Documentation

- [Installation and Build](docs/installation.md)
- [Configuration Reference](docs/configuration.md)
- [Architecture and Interfaces](docs/architecture.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Contributing and Releases](CONTRIBUTING.md)
- [Security Policy](SECURITY.md)
- [Changelog](CHANGELOG.md)

## License

Original code and documentation use the [MIT License](LICENSE). Dependencies retain their own licenses; see [Third-Party Notices](THIRD_PARTY_NOTICES.md).
