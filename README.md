**English** | [简体中文](README.zh-CN.md)

# openwrt-frpc-multi

An OpenWrt frpc multi-connection manager with a native LuCI interface. Multiple server connections run simultaneously as independent procd instances, each with its own Proxies and Visitors.

Uses upstream [frp](https://github.com/fatedier/frp) without modifying its protocol or binary. This is not an official frp or OpenWrt project.

Source: [KaiveYoung/openwrt-frpc-multi](https://github.com/KaiveYoung/openwrt-frpc-multi). Download **0.3.1** packages from [Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases/tag/v0.3.1), or build from source as described below.

[Screenshots](#screenshots) · [Quick Start](#quick-start) · [Command Line](#command-line) · [Documentation](#documentation)

## Features

- TCP, WebSocket, and WSS connection transports; TCP, UDP, HTTP, HTTPS, STCP, and SUDP Proxies; STCP/SUDP Visitors.
- Built-in `socks5` and `http_proxy` plugins for TCP/STCP Proxies, with authentication required by default.
- Token/OIDC authentication, TLS, rate limits, health checks, and other typed configuration fields.
- UCI configuration converted to validated TOML; unchanged instances are not restarted, with rollback on local startup failure.
- Per-connection start/stop/restart, process and login status, English UI, and an optional Simplified Chinese language package.

Transport and Proxy type are separate choices: WSS can carry a TCP Proxy. A running process or successful login does not guarantee working application traffic.

## Screenshots

The English LuCI interface is shown below; an optional Simplified Chinese language package is available. Screenshots use the actual LuCI forms with synthetic configuration and status data in a local preview, not a live router. Theme and layout may vary with your firmware.

**Connection overview:** view process, login, and synchronization states separately, manage each connection, and organize its Proxies and Visitors.

![LuCI overview showing two connections, their runtime states, Proxies, and Visitors](docs/screenshots/overview.png)

<details>
<summary>Connection and Proxy configuration</summary>

**Server connection:** configure a stable ID, server address, transport, authentication, and TLS. The Advanced tab exposes additional connection options.

![LuCI server connection form with transport and TLS settings](docs/screenshots/connection.png)

**TCP Proxy:** select the parent connection and forward a local service to a remote port. Other Proxy types and built-in client plugins are selected in the same form.

![LuCI TCP Proxy form forwarding a local web service to remote port 18080](docs/screenshots/proxy.png)

</details>

## Configuration Model

- **Connection:** one frps endpoint with its own transport, authentication, TLS settings, and independent frpc process.
- **Proxy (provide services):** publish a local TCP/UDP or web service, or offer private access through STCP/SUDP.
- **Visitor (access services):** connect to a remote STCP/SUDP Proxy through a local listening port; the listener defaults to `127.0.0.1`.

Create the connection first, then select its stable ID as the parent of each Proxy or Visitor. See the [Configuration Reference](docs/configuration.md) for supported fields and examples.

## Requirements

Version **0.3.1** targets **frpc 0.66.0**. The checker rejects other frpc versions; administrators must keep the runtime binary aligned. frpc is not bundled.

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
opkg install /path/to/frpc-multi_0.3.1-1_all.ipk /path/to/luci-app-frpc-multi_0.3.1-1_all.ipk
opkg install /path/to/luci-i18n-frpc-multi-zh-cn_0.3.1-1_all.ipk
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
