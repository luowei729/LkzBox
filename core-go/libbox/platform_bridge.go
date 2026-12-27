package libbox

import (
	"context"
	"net/netip"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/option"
	tun "github.com/sagernet/sing-tun"
	"github.com/sagernet/sing/common/control"
	"github.com/sagernet/sing/common/logger"
	"github.com/sagernet/sing/common/x/list"
)

// AndroidPlatformBridge 是面向 gomobile (Android / Android TV) 的精简回调接口：
// 1. OpenTunFD: 由 Kotlin VpnService.Builder.establish() 创建 TUN 后返回其 fd；
// 2. ProtectFD: 回调 VpnService.protect(fd)，确保所有出站 socket（含 FlowTLS h3/udp、Hy1、Hy2）绕过 TUN 防回环。
type AndroidPlatformBridge interface {
	OpenTunFD() int32
	ProtectFD(fd int32) bool
}

type androidPlatformWrapper struct {
	bridge AndroidPlatformBridge
}

var _ adapter.PlatformInterface = (*androidPlatformWrapper)(nil)

func (w *androidPlatformWrapper) Initialize(networkManager adapter.NetworkManager) error {
	return nil
}

func (w *androidPlatformWrapper) UsePlatformAutoDetectInterfaceControl() bool {
	return w.bridge != nil
}

func (w *androidPlatformWrapper) AutoDetectInterfaceControl(fd int) error {
	if w.bridge != nil {
		w.bridge.ProtectFD(int32(fd))
	}
	return nil
}

func (w *androidPlatformWrapper) UsePlatformInterface() bool {
	return w.bridge != nil
}

func (w *androidPlatformWrapper) OpenInterface(options *tun.Options, platformOptions option.TunPlatformOptions) (tun.Tun, error) {
	rawFD := int(w.bridge.OpenTunFD())
	// 复制 fd 交给 sing-box 管理，避免 Android ParcelFileDescriptor 与 Go 重复 close 冲突
	dup, err := dupFD(rawFD)
	if err != nil {
		return nil, err
	}
	options.FileDescriptor = dup
	return tun.New(*options)
}

func (w *androidPlatformWrapper) ProcessPlatformOptions(options option.TunPlatformOptions) error {
	return nil
}

// androidNoopInterfaceMonitor 在 Android 11+ SELinux 沙箱中接管 DefaultInterfaceMonitor：
// 避免 sing-box 回退到原生 Linux netlink (RTM_GETLINK/RTM_GETROUTE) 触发 permission denied 导致核心启动失败；
// 实际出站防回环由 UsePlatformAutoDetectInterfaceControl -> VpnService.protect(fd) 完成。
type androidNoopInterfaceMonitor struct {
	myInterfaces []string
}

func (m *androidNoopInterfaceMonitor) Start() error                                { return nil }
func (m *androidNoopInterfaceMonitor) Close() error                                { return nil }
func (m *androidNoopInterfaceMonitor) DefaultInterface() *control.Interface        { return nil }
func (m *androidNoopInterfaceMonitor) OverrideAndroidVPN() bool                    { return false }
func (m *androidNoopInterfaceMonitor) AndroidVPNEnabled() bool                     { return true }
func (m *androidNoopInterfaceMonitor) RegisterCallback(cb tun.DefaultInterfaceUpdateCallback) *list.Element[tun.DefaultInterfaceUpdateCallback] {
	return nil
}
func (m *androidNoopInterfaceMonitor) UnregisterCallback(element *list.Element[tun.DefaultInterfaceUpdateCallback]) {
}
func (m *androidNoopInterfaceMonitor) RegisterMyInterface(interfaceName string) {
	m.myInterfaces = append(m.myInterfaces, interfaceName)
}
func (m *androidNoopInterfaceMonitor) MyInterfaces() []string { return m.myInterfaces }

func (w *androidPlatformWrapper) UsePlatformDefaultInterfaceMonitor() bool { return w.bridge != nil }
func (w *androidPlatformWrapper) CreateDefaultInterfaceMonitor(logger logger.Logger) tun.DefaultInterfaceMonitor {
	return &androidNoopInterfaceMonitor{}
}
func (w *androidPlatformWrapper) UsePlatformNetworkInterfaces() bool { return w.bridge != nil }
func (w *androidPlatformWrapper) NetworkInterfaces() ([]adapter.NetworkInterface, error) {
	return nil, nil
}
func (w *androidPlatformWrapper) UnderNetworkExtension() bool             { return false }
func (w *androidPlatformWrapper) NetworkExtensionIncludeAllNetworks() bool { return false }
func (w *androidPlatformWrapper) ClearDNSCache()                          {}
func (w *androidPlatformWrapper) RequestPermissionForWIFIState() error    { return nil }
func (w *androidPlatformWrapper) ReadWIFIState(ctx context.Context) adapter.WIFIState {
	return adapter.WIFIState{}
}
func (w *androidPlatformWrapper) UsePlatformConnectionOwnerFinder() bool { return false }
func (w *androidPlatformWrapper) FindConnectionOwner(request *adapter.FindConnectionOwnerRequest) (*adapter.ConnectionOwner, error) {
	return nil, nil
}
func (w *androidPlatformWrapper) UsePlatformWIFIMonitor() bool                     { return false }
func (w *androidPlatformWrapper) UsePlatformNotification() bool                    { return false }
func (w *androidPlatformWrapper) SendNotification(n *adapter.Notification) error   { return nil }
func (w *androidPlatformWrapper) CancelNotification(id string, typeID int32) error { return nil }
func (w *androidPlatformWrapper) MyInterfaceAddress() []netip.Addr                 { return nil }
func (w *androidPlatformWrapper) UsePlatformNeighborResolver() bool                { return false }
func (w *androidPlatformWrapper) StartNeighborMonitor(l adapter.NeighborUpdateListener) error {
	return nil
}
func (w *androidPlatformWrapper) CloseNeighborMonitor(l adapter.NeighborUpdateListener) error {
	return nil
}
func (w *androidPlatformWrapper) UsePlatformShell() bool        { return false }
func (w *androidPlatformWrapper) CheckPlatformShell() error     { return nil }
func (w *androidPlatformWrapper) OpenShellSession(user *adapter.PlatformUser, command string, env []string, term string, rows int32, cols int32) (adapter.ShellSession, error) {
	return nil, nil
}
func (w *androidPlatformWrapper) LookupUser(username string) (*adapter.PlatformUser, error) {
	return nil, nil
}
func (w *androidPlatformWrapper) LookupSFTPServer() (string, error)    { return "", nil }
func (w *androidPlatformWrapper) ReadSystemSSHHostKey() ([]byte, error) { return nil, nil }
func (w *androidPlatformWrapper) TailscaleHostname() string            { return "" }
func (w *androidPlatformWrapper) UsePlatformBridge() bool              { return false }
func (w *androidPlatformWrapper) CreateBridge(options adapter.BridgeOptions) (adapter.BridgeSession, error) {
	return nil, nil
}
