package libbox

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"sync"
	"time"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/json"
	M "github.com/sagernet/sing/common/metadata"
	N "github.com/sagernet/sing/common/network"
	"github.com/sagernet/sing/service"
)

// CoreBuildVersion 由构建脚本通过 -ldflags 注入，与 /root/FlowTLS/VERSION 保持一致。
var CoreBuildVersion = "1.14.4-rev.53"

// CoreVersion 返回 LkzBox 内置的 FlowTLS sing-box 版本号字符串。
func CoreVersion() string {
	if CoreBuildVersion != "" {
		return CoreBuildVersion
	}
	return constant.Version
}

// ParseOptions 使用完整注册表（包含 with_flowtls 与 with_quic/hysteria Hy1）解析 sing-box JSON 配置。
// 之所以用 include.Context(ctx)，是因为 sing-box 的多态出站反序列化依赖 context 中注册的协议工厂；
// 未注册的协议（例如缺少 with_flowtls 或 hysteria）会在这里立即报错，方便在启动前拦截配置错误。
func ParseOptions(configJSON string) (option.Options, error) {
	ctx := include.Context(context.Background())
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		return option.Options{}, fmt.Errorf("解析 sing-box 配置失败: %w", err)
	}
	return options, nil
}

// CheckConfig 校验 sing-box JSON 配置是否合法（不启动网络套接字，无需 root 权限）。
// 该函数用于客户端启动前预检以及单元测试，确保 flowtls 三模与 hysteria (Hy1) 均可正常构建。
func CheckConfig(configJSON string) error {
	ctx := include.Context(context.Background())
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		return fmt.Errorf("配置反序列化失败: %w", err)
	}
	instance, err := box.New(box.Options{
		Context: ctx,
		Options: options,
	})
	if err != nil {
		return fmt.Errorf("构建核心实例失败: %w", err)
	}
	// 仅做构造校验，立刻关闭释放资源（FlowTLS 的 raw socket 仅在 Start 阶段申请，因此此处安全）
	_ = instance.Close()
	return nil
}

// Service 封装单个运行中的 sing-box 核心实例，提供并发安全的生命周期管理，
// 供桌面 CLI、Android gomobile 以及 HarmonyOS C-ABI 统一复用。
type Service struct {
	mu       sync.Mutex
	instance *box.Box
	cancel   context.CancelFunc
}

// NewService 创建一个尚未启动的核心服务实例。
func NewService() *Service {
	return &Service{}
}

// Start 解析配置并启动核心实例（桌面端无 PlatformInterface 时使用）。
func (s *Service) Start(configJSON string) error {
	return s.StartWithPlatform(configJSON, nil)
}

// StartWithPlatform 解析配置并启动核心实例；在 Android / Android TV 上传入 AndroidPlatformBridge
// 以接管系统 VpnService 创建的 TUN fd 并调用 protect(fd) 防止流量回环。
func (s *Service) StartWithPlatform(configJSON string, bridge AndroidPlatformBridge) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.instance != nil {
		_ = s.instance.Close()
		if s.cancel != nil {
			s.cancel()
		}
		s.instance = nil
		s.cancel = nil
	}

	baseCtx, cancel := context.WithCancel(context.Background())
	ctx := include.Context(baseCtx)
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		cancel()
		return fmt.Errorf("配置解析失败: %w", err)
	}

	if bridge != nil {
		ctx = service.ContextWith[adapter.PlatformInterface](ctx, &androidPlatformWrapper{bridge: bridge})
	}

	instance, err := box.New(box.Options{
		Context: ctx,
		Options: options,
	})
	if err != nil {
		cancel()
		return fmt.Errorf("初始化核心失败: %w", err)
	}

	if err := instance.Start(); err != nil {
		_ = instance.Close()
		cancel()
		return fmt.Errorf("启动核心失败: %w", err)
	}

	s.instance = instance
	s.cancel = cancel
	return nil
}

// Stop 停止并释放当前运行中的核心实例，幂等可重复调用。
func (s *Service) Stop() error {
	s.mu.Lock()
	defer s.mu.Unlock()

	var closeErr error
	if s.instance != nil {
		closeErr = s.instance.Close()
		s.instance = nil
	}
	if s.cancel != nil {
		s.cancel()
		s.cancel = nil
	}
	return closeErr
}

// IsRunning 返回核心实例当前是否处于运行状态。
func (s *Service) IsRunning() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.instance != nil
}

// UrlTest 使用 sing-box 真实 outbound 拨号测速（支持 Hy1 / Hy2 / TUIC / FlowTLS 三模 / AnyTLS 等所有协议）。
// 彻底解决纯 UDP/QUIC 协议（Hy1/Hy2/FlowTLS-h3/udp）使用 TCP 握手测速全部超时的根本问题。
// 返回值：成功时为真实端到端 HTTP RTT（毫秒，>=1）；失败时返回 -1 及错误原因。
func UrlTest(configJSON string, outboundTag string, testURL string, timeoutMs int) (int, error) {
	if testURL == "" {
		testURL = "http://www.gstatic.com/generate_204"
	}
	if timeoutMs <= 0 {
		timeoutMs = 5000
	}
	if outboundTag == "" {
		outboundTag = "proxy"
	}

	baseCtx, cancel := context.WithTimeout(context.Background(), time.Duration(timeoutMs)*time.Millisecond)
	defer cancel()

	ctx := include.Context(baseCtx)
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		return -1, fmt.Errorf("解析测速配置失败: %w", err)
	}
	// 测速专用实例不需要启动入站监听（避免与正在运行的核心端口冲突，也无需 TUN 权限）
	options.Inbounds = nil

	instance, err := box.New(box.Options{
		Context: ctx,
		Options: options,
	})
	if err != nil {
		return -1, fmt.Errorf("构建测速实例失败: %w", err)
	}
	defer instance.Close()

	if err := instance.Start(); err != nil {
		return -1, fmt.Errorf("启动测速实例失败: %w", err)
	}

	out, loaded := instance.Outbound().Outbound(outboundTag)
	if !loaded {
		return -1, fmt.Errorf("未找到出站节点: %s", outboundTag)
	}

	transport := &http.Transport{
		DisableKeepAlives: true,
		DialContext: func(dialCtx context.Context, network, addr string) (net.Conn, error) {
			return out.DialContext(dialCtx, N.NetworkTCP, M.ParseSocksaddr(addr))
		},
	}
	defer transport.CloseIdleConnections()

	client := &http.Client{
		Transport: transport,
		Timeout:   time.Duration(timeoutMs) * time.Millisecond,
	}

	req, err := http.NewRequestWithContext(baseCtx, http.MethodGet, testURL, nil)
	if err != nil {
		return -1, err
	}

	start := time.Now()
	resp, err := client.Do(req)
	if err != nil {
		return -1, fmt.Errorf("节点握手/请求失败: %w", err)
	}
	_ = resp.Body.Close()
	ms := int(time.Since(start).Milliseconds())
	if ms < 1 {
		ms = 1
	}
	return ms, nil
}
