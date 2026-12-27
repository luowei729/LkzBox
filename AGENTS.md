# AGENTS.md — LkzBox 全平台客户端开发指南

- 请使用中文回复，代码每步写中文注释说明功能与原因。
- 每次改动前输出「改动前总结」，改动后审查代码并输出「改动后总结」。
- 每次改动按北京时间更新根目录 `CHANGELOG.md`、`DEVTIPS.md`、`PROJECT_PLAN.md`。
- 禁止在仓库中写入真实服务器 IP、域名、密码或凭据，示例统一使用 RFC 5737 (`203.0.113.x`) 与 `example.com`。
- 依赖项目组联动：`/root/FlowTLS`、`/root/LkzBox`、`/root/v2board`、`/root/V2bX`、`/root/FlowTLS/passwall-flowtls-patchpackage` 涉及协议字段（特别是 `flowtls` 的 `transport` 与 `hysteria` Hy1）时须同步核对。
- `core-go/` 直接引用同级 `../FlowTLS/sing-box` 与 `../FlowTLS/flowtls`，核心协议改动统一在 `/root/FlowTLS` 进行。
- **UI 配色铁律**：所有界面开关（Switch）、卡片边框、卡片背景与主页大圆按钮**严禁使用鲜艳的绿/黄/红等彩色高亮**，必须与原 AeroBox 保持完全一致的低调暗夜蓝灰 Material 3 配色（`#111418` 背景、`#1A1C20` 卡片、`#AEC6FF` 主强调色、`#3E4759` 选中胶囊）；4 色状态（白/绿/黄/红）**仅用于桌面右下角任务栏托盘小飞机图标**。
- **sing-box 1.14 DNS 配置铁律**：必须使用 1.14 原生结构化 DNS 格式（`type: https/tls/udp/local` + `server`），禁止使用已移除的旧版 `address` 字段，且必须在 `route` 中显式设置 `default_domain_resolver: "direct-dns"` 防止节点域名解析回环。
