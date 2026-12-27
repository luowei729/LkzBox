# DEVTIPS — LkzBox 开发与踩坑记录

## 1. 跨 6 端持久化选型：为什么用纯 Dart 原子 JSON 替代原生 SQLite FFI（2026-12-27 12:52 北京时间）

- **背景**：LkzBox 需同时覆盖 Windows / macOS / Linux / Android / Android TV / HarmonyOS 7（纯血鸿蒙 OpenHarmony API 12+）。
- **踩坑预防**：`sqlite3_flutter_libs` / Drift FFI 在 HarmonyOS NEXT 往往缺少预编译 `.so` 导致构建或启动崩溃；改为 `AppStore` 纯 Dart 原子写盘（写 `.tmp` 后 `rename`），6 端零原生依赖、零崩溃，且与「明文备份 + 合并恢复」功能天然统一。

## 2. FlowTLS 节点在无特权平台的传输模式防呆（2026-12-27 12:52 北京时间）

- **约束**：仅 Windows（WinDivert）与 Linux（`CAP_NET_RAW` + nft）桌面端可运行 `tcptls` (FakeTCP)；macOS / Android / Android TV / HarmonyOS 默认无 raw socket 权限，应使用 `h3`（RFC 9001 Initial + SNI）或 `udp`（无 QUIC 特征纯加密 UDP）。
- **实现**：`PlatformCapabilities.supportsFlowTlsFakeTcp` 在节点编辑页给出明确提示，在点击连接前拦截并引导一键切换 `h3`/`udp`（服务端同端口默认三模共存，无缝切换）。

## 3. v2board 订阅 UA 联动（2026-12-27 12:52 北京时间）

- LkzBox 拉取远程订阅时携带 `User-Agent: LkzBox/2.0.0 (sing-box 1.14.4)`，并在 `/root/v2board/app/Http/Controllers/V1/Client/ClientController.php` 补齐 `lkzbox` 识别与 `version_compare` 修正，确保新版与旧版 v2board 均直接返回包含 `flowtls` + `hysteria` (Hy1) 的完整 sing-box 订阅。
