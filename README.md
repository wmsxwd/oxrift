# Oxrift

Oxrift 是一个用 Rust 编写特化多用户性能和单节点多实例功能的代理核心，支持包括vless、anytls在内的多种代理协议。

| 功能 | 配置文档 |
| --- | --- |
| 代理协议 | Mixed、HTTP、SOCKS5、VLESS、VMess、Trojan、Shadowsocks、AnyTLS、Mieru、Hysteria2、TUIC、Snell、MASQUE、NaïveProxy。WireGuard 和 ShadowsocksR 支持双向代理，SSH 支持出站。见[入站](docs/inbounds/README.md)和[出站](docs/outbounds/README.md)。 |
| 传输与安全 | RAW (TCP)、WebSocket、HTTPUpgrade、HTTP/2、gRPC、QUIC、XHTTP、mKCP，以及 TLS 和 REALITY。各协议支持的组合见[传输](docs/transports/README.md)和[安全设置](docs/security/README.md)。 |
| 本机接入 | [HTTP 和 Windows 系统代理](docs/system-proxy.md)、[Windows/Linux TUN](docs/inbounds/tun.md) 和 [Fake-IP](docs/dns.md#tun-dns-和-fake-ip)。 |
| 路由与 DNS | 按域名、IP、来源和端口分流，支持规则组合、GeoSite、GeoIP 和自定义 DNS 上游。见[路由](docs/routing.md)、[Geo 数据](docs/geodata.md)和 [DNS](docs/dns.md)。 |
| 面板托管 | 通过 [V2Node](docs/panels/v2node.md) 、[Xboard 机器模式](docs/panels/xbnode.md) 或 [PPanel](docs/panels/ppanel.md) 同步节点和用户，并上报流量。 |

## Linux 一键安装

适用于运行 systemd 的 x86_64 和 ARM64 Linux，要求 glibc 2.35 或更新版本，并已安装 `curl`。用 root 用户执行其中一条。

**打开中文管理菜单**

```bash
curl -fsSLo oxrift-install.sh https://raw.githubusercontent.com/wmsxwd/oxrift/main/scripts/install.sh && bash oxrift-install.sh --menu
```

首次安装选 `1`，需要接入 V2Node 可直接选 `13`，按提示输入面板地址、节点 ID 和密钥。安装后用 root 运行 `oxriftctl` 再次打开菜单。已有安装也可以用上面的命令打开菜单，选 `12` 单独安装或更新管理脚本。

| 编号 | 操作 |
| --- | --- |
| 0 | 用 `vi` 或指定的编辑器修改主配置。校验通过后保存，可选择立即重启。 |
| 1–3 | 安装、更新、卸载核心。安装和更新会开启自启并重启服务。卸载保留配置、服务用户和管理脚本。 |
| 4–8 | 启动、停止、重启、查看状态和跟踪日志。按 Ctrl+C 结束日志跟踪。 |
| 9–10 | 开启或关闭开机自启。 |
| 11–13 | 查看核心版本、更新管理脚本、生成 V2Node 配置并安装。已有自定义配置时请用选项 `0` 编辑。 |
| 14 | 在运行中的 firewalld 默认区域或 UFW 放行指定的 TCP 和 UDP 端口。输入 `ALL` 并确认会放行全部端口，可能暴露其他服务。建议只开放所需端口。 |
| 15 | 退出菜单。 |

管理脚本来自本仓库的 `main` 分支。核心仍从 [hajidishu/oxrift Releases](https://github.com/hajidishu/oxrift/releases) 下载并校验 SHA-256。

**安装或更新 Oxrift**

```bash
curl -fsSLo oxrift-install.sh https://raw.githubusercontent.com/wmsxwd/oxrift/main/scripts/install.sh && bash oxrift-install.sh
```

**安装并接入 V2Node 面板**

```bash
curl -fsSLo oxrift-install.sh https://raw.githubusercontent.com/wmsxwd/oxrift/main/scripts/install.sh && bash oxrift-install.sh --interface v2node --api-host 'https://panel.example.com' --node-id '12' --api-key '你的节点通讯密钥'
```

`--interface` 指定面板 API 接口，目前支持 `v2node`。把示例中的地址、ID 和密钥换成面板提供的值。一个面板有多个节点时，可以写 `--node-id '12,13'`。脚本会生成 `/etc/oxrift/oxrift.yaml` 并启动开机自启的 `oxrift.service`，节点和用户由面板下发。更新时会保留原有配置。更换面板或接入多个面板的写法见 [V2Node 配置](docs/panels/v2node.md)。

用 `journalctl -u oxrift -f` 查看同步日志。需要手动添加节点时，参见[本地配置](docs/configuration.md)，保存后运行 `systemctl restart oxrift`。

## 手动运行

从 v0.0.2 起，可以在 [GitHub Releases](https://github.com/hajidishu/oxrift/releases) 直接下载对应系统的可执行文件。Linux 下载后要赋予执行权限，例如 `chmod +x oxrift-linux-amd64`。Windows 使用 `oxrift-windows-amd64.exe`。项目和第三方许可证可在发布页单独下载。

也可以在仓库根目录用 Rust 1.92 或更新版本编译。构建 AWS-LC 的 TLS 组件需要 C/C++ 工具链、CMake 和 libclang。Windows 如果找不到 libclang，请将 `LIBCLANG_PATH` 指向包含 `libclang.dll` 的目录。

```sh
cargo build --release --locked -p oxrift
```

在同一目录创建下面两个文件。`oxrift.yaml` 指定配置来源，`config.yaml` 定义代理行为。

**`oxrift.yaml`**

```yaml
schema_version: 2
config_files:
  personal: "./config.yaml"  # “personal”为可自定义的配置实例名
```

**`config.yaml`**

```yaml
inbounds:
  local:  # “local”为可自定义的入站名
    protocol: socks5
    listen: "127.0.0.1:1080"
```

在配置文件所在目录运行程序。例如在 Linux x86_64 上运行 `./oxrift-linux-amd64 run --config oxrift.yaml`，在 Windows PowerShell 中运行 `.\oxrift-windows-amd64.exe run --config oxrift.yaml`。如果是从源码编译，仓库根目录下的可执行文件路径如下。

```sh
./target/release/oxrift run --config oxrift.yaml
```

把应用的 SOCKS5 代理地址设为 `127.0.0.1:1080`。此示例的流量默认直连。要经远程代理转发，在 `config.yaml` 中添加[出站](docs/outbounds/README.md)，并在[路由](docs/routing.md)中将其设为默认出站。

## 配置文档

- [在线文档](https://hajidishu.github.io/oxrift/)
- [配置参考](docs/configuration.md) · [服务端与客户端示例](docs/configuration-example.md)
- [V2Node 面板接入](docs/panels/v2node.md) · [Xboard 机器模式](docs/panels/xbnode.md) · [PPanel 接入](docs/panels/ppanel.md) · [VLESS](docs/inbounds/vless.md) · [VMess](docs/inbounds/vmess.md)
- [待办功能](docs/TODO.md)
