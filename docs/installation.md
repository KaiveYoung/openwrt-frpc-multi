# Installation and Building

Version `0.3.0` is in development and not yet released. Check [Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases) for published packages; if none are available, build from source below. Package filenames in this guide reflect the current source version, not a published release or a device-compatibility guarantee.

## Requirements

Use `frpc 0.66.0`: configuration and connection-status recognition depend on this version. Dependencies alone do not enforce the exact version, so check it before installation and after dependency upgrades.

| Dependency | Purpose |
| --- | --- |
| `frpc` | `/usr/bin/frpc`, version `0.66.0` |
| `lua`, `libuci-lua`, `libubus-lua` | Lua 5.1, UCI, and ubus |
| `luci-lib-jsonc`, `luci-lib-nixio`, `flock` | JSON, processes/filesystems, and locking |
| `luci-base` | LuCI interface, RPC, menus, and ACLs |
| procd, rpcd | Process supervision and RPC |

Use IPK packages on opkg firmware and APKv3 packages on apk firmware; formats are not interchangeable. Check the target before choosing packages:

```sh
ubus call system board
/usr/bin/frpc --version
opkg print-architecture
df -h
free
```

On apk firmware, use `apk --print-arch` instead of `opkg print-architecture`. Check available storage and memory, existing FRP services, and port conflicts. The upstream `frpc` dependency may include its own init script; review its startup behavior rather than disabling other services or forcing package replacement.

## Build Local Packages

The build host needs Linux, GNU Make, GNU tar, gzip, and coreutils; Git is needed to clone the source. The project packages contain scripts, translations, and configuration, so standalone packaging does not need target cross-compilation; the device supplies frpc. The Chinese translation additionally needs LuCI's `po2lmo`, available from an SDK at `staging_dir/hostpkg/bin/po2lmo`; set `PO2LMO=/absolute/path/po2lmo` if it is not on `PATH`.

```sh
git clone https://github.com/KaiveYoung/openwrt-frpc-multi.git
cd openwrt-frpc-multi
make
make frpc-multi
make luci-app-frpc-multi
make luci-i18n-frpc-multi-zh-cn
```

`make` builds all three IPKs; the other targets build individual packages. Output defaults to `bin/packages/`. Override output and temporary workspace paths as needed:

```sh
make OUTPUT_DIR="$HOME/build/openwrt-frpc-multi/packages" \
     WORK_DIR="$HOME/.cache/openwrt-frpc-multi/build" SOURCE_DATE_EPOCH=0
```

For APKv3, also provide GNU findutils, `sha256sum`, `fakeroot`, and `apk-tools 3` with `mkpkg`. Use SDK host tools through `APK=/absolute/path/apk`, or suitable Alpine 3.23 tools; apk-tools 2 cannot create these packages.

```sh
make apk
```

Individual targets are `frpc-multi-apk`, `luci-app-frpc-multi-apk`, and `luci-i18n-frpc-multi-zh-cn-apk`. The same output, workspace, timestamp, and translation-tool overrides apply. `make clean` removes only the current versions of the three IPKs and three APKs in the output directory.

## OpenWrt SDK

Use an SDK matching the firmware and architecture. Put the entire repository in `package/openwrt-frpc-multi/`, retaining the root `LICENSE`. From the SDK root:

```sh
git clone https://github.com/KaiveYoung/openwrt-frpc-multi.git package/openwrt-frpc-multi
make menuconfig
make package/frpc-multi/compile V=s
make package/luci-app-frpc-multi/compile V=s
```

Select the backend and LuCI application. For Chinese, enable LuCI's `zh_Hans` translation option and prepare the feeds and `luci-base/host` dependency. The SDK configuration determines IPK or APK output. SDK builds remain unverified. Do not run `package/*/Makefile` directly on a regular host or force mismatched dependencies.

## Install and Configure

Back up existing configuration, packages, and user-supplied certificates in a restricted location before installation or upgrade. Transfer packages using normal SSH host verification. Install only packages whose source and checksums you trust.

For opkg firmware:

```sh
opkg install /path/to/frpc-multi_0.3.0-1_all.ipk /path/to/luci-app-frpc-multi_0.3.0-1_all.ipk
```

For apk firmware, local packages are unsigned by default:

```sh
apk add --allow-untrusted /path/to/frpc-multi-0.3.0-r1.apk /path/to/luci-app-frpc-multi-0.3.0-r1.apk
```

`--allow-untrusted` bypasses signature trust checks, not dependency checks. Use it only for reviewed local packages, never as a global default. For signed distribution, build with `APK_SIGN_KEY=/restricted/path/private-key.pem` and distribute the public key through a trusted channel. Keep private signing keys outside source and package output directories.

Install the matching `luci-i18n-frpc-multi-zh-cn` package if needed. Refresh the browser afterward; the language follows LuCI's global selection or detection, and otherwise falls back to English.

```sh
frpc-multi-check
frpc-multi status
```

Open **Services > FRP Multi-Connection**, configure connections, and use **Save & Apply**. New installations are globally disabled with no connections. Package hooks may enable/start the service and reload rpcd, even with this disabled configuration. Check `/etc/init.d/frpc-multi enabled` and use `/etc/init.d/frpc-multi enable` if boot startup is needed.

Persistent configuration is `/etc/config/frpc-multi` (mode 0600). Runtime files under `/var/etc/frpc-multi/` include plaintext credentials and require directory mode 0700 and file mode 0600. Place user-managed certificates and private keys under `/etc/frpc-multi/certs/` with restricted access. Do not edit generated TOML. See the [configuration reference](configuration.md).

## Upgrade, Disable, or Remove

Before upgrading, validate the configuration, keep restricted backups of UCI, certificates, and the previous packages, and read the [changelog](../CHANGELOG.md). Preserve modified configuration; inspect any `.opkg-*` or `.apk-new` files after upgrade. Do not force overwrites or use options such as `--clean-protected`. Older versions may reject new fields, so rollback may require a compatible configuration as well as previous packages.

```sh
/etc/init.d/frpc-multi stop
```

This stops current instances only. For persistent disablement, turn off the global switch and apply, or disable boot startup as appropriate. Applying again may restore temporarily stopped enabled connections.

Removal interrupts this service's connections. Back up first and remove the LuCI application before the backend. Do not recursively remove shared `frpc` or LuCI dependencies, delete other services' configuration, or overwrite `/etc/init.d/frpc` or `/etc/config/frpc`.
