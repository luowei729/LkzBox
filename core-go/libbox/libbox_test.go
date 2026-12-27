package libbox

import (
	"strings"
	"testing"
)

// TestCheckConfigFlowTLSAllTransports 验证 FlowTLS 三种传输模式（tcptls / h3 / udp）
// 在 LkzBox 核心注册表中都能通过完整配置校验，不依赖 root 权限。
func TestCheckConfigFlowTLSAllTransports(t *testing.T) {
	transports := []string{"tcptls", "h3", "udp"}
	for _, tr := range transports {
		t.Run("flowtls_"+tr, func(t *testing.T) {
			cfg := `{
				"log": {"level": "error"},
				"inbounds": [
					{"type": "socks", "tag": "socks-in", "listen": "127.0.0.1", "listen_port": 2080}
				],
				"outbounds": [
					{
						"type": "flowtls",
						"tag": "proxy",
						"server": "203.0.113.10",
						"server_port": 8443,
						"password": "test-password-123",
						"sni": "example.com",
						"transport": "` + tr + `",
						"handshake": "symbolic",
						"udp_enabled": true
					},
					{"type": "direct", "tag": "direct"}
				]
			}`
			if err := CheckConfig(cfg); err != nil {
				t.Fatalf("flowtls (%s) 配置校验失败: %v", tr, err)
			}
		})
	}
}

// TestCheckConfigHysteriaV1 验证新增的 Hysteria v1 (hy1) 协议已正确注册并能通过配置构造校验。
func TestCheckConfigHysteriaV1(t *testing.T) {
	cfg := `{
		"log": {"level": "error"},
		"inbounds": [
			{"type": "socks", "tag": "socks-in", "listen": "127.0.0.1", "listen_port": 2080}
		],
		"outbounds": [
			{
				"type": "hysteria",
				"tag": "hy1-proxy",
				"server": "203.0.113.20",
				"server_port": 443,
				"up_mbps": 50,
				"down_mbps": 200,
				"auth_str": "hy1-secret-token",
				"obfs": "hy1-obfs-key",
				"tls": {
					"enabled": true,
					"server_name": "example.com",
					"alpn": ["h3"],
					"insecure": false
				}
			},
			{"type": "direct", "tag": "direct"}
		]
	}`
	if err := CheckConfig(cfg); err != nil {
		t.Fatalf("hysteria (hy1) 配置校验失败: %v", err)
	}
}

// TestCheckConfigRejectsInvalidProtocol 验证未知协议能被明确拦截，防止静默忽略。
func TestCheckConfigRejectsInvalidProtocol(t *testing.T) {
	cfg := `{
		"outbounds": [
			{"type": "unknown_proto_xyz", "tag": "bad"}
		]
	}`
	err := CheckConfig(cfg)
	if err == nil {
		t.Fatal("预期未知协议报错，但返回 nil")
	}
	if !strings.Contains(err.Error(), "unknown_proto_xyz") {
		t.Fatalf("错误信息未包含未知协议名: %v", err)
	}
}
