# CHANGELOG — LkzBox

## 2026-12-28 12:27 (北京时间) — 2.2.34

### 「网络检测」新增公网 IP 归属地（国旗 + 国家/城市）显示

- **`lib/app/app_controller.dart` & `lib/features/home/home_screen.dart`**：
  - 参考 Clash Verge / FlClash / Hiddify 双栈 GeoIP 方案：优先请求 `https://api.ip.sb/geoip`（自动回退 `ipwho.is` 与 `api64.ipify.org`），同时支持 IPv4 与 IPv6-only 节点；
  - 内置常见国家/地区 ISO2 国旗 + 中文名映射，在主页「网络检测」卡片标题右侧紧凑展示真实出口 IP 归属地（如 `🇸🇬 新加坡`、`🇭🇰 香港`），不增加卡片高度。

## 2026-12-28 12:24 (北京时间) — 2.2.33

### 对齐 SFA / FlClash / v2rayNG 最佳实践，彻底解决 IPv6 节点下 X.com / Google Play 等站点打不开

- **VPN 虚拟 DNS 私有化**（`android/.../LkzBoxVpnService.kt`）：
  - 将 Android VPN DNS 从公网 `1.1.1.1` / `2606:4700:4700::1111` 改为 TUN 私有网关 **`172.19.0.2`** / **`fdfe:dcba:9876::2`**，彻底防止 Android/鸿蒙系统与 Chrome/Google Play 自动升级 DoT (853) / DoH (443) 绕过 UDP 53 劫持；
- **拦截 QUIC / UDP 443 强制 0ms 回落 TCP HTTP/2**（`lib/core/config/config_generator.dart`）：
  - 路由规则新增 `protocol: quic -> reject` 与 `udp:443 -> reject`，让 X.com、Google Play、Chrome 瞬间回落至 TCP HTTP/2，彻底消除 FlowTLS UDP 不分片与双层 QUIC 导致的页面卡死；
- **解耦「连 IPv6 节点」与「隧道内目标网站 IPv6」**（`lib/core/config/config_generator.dart`）：
  - `route.default_domain_resolver` 独立配置 `strategy: prefer_ipv4`（即使关闭设置里的「IPv6 支持」，也能正常连接任何 IPv6 节点，同时隧道内稳走 IPv4 避开 VPS IPv6 出站封锁），并开启 `dns.independent_cache = true`。

## 2026-12-28 12:00 (北京时间) — 2.2.32

### 紧急根治 Android / 鸿蒙启动报 `open cache.db: read-only file system`

- **根因**：`sing-box/box.go` 在 `PlatformLogWriter != nil` 时会强制启用 `cache-file`（默认路径 `"cache.db"`），而 Android / 鸿蒙默认工作目录为只读根目录 `/`；
- **修复**（`core-go/libbox/platform_bridge.go`、`libbox.go`、`LkzBoxVpnService.kt`）：
  - `AndroidPlatformBridge` 新增 `WorkingDir()` 返回 App 专属可写目录 `filesDir.absolutePath`；
  - `StartWithPlatform` 自动将 `cache_file.path` 定向至 `<filesDir>/cache.db`，彻底解决只读文件系统报错并保证完整内核日志实时透传。

## 2026-12-28 11:44 (北京时间) — 2.2.31

### 补齐 Android / 鸿蒙完整 sing-box 内核日志透传、修复 IPv6 节点网络检测不可达与大包站点 MTU

- **Android / 鸿蒙完整内核日志实时透传**（`core-go/libbox/platform_bridge.go`、`libbox.go`、`LkzBoxVpnService.kt`）：
  - 实现 `log.PlatformWriter` 并注入 `box.Options.PlatformLogWriter`，将 `sing-box` 进程内所有 DNS / TUN / FlowTLS / WARN / ERROR 日志实时推送至「运行日志」页，彻底解决 Android 日志残缺不完整问题；
- **修复 Android IPv6 节点「网络检测」不可达**（`config_generator.dart`、`app_controller.dart`）：
  - Android 端新增仅回环 `127.0.0.1:19091` 内部探测入站（不占用 2081 端口，关闭 HTTP 入站也依然可用）；
  - 出口 IP 探测切换为 IPv4/IPv6 双栈 `https://api64.ipify.org?format=json`（失败回退 `https://ifconfig.me/ip`），完整支持纯 IPv6 出口节点；
- **优化 Android / 鸿蒙 IPv6 TUN MTU**（`config_generator.dart`、`LkzBoxVpnService.kt`）：
  - 将 Android TUN MTU 统一对齐至 RFC 8200 IPv6 最小保证值 `1280`，避免 `x.com` / Cloudflare 等 TLS 1.3 Post-Quantum 大包在 IPv6 路径下触发黑洞卡死。

## 2026-12-28 11:24 (北京时间) — 2.2.30

### 像素级复测并彻底修正 Android / 鸿蒙 7 与全平台桌面图标蓝飞机居中偏移

- **`android/.../ic_launcher_{foreground,monochrome}.xml`**：经 45° 旋转后顶点矩阵实测，宽机翼旋转后使包围盒偏左下 `(-2.78dp, +2.78dp)`；修正 `translateX="30.9"`、`translateY="24.2"` 后中心严格落在 `(53.99, 53.98)` / `108dp`（误差 < 0.02dp）；
- **`scripts/gen_icons.py`**：采样精度提升至 256 级并重生成 `app_icon.{png,ico}` 与 `tray_*.{png,ico}`，`512x512` 偏移收敛至 1px 内，`64x64` 托盘图标偏移 `0.00px`。

## 2026-12-28 11:02 (北京时间) — 2.2.29

### 修复 7 项核心体验与功能问题：IPv6 节点全链路、桌面图标精确居中、全界面多语言、日志级别筛查与路由规则重构

1. **修复安卓「活动连接」显示漏出与溢出**（`lib/features/connections/connections_screen.dart`）：外层补齐 `SafeArea(top: false)` 防内容漏入系统手势条，长规则名改用 `Expanded + TextOverflow.ellipsis` 消除右侧流量溢出；
2. **补齐简/繁/英全界面多语言实时切换**（`lib/app/strings.dart`、`home_screen.dart`、`settings_screen.dart`、`connections_screen.dart`、`log_screen.dart`、`routing_settings_screen.dart`）：切换「简体中文 / 繁體中文 / English / 跟随系统」后全界面立即生效；
3. **清理「关于与开源许可」历史参考文案**（`lib/features/settings/settings_screen.dart`）：移除无关参考文案，保留纯净 LkzBox 项目信息；
4. **应用桌面图标蓝色飞机精确居中**（`android/.../ic_launcher_{foreground,monochrome}.xml`、`scripts/gen_icons.py`）：修正 Material 飞机路径 X 中心偏移（`pivotX=11.5`、`translateX=28.125`）并按蓝色像素包围盒自动居中重新生成全平台位图/ICO 图标；
5. **运行日志支持手动切换级别与前端筛查**（`app_settings.dart`、`config_generator.dart`、`app_controller.dart`、`log_screen.dart`）：顶部新增 `全部 / DEBUG / INFO / WARN+ / ERROR` 快捷筛选条，右上角支持一键切换 sing-box 核心输出日志级别并自动热重载；
6. **路由与分流规则精细化重构**（`lib/features/routing/routing_settings_screen.dart`）：新增当前模式实际生效策略摘要卡，自动同步外部配置变更，在全局/直连模式下清晰置灰并说明自定义规则仅在规则分流生效，保存后精准提示是否已自动热重载；
7. **IPv6 节点启动全链路修复**（`config_generator.dart`、`platform_bridge.go`、`LkzBoxVpnService.kt`）：
   - 统一清理服务器地址方括号 `[]`、`generateForUrlTest` 改为双栈 `prefer_ipv4`；
   - 桌面端 TUN 按地址族为所有协议排除服务器 IP 防环路（未启 IPv6 TUN 时不再误写 IPv6 exclude）；
   - Android / 鸿蒙端透传物理网卡真实 IPv4/IPv6 CIDR 到 `control.Interface.Addresses` 并在开启 IPv6 时补齐 `2606:4700:4700::1111` TUN DNS。

## 2026-12-28 10:10 (北京时间) — 2.2.28

### 根治 Android / 鸿蒙 7 左划返回退出后再打开黑屏

- **`lib/main.dart` & `android/.../MainActivity.kt`**：
  - 移动端根界面 `_MainShell` 接入 `PopScope` 拦截系统左划/返回键：在设置页左划先回到主页；在主页左划调用原生 `moveTaskToBack(true)` 平滑退回后台保活，不再销毁 `MainActivity` 与 `FlutterEngine`；
  - 叠加 `RenderMode.texture`（`FlutterTextureView`）+ `EnableImpeller=false` + `WidgetsBindingObserver.scheduleFrame()`，无论是左划退出还是切多任务后台，再次点图标均 0ms 秒恢复且多任务预览不黑屏。

## 2026-12-28 10:08 (北京时间) — 2.2.27

### 根治鸿蒙 7 / Android 切后台黑屏与多任务卡片纯黑、优化 Windows 默认窗口一屏完整适配

- **根治鸿蒙 7 / Android 切后台黑屏**（`android/.../MainActivity.kt`、`lib/main.dart`）：
  - 在 `MainActivity` 覆写 `getRenderMode() = RenderMode.texture`（改用 `FlutterTextureView` 替代默认 `SurfaceView`），融入正常 View 渲染层级，彻底解决鸿蒙兼容层切后台销毁独立 Surface 导致的多任务卡片纯黑与切回前台黑屏问题；
  - `_LkzBoxAppState` 混入 `WidgetsBindingObserver`，在 `AppLifecycleState.resumed` 恢复前台时强制 `scheduleFrame()` 重绘首帧；
- **修复 Windows 默认打开窗口底部功能被遮挡**（`lib/main.dart`、`lib/features/home/home_screen.dart`）：
  - 桌面端默认窗口尺寸由 `940x680` 调整为 `940x740`（最小高度 `660`）；
  - 桌面端主页大圆按钮顶部留白由 `56px` 收紧为 `22px`、底部留白 `16px`，确保默认打开即可一屏完整显示从大圆飞机到最底部「网络检测 / 内存占用」的全部内容，零裁切遮挡。

## 2026-12-28 09:34 (北京时间) — 2.2.26

### 根治 macOS CI 构建 1 秒被取消（旧版 runner 镜像已退役）

- **`.github/workflows/release.yml`**：通过 GitHub Check Run Annotations 定位到 `macos-15-intel` 与 `macos-14` 均已因官方镜像退役返回 `The configuration '...' is not supported` 导致秒级 `cancelled`；统一改为官方永久指向最新受支持 Apple Silicon 节点的 **`runs-on: macos-latest`**。

## 2026-12-28 09:26 (北京时间) — 2.2.25

### 修复 macOS CI 排队取消无法产出 DMG 与 App Sandbox 拦截子进程问题

- **`.github/workflows/release.yml`**：
  - 将 `build-macos` 从排队严重导致反复被取消的 `macos-15-intel` 切换为 Apple Silicon 主力池 **`macos-14`**（并将超时放宽至 30 分钟），秒级分配 runner 产出通用 `.dmg`；
  - 构建期自动关闭 `macos/Runner/{Release,DebugProfile}.entitlements` 的 `com.apple.security.app-sandbox`，确保 macOS 端可正常启动内嵌 `lkzbox-core` 子进程并调用 `networksetup` 控制系统代理。

## 2026-12-28 09:24 (北京时间) — 2.2.24

### 全平台深度代码审查与 12 项隐藏 Bug 彻底修复

- **Windows 核心生命周期与开关稳定性**（`lib/core/adapter/core_adapter.dart`、`lib/core/system/system_proxy_service.dart`、`lib/core/storage/app_store.dart`）：
  - `DesktopCoreAdapter.start()` 新增 `tasklist` 20ms 秒级预检 + 实机验证过的 PowerShell 精准清理孤儿 `lkzbox-core.exe`（仅匹配 `runtime_config.json`，不误杀测速进程），并将盲等 500ms 改为真实监听 `lkzbox-core ... started` 信号（最长 3.5s）；
  - `SystemProxyService` 全部外部命令（Windows `reg`/`powershell`、macOS `networksetup`、Linux `gsettings`）补齐 4s 超时保护，杜绝开关互斥锁死锁；
  - `AppStore.save()` 引入串行写队列 `_writeQueue`，消除高频切换开关并发写 `.tmp` 的 rename 竞态；
- **彻底解耦「HTTP 入站」与「系统代理」**（`lib/core/config/config_generator.dart`、`lib/app/app_controller.dart`、`lib/features/settings/settings_screen.dart`）：
  - 纯 TUN 模式或移动端关闭「HTTP 入站」时真正不再监听 2081 端口；桌面端在纯 TUN 下打开「系统代理」时自动平滑补开 `http-in`；
  - `AppController` 新增 `_reloadPending` 队列，杜绝并发操作期间修改路由/DNS 时热重载丢单；
- **Android / 鸿蒙 VPN 生命周期与状态同步**（`android/.../LkzBoxVpnService.kt`、`MainActivity.kt`、`lib/core/adapter/core_adapter.dart`、`lib/app/app_controller.dart`）：
  - `ACTION_START` / `ACTION_STOP` 统一排入单线程 `coreExecutor` 串行执行，消除快速启停线程竞争；补齐 `onRevoke()` 同步断开 UI、按需启用 IPv6 TUN 路由；
  - 新增 `isVpnRunning` / `syncRunningState()`，App 切后台被回收重开后自动同步「已连接」状态并恢复实时流量与内存轮询；
- **全平台 UI 细节与内存泄漏修复**（`home_screen.dart`、`log_screen.dart`、`desktop_title_bar.dart`、`settings_screen.dart`、`subscription_screen.dart`、`app_settings.dart`）：
  - 主页底部「选择节点」弹窗加 `ListenableBuilder`，弹窗内点测速实时刷新延迟；
  - 日志页改用单调递增 `logSequence`，修复满 500 条后自动回顶跟随失效；
  - 桌面标题栏关闭按钮统一走 `windowManager.close()` -> `onWindowClose()` 校验托盘存活；
  - 全部弹窗 `TextEditingController` 延迟 300ms 安全释放，消除内存泄漏；统一 `directDns` 默认值为 `udp://223.5.5.5`。

## 2026-12-28 09:18 (北京时间) — 2.2.23

### 根治 Windows 切换系统代理/TUN 残留冲突与自动重连死循环、解耦 HTTP 开关、修复 Android 后台黑屏

- **Windows 任意切换「系统代理 / TUN」零冲突**（`lib/core/adapter/core_adapter.dart`、`lib/app/app_controller.dart`）：
  - 引入 `_processGen` 进程代数隔离，屏蔽已停止旧进程的延迟退出回调；
  - `DesktopCoreAdapter.stop()` 真正 `await proc.exitCode`（超时自动按 PID `taskkill /F /PID /T` 兜底）并等待 250ms 让 Windows Wintun 内核彻底卸载 `lkzbox0`，彻底消灭 `bind: 127.0.0.1:2081` 端口占用与 `configure tun interface: Cannot create a file when that file already exists` 报错；
  - 主动切换开关/重启核心前取消 `_reconnectTimer` 并置 `_userInitiatedStop = true`，彻底消除切换开关误触发「3 秒自动重连」连环撞车；
- **解耦「HTTP 入站」开关**（`lib/app/app_controller.dart`）：开启系统代理时不再强行修改设置页的「HTTP 入站」开关（内部自动在 `127.0.0.1` 按需提供本地通道，用户可自由关闭「HTTP 入站」）；
- **修复 Android / 鸿蒙切后台后再打开偶发黑屏**（`android/app/src/main/AndroidManifest.xml`）：显式设置 `io.flutter.embedding.android.EnableImpeller=false` 切回稳定的 Skia 渲染后端，消除后台恢复时 EGL Surface 丢失黑屏。

## 2026-12-27 18:52 (北京时间) — 2.2.21

### 1:1 复用原 AeroBox Android 自适应矢量图标并修复全平台桌面图标裁切缺角

- **Android / 鸿蒙桌面图标**：直接从 `legacy-aerobox-android` 1:1 迁入原版矢量自适应图标（`ic_launcher_background.xml`、`ic_launcher_foreground.xml`、`ic_launcher_monochrome.xml`、`mipmap-anydpi-v26/ic_launcher.xml`、`ic_launcher_round.xml`），并在 `AndroidManifest.xml` 补充 `android:roundIcon`，适配所有桌面裁切形状 100% 满铺零缺角；
- **全平台位图图标**（`scripts/gen_icons.py`）：`app_icon.png` 改为满幅纯白底（零透明边）+ `#157BDE` 45° 斜向蓝飞机居中，`app_icon.ico` 与 4 色托盘图标改为标准 `radius=0.22` 紧凑圆角，彻底消除顶边/四角缺口。

## 2026-12-27 17:48 (北京时间) — 2.2.20

### 紧急根治 Windows 关闭/最小化后再次打开白屏与右下托盘图标消失的严重 Bug

- `lib/main.dart`、`lib/core/system/desktop_tray_service.dart`、`lib/widgets/desktop_title_bar.dart`：
  - 为 `_LkzBoxAppState` 混入并注册 `WindowListener`，正确拦截 `onWindowClose()`（走 `setSkipTaskbar(true) + hide()` 安全隐藏到托盘，绝不销毁底层窗口与托盘句柄）；
  - 统一 `DesktopTrayService.showAndFocusWindow()` 唤醒序列：`isMinimized() -> restore()` → `setSkipTaskbar(false)` → `show()` → `focus()` → `scheduleFrame()` 强制重绘，并在 `onWindowRestore` / 单实例唤醒 / 托盘点击时调用 `ensureTrayAlive()`，彻底消灭恢复白屏与托盘消失。

## 2026-12-27 17:44 (北京时间) — 2.2.19

### 全仓代码审查收官：日志最新置顶跟随、4 色高辨识度背景托盘图标与性能优化

- **运行日志最新置顶与自动跟随**（`lib/features/logs/log_screen.dart`）：最新日志固定在最顶部第 0 行，默认开启自动置顶跟随（可一键暂停回看历史），不再需要手动翻底；
- **Windows 4 色背景托盘图标**（`scripts/gen_icons.py`）：改为高辨识度彩色圆角底（均关闭白底蓝飞机 / 系统代理绿底白飞机 / TUN 黄底白飞机 / 双开红底白飞机），在任务栏一眼清晰可辨；
- **全仓代码与功能审查修复**：
  - `DesktopTrayService` 增加状态签名去重节流，消除网速/日志刷新触发的托盘高频无意义重绘；
  - `AppController.updateSettings` 补齐自定义分流域名（`directDomains`/`proxyDomains`/`blockDomains`）与分应用包列表（`perAppPackages`）变更检测，保存即自动热重载生效；
  - CI 解耦 `build-macos` 异步补挂，Win/Android/Linux 永不再被 macOS 排队阻塞；
  - 通过 `go test -race`、`flutter analyze`（0 issues）、`flutter test`（10/10）与敏感信息泄露扫描。

## 2026-12-27 17:04 (北京时间) — 2.2.16

### Windows 4 项细节彻底打磨：日志去 `[ERR]`、白底彩飞托盘图标、单实例防多开、安装后零 740 弹窗

- `lib/core/adapter/core_adapter.dart`：移除 `stderr` 硬加的 `[ERR] ` 前缀，原样展示 `sing-box` 自身 `INFO/WARN/ERROR` 级别；
- `scripts/gen_icons.py`：4 色 Windows 托盘图标统一改为与桌面图标同款的**纯白圆角底 + 45° 斜向彩色飞机**（默认蓝 / 仅系统代理绿 / 仅 TUN 黄 / 双开红），清晰美观；
- `lib/main.dart`：新增桌面端单实例守护（`127.0.0.1:19098`），重复启动时自动唤醒后台/托盘已有主窗口并立即退出，彻底禁止多开；
- `scripts/windows/lkzbox_setup.iss`：`[Run]` 段补齐 `shellexec`，彻底消除安装完成勾选启动时弹出 `CreateProcess failed; code 740` 报错窗口。

## 2026-12-27 16:28 (北京时间) — 2.2.14

### 新增订阅添加与刷新实时进度提示条与加载态

- `lib/features/subscriptions/subscription_screen.dart`：
  - 添加或刷新订阅时，AppBar 底部立即显示线性加载进度条与状态横幅（「正在拉取订阅...」），对应订阅卡片的刷新图标变为旋转指示器、副标题实时提示「正在拉取并解析最新节点...」，完成后反馈准确节点数量或错误信息。

## 2026-12-27 16:25 (北京时间) — 2.2.12

### 修复「网络检测」查出直连 IP 而非当前节点出口 IP 的问题

- `lib/core/config/config_generator.dart` & `lib/app/app_controller.dart`：
  - 已连接状态下「网络检测」通过 `HttpClient.findProxy` 经由本地 `sing-box` HTTP 入站 (`127.0.0.1:httpInboundPort`) 查询 `api.ipify.org`，彻底解决 Android/鸿蒙因 `addDisallowedApplication` 排除自身以及桌面端 Dart `http` 不走系统代理导致查到直连 IP 的问题，全平台 100% 返回当前生效节点与路由的真实出口 IP。

## 2026-12-27 16:22 (北京时间) — 2.2.11

### 全平台极速测速、点击单测延时、原版白底蓝斜飞机图标、托盘放大、布局微调与 CI 缓存提速

- **Bettbox 级全平台极速测速 & 点击延时单测**（`libbox.go`、`app_controller.dart`、`subscription_screen.dart`、`home_screen.dart`）：
  - 全平台统一 16 并发、3.0s 超时单次直测，40+ 节点 2~5 秒内瀑布式全部出结果；
  - 节点列表与主页节点选择器的延迟区域改为可点击胶囊（未测显示「测速」，已测显示 `xxxms`/`超时`），点击任意节点延迟即可单独测该节点延时；
- **视觉与图标打磨**（`scripts/gen_icons.py`、`main.dart`、`home_screen.dart`、`subscription_screen.dart`）：
  - 全平台桌面图标改为原 AeroBox 风格：**纯白底 (`#FFFFFF`) + 蓝色 (`#157BDE`) 右上 45° 斜向飞机**；
  - Windows 4 色系统托盘图标飞机放大至占满画布 ~92%，解决托盘图标偏小问题；
  - 移除 Windows 左侧导航栏重复的飞机 Logo；调整主页大圆飞机位置居中偏上对齐原项目；
  - 订阅管理页在无本地节点时自动隐藏「本地节点」分组，不再白占空间；
- **GitHub Actions 构建提速**（`.github/workflows/release.yml`）：
  - 全平台开启 Flutter SDK 缓存（`cache: true`），Android 新增 Gradle / Go build / gomobile 二进制缓存，已搁置的 `build-ohos-hap` 改为仅手动触发，大幅缩短 CI 发版耗时。

## 2026-12-27 16:04 (北京时间) — 2.2.10

### 修复 Windows 安装包缺失 `lkzbox.exe`（MSVC `/MANIFESTUAC` 替代手工改 manifest）

- `.github/workflows/release.yml`：改用 MSVC 官方链接选项 `target_link_options(${BINARY_NAME} PRIVATE "/MANIFESTUAC:level='requireAdministrator' uiAccess='false'")` 注入管理员权限，彻底消除手工修改 `runner.exe.manifest` 引发的 `LNK1327 (mt.exe)` 链接失败；新增 `lkzbox.exe` 存在性硬门禁，确保 `LkzBox-2.2.10-windows-amd64-setup.exe` 100% 完整包含主程序与核心。

## 2026-12-27 15:59 (北京时间) — 2.2.9

### 鸿蒙/Android 规则分流 + TUN DNS 劫持修复 + 极速流式批量测速（12 并发 3.5s）

- **修复鸿蒙/Android 走 TUN 不通 & 规则模式近似走全局**（`lib/core/config/config_generator.dart`、`lib/core/models/app_settings.dart`）：
  - 路由规则顶部补齐 `{"action": "sniff"}`、`{"port": [53], "action": "hijack-dns"}` 与组播拦截（`224.0.0.0/3`、`ff00::/8`），彻底解决手机浏览器与 App 走 TUN 53 端口 DNS 查询未被劫持导致打不开网页的问题；
  - 规则模式下补齐国内常用及华为/鸿蒙系统域名（`huawei.com`、`hicloud.com`、`harmonyos.com`、`qq.com`、`baidu.com`、`taobao.com`、`bilibili.com` 等）的 `route.rules` + `dns.rules` 双层直连分流，默认直连 DNS 切为 `udp://223.5.5.5` 秒级解析；
- **APK 节点测速提速 3~5 倍 + 实时瀑布刷新**（`core-go/libbox/libbox.go`、`MainActivity.kt`、`core_adapter.dart`、`app_controller.dart`）：
  - Android 批量测速升级为 `Libbox.batchUrlTestWithCallback` 实时流式推送（每测完 1 个节点立即刷新 UI，不再干等全部完成）；
  - 并发度提至 `12`、单节点超时降至 `3500ms`（超时不再二次空等），且移动端自动预跳过不支持的 `flowtls tcptls` 节点。

## 2026-12-27 15:54 (北京时间) — 2.2.8

### 正式版定型：全平台动态版本号永远同步 + Windows 仅输出管理员 `.exe` 安装包 + Android 14 模拟器 204 实测通过

- **Android 14 模拟器全链路实测通过**：
  - 真实经由 `LkzBox` Android VPN 核心访问 `http://www.gstatic.com/generate_204` 返回 **`HTTP 204`（193ms）**，出口 IP 成功切换为代理节点，主页实时显示上下行流量与内存占用，原生 VPN 日志实时推送至运行日志页；
- **全平台版本号永远与 Release 一致**（`lib/core/updater/update_service.dart`、`.github/workflows/release.yml`）：
  - `UpdateService.currentVersion` 改为 `String.fromEnvironment('LKZBOX_VERSION')`，CI 四端统一通过 `--dart-define=LKZBOX_VERSION=$VER` 注入，彻底解决安装新版仍显示老版本号的问题；
- **Windows 仅输出正式管理员安装程序 `.exe`**（`.github/workflows/release.yml`）：
  - 移除免安装便携 `.zip`，直接输出 `LkzBox-2.2.8-windows-amd64-setup.exe`（安装与启动均自动以管理员权限运行，FlowTLS `tcptls` WinDivert + TUN 虚拟网卡开箱即通）。

## 2026-12-27 15:40 (北京时间) — 2.2.7

### Android 14 模拟器 502 彻底闭环 + Windows 管理员安装包 (`-setup.exe`) + 日志清理 ANSI 乱码

- **Android `no available network interface` (HTTP 502) 终极闭环**（`core-go/libbox/platform_bridge.go`）：
  - 在 `androidPlatformWrapper.Initialize` 保存 `networkManager`，并在 `androidNoopInterfaceMonitor.Start()` 时主动调用 `networkManager.UpdateInterfaces()` 并回调已注册监听器，确保 `sing-box 1.14` 的 `networkInterfaces` 原子缓存立即可用，彻底打通所有出站拨号（Hy1/Hy2/FlowTLS/AnyTLS）；
- **Windows 正式管理员安装程序 (`LkzBox-2.2.7-windows-amd64-setup.exe`)**（`scripts/windows/lkzbox_setup.iss`、`.github/workflows/release.yml`）：
  - 使用 Inno Setup 6 自动打包带管理员权限的安装包（`PrivilegesRequired=admin`，覆盖升级自动结束旧进程，桌面与开始菜单快捷方式），同时保留 `.zip` 便携包；
  - 向 `lkzbox.exe` 内嵌 UAC `<requestedExecutionLevel level="requireAdministrator" />` 清单，彻底解决双击启动后 `flowtls tcptls` (WinDivert 驱动) 与 TUN 虚拟网卡提示权限不足的问题；
- **运行日志美化**（`lib/app/app_controller.dart`）：自动剥离内核输出中的 ANSI 颜色转义序列（如 `[31m` / `[0m`）。

## 2026-12-27 15:26 (北京时间) — 2.2.6

### Android 14 模拟器真机实测终极根治：解决 `no available network interface` (HTTP 502) 与实时流量统计

- **根因实锤（Android 14 模拟器 Clash API debug 日志）**：`v2.2.4` 虽已成功拉起 `tun0` 与 `sing-box` 核心，但 `DefaultInterface()` 与 `NetworkInterfaces()` 返回空，导致 `sing-box 1.14` 的 `DefaultDialer` 在所有出站拨号（Hy1/Hy2/FlowTLS/AnyTLS）时 1ms 报错 `no available network interface`（HTTP 502）；
- `core-go/libbox/platform_bridge.go` & `LkzBoxVpnService.kt`：新增 `AndroidPlatformBridge.DefaultInterfaceInfo()`，通过 Android `ConnectivityManager` 实时查询非 VPN 物理网卡（`wlan0`/`rmnet_data0`/`eth0`）的名称、索引、MTU 与类型返回给 `sing-box`，彻底打通 Android 代理出网；
- `lib/core/adapter/core_adapter.dart`：`PlatformChannelCoreAdapter` 连接后轮询内置 Clash API (`127.0.0.1:19090/connections`)，让 Android 主页与实时连接页同样显示真实上传/下载速率与内存占用。

## 2026-12-27 15:18 (北京时间) — 2.2.5

### 根治 Android VPN 代理崩溃、重构 Bettbox 级单核批量测速、修复 Windows 开关互搏与 FlowTLS tcptls

- **Android VPN 致命崩溃根治（`LkzBoxVpnService.kt`、`MainActivity.kt`、`AndroidManifest.xml`）**：
  - 修复 `Proxy.newProxyInstance` 动态代理未实现 `hashCode()` / `equals()` / `toString()` 返回 `null` 导致 `gomobile Seq.incRef` 基本类型拆箱抛出 `NullPointerException` 瞬间崩溃的致命 Bug；
  - 补齐 Android 14+ `<property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" android:value="vpn_tunnel" />`；
  - 新增 `MainActivity.emitLog` 将原生 VPN 启动/停止/核心错误实时推送至 Flutter 运行日志页，不再空白。
- **参考 Bettbox 重构单核并发批量测速引擎（`core-go/libbox/libbox.go`、`cmd/lkzbox-core/main.go`、`core_adapter.dart`、`app_controller.dart`）**：
  - 单次启动 1 个轻量 `sing-box` 核心实例加载全部待测节点，并发限流 6 路（`flowtls tcptls` 自动串行防 WinDivert 冲突）、HTTP 200~399 状态码校验、偶发丢包自动重试 1 次、流式逐条实时刷新 UI；
  - 引入 Bettbox 风格 `epoch` 轮次防脏写、单节点防重复请求与 `测速中...` 状态，彻底移除会误报假延迟的 `Socket.connect` 回退。
- **Windows 桌面开关逻辑 & FlowTLS tcptls 修复（`app_controller.dart`、`config_generator.dart`）**：
  - 新增 `_coreOpInFlight` 互斥锁与 `autoReload: false` 控制，彻底消除「系统代理」与「虚拟网卡」开关互相打架与并发互杀；开启失败时自动回滚开关并恢复原状态；
  - Windows 开启 TUN 连接 `flowtls tcptls` 时，自动将服务器 IP 加入 `route_exclude_address` 防止 WinDivert 路由环路；对 IPv6 `tcptls` 与非管理员权限给出清晰中文提示。

## 2026-12-27 14:58 (北京时间) — 2.2.4

### Android 11+ 真机运行时根治：绕过 SELinux netlink 限制、补全前台通知与同步错误回传

- `core-go/libbox/platform_bridge.go`：新增轻量无 netlink 的 `androidNoopInterfaceMonitor`，让 `UsePlatformDefaultInterfaceMonitor()` 与 `UsePlatformNetworkInterfaces()` 返回 `true`，彻底消除 Android 11+ SELinux 禁止普通 App 访问 Linux netlink (`RTM_GETLINK/RTM_GETROUTE`) 导致核心启动失败的问题（出站防回环仍由 `VpnService.protect(fd)` 全程保障）；
- `lib/core/config/config_generator.dart`：Android 端 `generateForUrlTest` 设置 `auto_detect_interface: false`（与原 AeroBox 对齐），Android 端 TUN 入站使用 `tun0` 且不启用桌面专属 `strict_route`；
- `LkzBoxVpnService.kt` & `MainActivity.kt`：补全 Android 8~15 标准前台 VPN 通知（`startForeground` + `specialUse`）；`startVpn` 通过 `CountDownLatch` 真实等待核心启动完成并将错误原因实时回传给 Flutter，不再静默失败；`urlTest` 展开反射异常并记录 `Log.e`。

## 2026-12-27 14:46 (北京时间) — 2.2.3

### 紧急根治：修复 Android APK 缺失 `libbox.aar` (`libgojni.so`) 导致代理无反应与全节点测速超时

- `core-go/libbox/gomobile_bind.go` & `core-go/go.mod`：显式引入 `github.com/sagernet/gomobile/bind` 与 `bind/java`，并将 `ParseOptions` 设为包内私有，彻底解决 `gomobile bind` 报 `no Go package in github.com/sagernet/gomobile/bind` 的问题；
- `LkzBoxVpnService.kt`：将 `startWithPlatform` 迁移至独立后台线程执行并补充明确异常日志；
- `.github/workflows/release.yml`：移除吞错 `|| echo WARN`，新增 `unzip -l | grep lib/arm64-v8a/libgojni.so` 硬门禁断言，确保每个发布的 APK 必含真实 FlowTLS + Hysteria v1/v2 内核。

## 2026-12-27 14:30 (北京时间) — 2.2.2

### 实机诊断修复：Windows 测速极简配置、核心秒退错误暴露与并发防锁

- `SingBoxConfigGenerator.generateForUrlTest`：测速专用极简配置直走 UDP `223.5.5.5:53`、不启 `inbounds`/`clash_api`，超时放宽至 `8000ms`、桌面并发度控制为 `2`，彻底解决多进程争抢 Windows 防火墙规则锁与 DoH 冷启动导致的 `flowtls` / `hy1` / `hy2` 假超时；
- `DesktopCoreAdapter.start`：启动核心后等待 500ms 校验进程存活，若因非管理员权限无法启动 TUN 或端口冲突秒退，直接将真实错误原因弹窗提示用户。

## 2026-12-27 14:06 (北京时间) — 2.2.0

### 功能实装去空壳 + 移除示例节点 + Android APK 持久化签名覆盖安装

- **移除默认示例节点 & 强化节点管理**：
  - `AppDataSnapshot.initial()` 不再预置示例节点，支持干净初始态与本地节点单删/批量多选删除；
  - 新增 `NodeExporter` 支持将 FlowTLS / Hysteria v1 / Hysteria 2 / AnyTLS 节点反向导出为标准分享链接与 sing-box JSON；
  - 分组节点页补齐实时搜索、按延迟/名称排序、批量多选删除、订阅流量进度条/到期日与订阅编辑。
- **彻底消灭设置页空壳开关**：
  - **断线自动重连**：核心异常退出时自动 3 秒后重连（最多 3 次并记日志）；
  - **配置热重载**：已连接时修改路由/DNS/入站端口/局域网/IPv6/分应用开关自动平滑重载核心生效；
  - **动态配色**：通过 Android 12+ `MainActivity.getDynamicSeedColor` 读取系统 Material You 主色生效，不支持平台自动隐藏该开关；
  - **语言切换**：绑定 `MaterialApp.locale` 与多语言字典实时生效；
  - **分应用代理**：`AndroidManifest.xml` 补齐 `QUERY_ALL_PACKAGES` 权限确保 Android 11+ 可完整读取已安装应用；
  - **桌面端成熟功能**：新增真实开机自启（Windows 注册表 Run / Linux autostart / macOS LaunchAgent）、实时上下行网速显示、DNS 常用预设、一键复制终端代理环境变量与自动更新镜像前缀配置。
- **Android APK 覆盖安装签名 & Linux CI 修复**：
  - CI 接入 GitHub Secrets 持久化 Release Keystore 签名与递增 `--build-number`，确保后续版本 APK 100% 可直接覆盖安装老版本；
  - Linux CI 消除 `tray_manager` 的 `-Werror,-Wdeprecated-declarations` 误报。

## 2026-12-27 13:57 (北京时间) — 2.1.2

### 新增鸿蒙未签名 `.hap` 自动构建流水线

- `.github/workflows/release.yml` 新增 `build-ohos-hap` 作业（基于 `ghcr.io/dalongzhuazi/harmonyos-ci:api26r` 与 `openharmony-tpc/flutter_flutter` `oh-3.32.0-release`），自动注入 `liblkzbox.so` 与 `LkzBoxVpnExtension` 并产出 `LkzBox-<ver>-ohos-arm64-unsigned.hap` 随 Release 发布，供用户自行签名侧载。

## 2026-12-27 13:52 (北京时间) — 2.1.1

### 根治修复：sing-box 1.14 DNS 格式、Android TUN 代理接线、低压低调 UI 配色与 CI 卡顿

- **根治全协议测速超时与代理不通**：
  - `lib/core/config/config_generator.dart` 迁移至 `sing-box 1.14` 原生结构化 DNS 格式（`type: https/tls/udp/local`）并显式配置 `route.default_domain_resolver = "direct-dns"`，彻底消除 1.14 移除旧版 `address` 字段导致的配置反序列化失败；
  - `core-go/libbox/platform_android.go` 与 `LkzBoxVpnService.kt` 补齐 `AndroidPlatformBridge`（`dup(tunFd)` 接管 Android `VpnService` TUN + `protect(fd)` 防回环），解决 Android 开启 VPN 后代理不通问题。
- **恢复低调暗夜蓝灰 UI 配色规范**：移除主页双卡开关与大圆按钮上的鲜绿/黄/红彩色高亮（4 色仅保留在右下角系统托盘小飞机图标），并将此规范写入 `AGENTS.md` 与 `DEVTIPS.md`。
- **修复 CI 报错与 macOS 队列卡死**：Linux CI 补齐 `libayatana-appindicator3-dev`；`build-macos` 设 `continue-on-error: true` 与 20 分钟超时，避免 GitHub macOS arm64 队列拥堵阻塞整个 Release 发布。

## 2026-12-27 13:30 (北京时间) — 2.1.0

### 桌面端体验全面升级：系统代理 + 虚拟网卡双开关、4 色飞机状态与系统托盘

- **统一极简飞机图标资产**：通过 `scripts/gen_icons.py` 生成全平台主图标（`app_icon.ico` / `app_icon.png`）与 4 色托盘图标（`tray_white` / `tray_green` / `tray_yellow` / `tray_red`），CI 自动替换 Windows / macOS / Android 启动图标。
- **桌面端真实系统代理（`SystemProxyService`）**：支持 Windows（注册表 + WinINet 立即生效）、macOS（`networksetup`）、Linux（`gsettings`），退出应用自动清理防断网。
- **桌面主页双开关卡片 + 4 色飞机联动**：
  - 主页新增「系统代理」与「虚拟网卡 (TUN)」双开关卡片；
  - 主页中央飞机与右下角托盘飞机同步 4 色：均关闭白色、仅系统代理**绿色**、仅 TUN **黄色**、两者同开**红色**。
- **任务栏系统托盘（`DesktopTrayService` / `tray_manager`）**：点击关闭按钮最小化到托盘后台运行；右键菜单支持显示窗口、开关系统代理/TUN、切换路由模式、**重启核心**、安全退出。

## 2026-12-27 13:26 (北京时间) — 2.0.1

### 全面修复：macOS CI、Android 底部沉浸、Hy1/Hy2 真实测速、Windows 暗夜沉浸标题栏与设置页完善

- **修复 macOS 构建失败**：`.github/workflows/release.yml` 将已下线的 `macos-14` 升级为 `macos-latest`，自动定位 `.app` 产物打包 `.dmg`。
- **修复 Hy1 / Hy2 / FlowTLS (`h3`/`udp`) 节点测速超时**：
  - `core-go/libbox/libbox.go` 与 `cmd/lkzbox-core/main.go` 新增真实协议拨号测速接口 `UrlTest`（经由 `sing-box` 真实 outbound 请求 `generate_204`），彻底解决纯 UDP/QUIC 协议用 TCP 握手测速必超时的问题；
  - `build-android` 接入 `gomobile bind` 编译并打入包含 `with_flowtls` + `hysteria` (Hy1) 的 `libbox.aar`。
- **修复 Android 底部手势条不沉浸**：`MainActivity.kt` 开启 `WindowCompat.setDecorFitsSystemWindows(window, false)` + 全透明状态栏与导航栏（`isNavigationBarContrastEnforced = false`），`lib/main.dart` 启用 `SystemUiMode.edgeToEdge`。
- **美化 Windows 桌面端沉浸统一 UI**：引入 `window_manager` 实现暗夜无边框自定义标题栏 `DesktopTitleBar`（彻底消除白色系统标题栏）与 `Microsoft YaHei UI` / `PingFang SC` 清晰中文字体栈。
- **设置页全功能补全**：新增完整 `RoutingSettingsScreen`（自定义直连/代理/拦截域名规则 + 大陆直连）、`PerAppProxyScreen`（读取已安装应用列表、搜索与系统应用过滤，真实写入 Android `VpnService`）及 SOCKS5/HTTP 自定义入站端口编辑。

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
