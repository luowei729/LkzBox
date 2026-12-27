# CHANGELOG — LkzBox

## 2026-12-27 12:58 (北京时间) — 2.0.0（阶段 M3~M5 深化）

### 新增能力与原生配置补全

- **Android / Android TV 原生层**：
  - 新增 `android/app/src/main/AndroidManifest.xml`，完整声明 `BIND_VPN_SERVICE`、Android TV `android.software.leanback`（`required="false"`，手机与电视共用 APK）与 `LEANBACK_LAUNCHER`；
  - 新增 `LkzBoxTileService.kt`（下拉通知栏快捷磁贴）；
  - `scripts/build-core.sh` 新增 `android-aar`（`gomobile bind`）目标。
- **HarmonyOS 7 原生清单**：
  - 新增 `ohos/AppScope/app.json5`、`ohos/entry/src/main/module.json5`（注册 `LkzBoxVpnExtension`）与 `ohos/entry/src/main/cpp/CMakeLists.txt`（编译 `liblkzbox_napi.so`）。
- **实时连接监控与节点延迟测速**：
  - 新增 `ConnectionsScreen`（实时连接列表、规则命中与搜索过滤，点击主页「内存占用」卡片进入）；
  - 新增跨 6 端通用 TCP 握手延迟测速（并发度 6、3s 超时），主页节点选择弹窗与分组节点页均支持一键测速与延迟徽标显示。

## 2026-12-27 12:52 (北京时间) — 2.0.0

### 架构重构：全新 Flutter + Go (`FlowTLS sing-box`) 全平台客户端首版落地

- **仓库归档**：原纯 Android 原生源码（AeroBoxForAndroid）完整归档至 `legacy-aerobox-android` 分支，保留完整历史。
- **Go 统一核心层（`core-go/`）**：
  - 直接复用 `/root/FlowTLS/sing-box`（`1.14.4-rev.53`）与 `/root/FlowTLS/flowtls`，开启 `with_flowtls,with_quic,with_gvisor,with_utls,with_clash_api,with_dhcp`；
  - 统一注册 **`flowtls`**（`tcptls`/`h3`/`udp` 三模）与新增的 **`hysteria` (Hy1)** 协议；
  - 提供桌面 CLI 核心 `cmd/lkzbox-core`、移动端统一封装 `libbox` 及 HarmonyOS 7 C-ABI `capi`（`liblkzbox.so`），单测全部通过。
- **Flutter 共享业务与 UI 层（`lib/`）**：
  - 1:1 复刻 AeroBox Material 3 深浅蓝灰配色与操作逻辑（顶部大圆飞机连接按钮、Bento 节点/流量/网络检测/内存卡、规则/全局/直连三段胶囊、分组设置页）；
  - 自适应手机底部 2 Tab、桌面/横屏侧边 `NavigationRail` 以及 Android TV 遥控器 D-Pad 焦点卡片（`FocusableCard`）；
  - 全链路新增 `FlowTLS` 三模与 `Hysteria v1 (hy1)` 的 URI / Clash YAML / sing-box JSON 解析、配置生成与节点编辑表单；
  - 新增自动检测更新服务（`UpdateService`），指向 `luowei729/LkzBox` GitHub Releases，按 6 端自动匹配 `LkzBox` 安装包并支持 SHA256 校验。
- **多端原生桥接与 CI/CD**：
  - 新增 Android / Android TV `LkzBoxVpnService.kt` + `MainActivity.kt`（`MethodChannel("com.lkzbox/core")`）；
  - 新增 HarmonyOS 7 `LkzBoxVpnExtension.ets` + `lkzbox_napi.cpp`；
  - 新增 `scripts/build-core.sh` 与 `.github/workflows/release.yml` 全平台发布工作流。
- **依赖项目组联动**：
  - 同步更新 `/root/v2board/app/Http/Controllers/V1/Client/ClientController.php`，新增 `lkzbox` UA 识别（直出新版 `Singbox` 订阅）并修复 `sing-box` 版本比较逻辑。
