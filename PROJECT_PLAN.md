# PROJECT_PLAN — LkzBox 全平台客户端路线图

> 最后更新：2026-12-27 12:58 (北京时间)

## 已完成阶段

- [x] **M0 基线与五项目联动对齐**：归档 `legacy-aerobox-android` 分支；核对 `FlowTLS` / `v2board` / `V2bX` / `passwall-flowtls-patchpackage` 协议字段；补齐 `v2board` `lkzbox` UA 识别与版本比较修复。
- [x] **M1 Go 统一核心层 (`core-go`)**：基于 `/root/FlowTLS` 搭建 `libbox`、`cmd/lkzbox-core`、`capi`；开启 `with_flowtls` + `with_quic`（含 `hysteria` Hy1）；`flowtls` 三模与 `hysteria` Hy1 单测全绿，完成 Linux / Windows / macOS 交叉编译验证。
- [x] **M2 Flutter 共享业务与 UI 复刻**：完成 12 协议解析器（重点 `FlowTLS` 三模 + `Hysteria v1`）、配置生成器、自动更新（`luowei729/LkzBox`）、原子存储与备份恢复、1:1 复刻 AeroBox Material 3 深浅主题/主页/设置/订阅/节点编辑/日志/实时连接详情/节点延迟测速及 TV 焦点卡片。
- [x] **M3~M5 平台桥接与 CI/CD**：完成桌面 `DesktopCoreAdapter`、Android/TV `AndroidManifest.xml` (Leanback) + `LkzBoxVpnService` + `LkzBoxTileService` + `MainActivity`、HarmonyOS 7 `app.json5` / `module.json5` / `LkzBoxVpnExtension.ets` / `lkzbox_napi.cpp` / `CMakeLists.txt`、`scripts/build-core.sh` 与 `.github/workflows/release.yml`。

## 后续迭代计划

- [ ] 桌面端系统托盘（Windows/macOS/Linux）与提权守护服务（支持一键免弹窗启用 TUN / `tcptls`）
- [ ] Android 真机 `gomobile` 产出 `libbox.aar` 端到端联调与相机扫码导入
- [ ] HarmonyOS 7 OpenHarmony Flutter 引擎 + `hvigorw` 真机 `.hap` 打包联调
- [x] `v2.2.3` / `v2.2.4` Android 真机内核完整打包（`libgojni.so` 48MB + DEX 签名字节级校验通过 + Android 11+ SELinux netlink 绕过 + 前台通知 + 错误回传）
- [x] `v2.2.5` 修复 Android `Proxy.newProxyInstance` NPE 崩溃 + 原生日志实时回传 + Bettbox 单核批量测速引擎 + Windows 开关互斥回滚与 TUN/FlowTLS tcptls 路由排除
- [x] `v2.2.6` Android 14 模拟器实测根治 `no available network interface`（接入 `ConnectivityManager` 物理网卡信息）+ Android 主页实时流量与内存统计
