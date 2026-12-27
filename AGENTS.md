# AGENTS.md — LkzBox 全平台客户端开发指南

- 请使用中文回复，代码每步写中文注释说明功能与原因。
- 每次改动前输出「改动前总结」，改动后审查代码并输出「改动后总结」。
- 每次改动按北京时间更新根目录 `CHANGELOG.md`、`DEVTIPS.md`、`PROJECT_PLAN.md`。
- 禁止在仓库中写入真实服务器 IP、域名、密码或凭据，示例统一使用 RFC 5737 (`203.0.113.x`) 与 `example.com`。
- 依赖项目组联动：`/root/FlowTLS`、`/root/LkzBox`、`/root/v2board`、`/root/V2bX`、`/root/FlowTLS/passwall-flowtls-patchpackage` 涉及协议字段（特别是 `flowtls` 的 `transport` 与 `hysteria` Hy1）时须同步核对。
- `core-go/` 直接引用同级 `../FlowTLS/sing-box` 与 `../FlowTLS/flowtls`，核心协议改动统一在 `/root/FlowTLS` 进行。
