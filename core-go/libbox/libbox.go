package libbox

import (
	"context"
	"fmt"
	"sync"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/json"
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

// Start 解析配置并启动核心实例；若已有运行中实例则先安全关闭，防止端口冲突或资源泄漏。
func (s *Service) Start(configJSON string) error {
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
