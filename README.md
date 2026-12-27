# LkzBox

**LkzBox** 是一款适配 **FlowTLS sing-box** 核心的全平台通用代理客户端，采用 **Flutter + Go (`core-go`)** 架构，一套 Material 3 UI 覆盖：

- **Windows** (`amd64` / `arm64`)
- **macOS** (`arm64` / `amd64`)
- **Linux** (`amd64` / `arm64`)
- **Android** (`arm64-v8a` / `armeabi-v7a` / `x86_64`)
- **Android TV**（原生 Leanback + 遥控器 D-Pad 焦点导航）
- **HarmonyOS 7**（HarmonyOS NEXT / OpenHarmony API 12+ `VpnExtensionAbility` + NAPI `liblkzbox.so`）

## 核心特性

- **1:1 延续 AeroBox Material 3 视觉与操作逻辑**：深色蓝灰极简主题、顶部大圆连接按钮、Bento 状态卡、三段式路由切换（规则 / 全局 / 直连）、卡片式分组设置页；宽屏/桌面自动切换侧边 `NavigationRail`。
- **完整支持 FlowTLS 三模传输**：
  - Windows / Linux 桌面端支持 `tcptls` (FakeTCP) / `h3` / `udp`；
  - macOS / Android / Android TV / HarmonyOS 默认使用免 Root 的 `h3` / `udp`。
- **完整新增 Hysteria v1 (`hy1`) 支持**：内置 sing-box `protocol/hysteria` 注册，支持 `hysteria://` / `hy://` URI、Clash YAML、sing-box JSON 解析与专属节点表单编辑。
- **自动检测更新**：默认指向 `https://github.com/luowei729/LkzBox` Releases，按平台自动匹配 `LkzBox` 安装包并支持 SHA256 校验与镜像加速。
- **订阅与备份**：支持 v2board（识别 `LkzBox` UA 直出含 `flowtls` + `hysteria` 的 sing-box 订阅）、Clash YAML、Base64/明文 URI 导入，支持明文 JSON 备份与合并恢复。

## 快速开发与验证

```bash
# 1. 测试 Go 核心（FlowTLS 三模 + Hysteria v1）
cd core-go
go test -v -tags "with_flowtls,with_quic,with_gvisor,with_utls,with_clash_api,with_dhcp" ./libbox/...

# 2. 构建桌面核心二进制
bash scripts/build-core.sh linux-amd64

# 3. 运行 Flutter 静态分析与单测
flutter pub get
flutter analyze
flutter test
```

## 开源许可

GNU GPL-3.0-or-later，详见 [LICENSE](./LICENSE)。
