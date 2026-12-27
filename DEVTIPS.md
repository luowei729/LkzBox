# DEVTIPS — LkzBox 开发与踩坑记录

## 1. 跨 6 端持久化选型：为什么用纯 Dart 原子 JSON 替代原生 SQLite FFI（2026-12-27 12:52 北京时间）

- **背景**：LkzBox 需同时覆盖 Windows / macOS / Linux / Android / Android TV / HarmonyOS 7（纯血鸿蒙 OpenHarmony API 12+）。
- **踩坑预防**：`sqlite3_flutter_libs` / Drift FFI 在 HarmonyOS NEXT 往往缺少预编译 `.so` 导致构建或启动崩溃；改为 `AppStore` 纯 Dart 原子写盘（写 `.tmp` 后 `rename`），6 端零原生依赖、零崩溃，且与「明文备份 + 合并恢复」功能天然统一。

## 2. FlowTLS 节点在无特权平台的传输模式防呆（2026-12-27 12:52 北京时间）

- **约束**：仅 Windows（WinDivert）与 Linux（`CAP_NET_RAW` + nft）桌面端可运行 `tcptls` (FakeTCP)；macOS / Android / Android TV / HarmonyOS 默认无 raw socket 权限，应使用 `h3`（RFC 9001 Initial + SNI）或 `udp`（无 QUIC 特征纯加密 UDP）。
- **实现**：`PlatformCapabilities.supportsFlowTlsFakeTcp` 在节点编辑页给出明确提示，在点击连接前拦截并引导一键切换 `h3`/`udp`（服务端同端口默认三模共存，无缝切换）。

## 4. `sing-box 1.14` 移除旧版 DNS `address` 字段导致全部测速超时与代理不通（2026-12-27 13:50 北京时间）

- **根因**：`sing-box 1.14.0` 已彻底移除 `dns.servers[].address` 旧写法，传入旧写法会直接导致核心反序列化失败退出，表现为所有协议（Hy1/Hy2/FlowTLS）测速全部超时且连接不通。
- **修复**：`SingBoxConfigGenerator` 改为结构化 DNS server 对象（`type: "https"/"tls"/"udp"/"local"` + `server` + `server_port`）并设置 `route.default_domain_resolver = "direct-dns"`；同时 Android 端通过 `AndroidPlatformBridge` (`OpenTunFD` + `ProtectFD`) 将 `VpnService` 的 TUN fd 与 `protect(fd)` 注入 `sing-box`。

## 5. UI 配色规范：所有开关与卡片保持原 AeroBox 低调暗夜蓝灰（2026-12-27 13:50 北京时间）

- **规范**：界面上的所有开关（Switch）、卡片、边框与按钮不得使用高饱和度绿/黄/红等彩色高亮，统一沿用原项目低调蓝灰 Material 3 色板（`#111418` / `#1A1C20` / `#AEC6FF` / `#3E4759`）；4 色小飞机状态仅用于桌面任务栏托盘图标。

## 3. v2board 订阅 UA 联动（2026-12-27 12:52 北京时间）

- LkzBox 拉取远程订阅时携带 `User-Agent: LkzBox/2.0.0 (sing-box 1.14.4)`，并在 `/root/v2board/app/Http/Controllers/V1/Client/ClientController.php` 补齐 `lkzbox` 识别与 `version_compare` 修正，确保新版与旧版 v2board 均直接返回包含 `flowtls` + `hysteria` (Hy1) 的完整 sing-box 订阅。

## 2026-12-27 14:58 (北京时间) Android 11+ SELinux netlink 与 gomobile 实锤经验
- **gomobile bind 必须显式依赖 `github.com/sagernet/gomobile/bind`**：否则 CI 会报 `no Go package in github.com/sagernet/gomobile/bind`；且绝不能用 `|| echo WARN` 吞错，必须在 CI 中用 `unzip -l | grep "lib/arm64-v8a/libgojni.so"` 硬门禁保证真实 `.so` 被打入 APK（实测 `v2.2.3` arm64 APK 含 48MB `libgojni.so`）。
- **Android 11+ SELinux 禁止普通 App 访问 Linux netlink**：
  1. `androidPlatformWrapper` 必须让 `UsePlatformDefaultInterfaceMonitor()` 返回 `true` 并提供无 netlink 的 `DefaultInterfaceMonitor` 实现，否则 `sing-box` 的 `route/network.go` 会调 `tun.NewNetworkUpdateMonitor` 触发 `permission denied`；
  2. `UrlTest` 测速专用配置在 Android 上必须设置 `auto_detect_interface: false`（与原 AeroBox `ConfigGenerator.kt` 一致）；
  3. `LkzBoxVpnService` 必须按 Android 8~15 规范调用 `startForeground(..., FOREGROUND_SERVICE_TYPE_SPECIAL_USE)` 并通过 `CountDownLatch` 同步回传核心真实启动结果。

## 2026-12-27 15:18 (北京时间) Android Proxy NPE、Bettbox 单核测速与 Windows 开关/tcptls 实锤
- **Android `Proxy.newProxyInstance` 必须实现 `hashCode` / `equals` / `toString`**：`gomobile` 的 `go.Seq.incRef` 会对传入的 Java 接口代理对象调用 `hashCode()` / `equals()`，若 `InvocationHandler` 的 `else` 分支返回 `null`，JVM 拆箱为 `int`/`boolean` 会 100% 抛出 `NullPointerException` 导致 `startWithPlatform` 瞬间崩溃。
- **Windows TUN + FlowTLS `tcptls` (WinDivert) 路由排除**：`flowtls/socket_windows.go` 用临时 UDP 选路确定 `localIP`，开启 TUN 后必须把 FlowTLS 服务器 IP 写入 `tun-in.route_exclude_address` 才能确保选中物理网卡 IP；且 Windows WinDivert 目前仅支持 IPv4（IPv6 `tcptls` 会报 `仅支持 Linux + IPv4`）。
- **单核并发批量测速（借鉴 Bettbox）**：单次启动 1 个 `sing-box` 实例承载全部待测节点并发池 + `tcptls` 串行锁 + HTTP 200~399 校验 + 失败自动重试 1 次，彻底告别每节点起独立进程导致的防火墙锁争抢与假超时。

## 2026-12-27 15:26 (北京时间) Android 14 模拟器实测：sing-box 1.14 `no available network interface` 根因
- 在本机 Android 14 `x86_64` KVM 模拟器（`/opt/android-sdk`，AVD `lkzbox_api34`）中安装 `v2.2.4` 实测，通过 `adb forward tcp:19091 tcp:19090` 拉取 Clash API `/logs?level=debug` 实锤定位：`UsePlatformNetworkInterfaces() == true` 且 `NetworkInterfaces()` 返回 `nil` 时，`sing-box 1.14` 的 `common/dialer/default_parallel_interface.go` 会直接报错 `no available network interface` 导致所有代理连接秒返 502。
- 必须由 Kotlin `ConnectivityManager` 枚举非 `TRANSPORT_VPN` 的活跃物理网络，将 `name|index|mtu|isWifi` 返回给 `DefaultInterface()` 与 `NetworkInterfaces()`。
