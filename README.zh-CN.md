[English](README.md) | **简体中文**

# openwrt-frpc-multi

OpenWrt 上的 frpc 多连接管理器，提供原生 LuCI 界面。多个服务器连接以独立 procd 实例同时运行，各自管理 Proxy 和 Visitor。

使用上游 [frp](https://github.com/fatedier/frp)，不修改协议或二进制。本项目不是 frp 或 OpenWrt 的官方项目。

源码仓库：[KaiveYoung/openwrt-frpc-multi](https://github.com/KaiveYoung/openwrt-frpc-multi)。**0.3.0 仍在开发中，尚未发布**。已发布安装包请查看 [Releases](https://github.com/KaiveYoung/openwrt-frpc-multi/releases)；若暂无 Release，请按下文从源码构建。

## 功能

- TCP、WebSocket、WSS 连接传输；TCP、UDP、HTTP、HTTPS、STCP、SUDP Proxy；STCP/SUDP Visitor。
- TCP/STCP Proxy 支持内置 `socks5` 和 `http_proxy` 插件，默认要求认证。
- Token/OIDC 认证、TLS、限速、健康检查及其他类型化配置字段。
- 将 UCI 配置转换为经过校验的 TOML；配置未变的实例不重启，本地启动失败时回退。
- 逐连接启动、停止和重启，进程及登录状态，英文界面和可选的简体中文语言包。

传输协议与 Proxy 类型分别选择，例如 WSS 可以承载 TCP Proxy。进程运行或登录成功不代表实际业务转发正常。

## 环境要求

开发版本 **0.3.0** 面向 **frpc 0.66.0**。检查器拒绝其他 frpc 版本，管理员应确保运行时二进制符合要求。项目不捆绑 frpc。

需要 OpenWrt 的 procd/rpcd、Lua 5.1、UCI/ubus Lua 绑定、LuCI JSON/nixio 库、`flock` 及 LuCI JavaScript 表单。提供 opkg/IPK 和 apk/APKv3 格式包。`all`/`noarch` 架构标记不保证固件兼容。不保证兼容所有 OpenWrt 衍生版本、新版依赖或每项高级配置；SDK 构建和完整设备包生命周期尚未验证。

## 快速开始

依赖、包格式选择、备份及回退见[安装与构建](docs/installation.md)。在具备 GNU make/tar、gzip 及 LuCI `po2lmo` 的构建机上执行：

```sh
git clone https://github.com/KaiveYoung/openwrt-frpc-multi.git
cd openwrt-frpc-multi
make
```

包输出至 `bin/packages/`。必要时设置 `PO2LMO=/absolute/path/po2lmo`。生成 APK 使用 `make apk`，还需 apk-tools 3（`apk mkpkg`）、`fakeroot` 和 GNU findutils。安装包默认未签名，校验和只能验证完整性，不能验证发布者身份。

对于 opkg 设备，传输匹配的 IPK 后，使用实际路径安装：

```sh
opkg install /path/to/frpc-multi_0.3.0-1_all.ipk /path/to/luci-app-frpc-multi_0.3.0-1_all.ipk
opkg install /path/to/luci-i18n-frpc-multi-zh-cn_0.3.0-1_all.ipk
```

语言包可选，随 LuCI 当前语言生效。APK 安装见安装指南。安装可能重载 rpcd。初始配置为空且默认禁用，不会导入或停用现有 FRP 服务。

1. 在 LuCI 打开 **服务 > FRP 多连接**（英文为 **Services > FRP Multi-Connection**）；如权限尚未刷新，重新登录。
2. 新增连接，填写唯一稳定 ID、服务器域名或 IP（不是 `wss://` URL）、端口、传输和认证。
3. 在连接下添加 Proxy 或 Visitor。STCP/SUDP 需要配套的远端配置、名称和密钥。
4. 启用连接与全局开关，然后**保存并应用**。禁用条目也必须配置合法。
5. 查看状态，并通过实际业务请求确认转发。

通过 LuCI 或 `/etc/config/frpc-multi` 修改持久配置，不要编辑生成的 `/var/etc/frpc-multi/*.toml` 文件。

## 命令行

```sh
frpc-multi-check
frpc-multi status
frpc-multi apply
frpc-multi action example start
frpc-multi action example stop
frpc-multi action example restart
```

将 `example` 替换为连接 ID。检查器仅校验已提交配置，不启动连接。临时操作不修改 UCI，停止的连接可能在应用或开机后恢复。`/etc/init.d/frpc-multi restart` 是幂等应用，不是强制重启全部实例。

## 安全

- 配置与备份包含明文秘密，界面掩码不是加密。报告、截图及日志应隐去凭据。
- TLS 需正确配置受信 CA 和域名才能验证服务端身份。WSS 需要支持 WSS 的入口。
- SOCKS/HTTP 代理认证不加密客户端链路。优先使用可信网络或 STCP，不要开放匿名公网代理。
- 服务需要设备管理权限，不管理 frps，不更改防火墙，不覆盖 `/etc/config/frpc` 或 `/etc/init.d/frpc`。

## 文档

- [安装与构建](docs/installation.md)
- [配置参考](docs/configuration.md)
- [架构与接口](docs/architecture.md)
- [故障排查](docs/troubleshooting.md)
- [贡献与发布](CONTRIBUTING.md)
- [安全策略](SECURITY.md)
- [变更记录](CHANGELOG.md)

## 许可证

原创代码和文档采用 [MIT License](LICENSE)。依赖保留各自许可证，详见[第三方说明](THIRD_PARTY_NOTICES.md)。
