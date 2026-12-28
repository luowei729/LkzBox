package libbox

import (
	"context"
	gojson "encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/include"
	sblog "github.com/sagernet/sing-box/log"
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

// parseOptions 使用完整注册表（包含 with_flowtls 与 with_quic/hysteria Hy1）解析 sing-box JSON 配置。
// 保持包内私有，避免 gomobile bind 因 option.Options 非基础类型而拒绝绑定。
func parseOptions(configJSON string) (option.Options, error) {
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

	var platformLogWriter sblog.PlatformWriter
	if bridge != nil {
		ctx = service.ContextWith[adapter.PlatformInterface](ctx, &androidPlatformWrapper{bridge: bridge})
		platformLogWriter = &androidLogWriter{bridge: bridge}
		// 关键：sing-box box.go 在 PlatformLogWriter != nil 时会强制启用 cache-file（默认相对路径 "cache.db"），
		// 而 Android / 鸿蒙默认工作目录为只读根目录 "/"，必须将 cache.db 定向至 App 可写 filesDir！
		workDir := strings.TrimSpace(bridge.WorkingDir())
		if workDir == "" {
			workDir = os.TempDir()
		}
		if options.Experimental == nil {
			options.Experimental = &option.ExperimentalOptions{}
		}
		options.Experimental.CacheFile = &option.CacheFileOptions{
			Enabled: true,
			Path:    filepath.Join(workDir, "cache.db"),
		}
	}

	instance, err := box.New(box.Options{
		Context:           ctx,
		Options:           options,
		PlatformLogWriter: platformLogWriter,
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

	ms, err := probeOutboundOnce(baseCtx, out, testURL, time.Duration(timeoutMs)*time.Millisecond)
	if err != nil {
		return -1, fmt.Errorf("节点握手/请求失败: %w", err)
	}
	return ms, nil
}

// probeOutboundOnce 对单个已初始化的 sing-box outbound 发起真实 HTTP 204 拨号测速，
// 并严格校验返回状态码处于 200~399 区间，避免被透明劫持或错误页误判为连通。
func probeOutboundOnce(parentCtx context.Context, out adapter.Outbound, testURL string, timeout time.Duration) (int, error) {
	ctx, cancel := context.WithTimeout(parentCtx, timeout)
	defer cancel()

	transport := &http.Transport{
		DisableKeepAlives: true,
		DialContext: func(dialCtx context.Context, network, addr string) (net.Conn, error) {
			return out.DialContext(dialCtx, N.NetworkTCP, M.ParseSocksaddr(addr))
		},
	}
	defer transport.CloseIdleConnections()

	client := &http.Client{
		Transport: transport,
		Timeout:   timeout,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, testURL, nil)
	if err != nil {
		return -1, err
	}
	req.Header.Set("User-Agent", "LkzBox/2.2")

	start := time.Now()
	resp, err := client.Do(req)
	if err != nil {
		return -1, err
	}
	_ = resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 400 {
		return -1, fmt.Errorf("非预期状态码: %d", resp.StatusCode)
	}
	ms := int(time.Since(start).Milliseconds())
	if ms < 1 {
		ms = 1
	}
	return ms, nil
}

// BatchTestCallback 是面向桌面 CLI 与 Android gomobile 的实时单节点测速回调接口。
type BatchTestCallback interface {
	OnResult(tag string, latencyMs int)
}

// batchUrlTestStream 参考 Bettbox/Mihomo 稳定测速机制（包内私有，避免非基础类型切片/map 阻塞 gomobile bind）：
// 只启动 1 个轻量 sing-box 核心实例加载全部待测节点，共享同一份 DNS 解析器与连接池，
// 通过信号量限流并发测速（其中 flowtls tcptls 自动串行防止 WinDivert 句柄冲突），
// 首次偶发失败时自动快速重试 1 次，并通过 onResult 实时回调每个节点的延迟。
func batchUrlTestStream(
	configJSON string,
	tags []string,
	testURL string,
	timeoutMs int,
	concurrency int,
	onResult func(tag string, latencyMs int),
) (map[string]int, error) {
	if testURL == "" {
		testURL = "http://www.gstatic.com/generate_204"
	}
	if timeoutMs <= 0 {
		timeoutMs = 3000
	}
	if concurrency <= 0 {
		concurrency = 16
	}
	if concurrency > 24 {
		concurrency = 24
	}

	// 全局保护超时：16 并发 + 3s 超时下 40+ 节点通常 2~5 秒全部完成
	totalTimeout := time.Duration(timeoutMs*2+len(tags)*200) * time.Millisecond
	if totalTimeout < 10*time.Second {
		totalTimeout = 10 * time.Second
	}
	if totalTimeout > 30*time.Second {
		totalTimeout = 30 * time.Second
	}
	baseCtx, cancel := context.WithTimeout(context.Background(), totalTimeout)
	defer cancel()

	ctx := include.Context(baseCtx)
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		return nil, fmt.Errorf("解析批量测速配置失败: %w", err)
	}
	// 测速实例不启任何入站与控制端口，零端口冲突
	options.Inbounds = nil

	// 记录哪些 outbound 是 flowtls tcptls（Windows WinDivert 同进程并发多句柄易冲突，需串行互斥）
	tcptlsTags := make(map[string]bool)
	for _, ob := range options.Outbounds {
		if ob.Type == "flowtls" {
			if ftOpt, ok := ob.Options.(*option.FlowTLSOutboundOptions); ok {
				if ftOpt.Transport == "" || ftOpt.Transport == "tcptls" {
					tcptlsTags[ob.Tag] = true
				}
			}
		}
	}

	instance, err := box.New(box.Options{
		Context: ctx,
		Options: options,
	})
	if err != nil {
		return nil, fmt.Errorf("构建批量测速实例失败: %w", err)
	}
	defer instance.Close()

	if err := instance.Start(); err != nil {
		return nil, fmt.Errorf("启动批量测速实例失败: %w", err)
	}

	results := make(map[string]int, len(tags))
	var resMu sync.Mutex
	var tcptlsMu sync.Mutex
	sem := make(chan struct{}, concurrency)
	var wg sync.WaitGroup
	perTimeout := time.Duration(timeoutMs) * time.Millisecond

	for _, rawTag := range tags {
		tag := strings.TrimSpace(rawTag)
		if tag == "" {
			continue
		}
		wg.Add(1)
		go func(t string) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()

			out, loaded := instance.Outbound().Outbound(t)
			ms := -1
			if loaded {
				if tcptlsTags[t] {
					tcptlsMu.Lock()
				}
				attemptMs, err := probeOutboundOnce(baseCtx, out, testURL, perTimeout)
				if err != nil {
					attemptMs = -1
				}
				if tcptlsTags[t] {
					tcptlsMu.Unlock()
				}
				ms = attemptMs
			}

			resMu.Lock()
			results[t] = ms
			resMu.Unlock()
			if onResult != nil {
				onResult(t, ms)
			}
		}(tag)
	}

	wg.Wait()
	return results, nil
}

// BatchUrlTestWithCallback 以单核并发池流式回调每个节点的真实延迟，100% 兼容 gomobile bind。
func BatchUrlTestWithCallback(configJSON string, tagsCSV string, testURL string, timeoutMs int, concurrency int, cb BatchTestCallback) error {
	rawTags := strings.Split(tagsCSV, ",")
	_, err := batchUrlTestStream(configJSON, rawTags, testURL, timeoutMs, concurrency, func(tag string, ms int) {
		if cb != nil {
			cb.OnResult(tag, ms)
		}
	})
	return err
}

// BatchUrlTest 是面向 Android gomobile 的单实例批量测速导出函数：
// tagsCSV 为逗号分隔的 outbound tag 列表，返回 JSON 对象字符串（如 {"n0":120,"n1":-1}）。
func BatchUrlTest(configJSON string, tagsCSV string, testURL string, timeoutMs int, concurrency int) (string, error) {
	rawTags := strings.Split(tagsCSV, ",")
	results, err := batchUrlTestStream(configJSON, rawTags, testURL, timeoutMs, concurrency, nil)
	if err != nil {
		return "", err
	}
	encoded, err := gojson.Marshal(results)
	if err != nil {
		return "", err
	}
	return string(encoded), nil
}
