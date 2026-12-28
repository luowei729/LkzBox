package libbox

import (
	"context"
	"net"
	"net/netip"
	"strconv"
	"strings"

	"github.com/sagernet/sing-box/adapter"
	C "github.com/sagernet/sing-box/constant"
	sblog "github.com/sagernet/sing-box/log"
	"github.com/sagernet/sing-box/option"
	tun "github.com/sagernet/sing-tun"
	"github.com/sagernet/sing/common/control"
	"github.com/sagernet/sing/common/logger"
	"github.com/sagernet/sing/common/x/list"
)

// AndroidPlatformBridge 是面向 gomobile (Android / Android TV) 的精简回调接口：
// 1. OpenTunFD: 由 Kotlin VpnService.Builder.establish() 创建 TUN 后返回其 fd；
// 2. ProtectFD: 回调 VpnService.protect(fd)，确保所有出站 socket（含 FlowTLS h3/udp、Hy1、Hy2）绕过 TUN 防回环；
// 3. DefaultInterfaceInfo: 由 Kotlin ConnectivityManager 返回当前物理网卡 "name|index|mtu|isWifi|cidrs"；
// 4. WriteLog: 将 sing-box 内核每一条运行/DNS/错误日志实时推送至 Android 运行日志页；
// 5. WorkingDir: 返回 Android App 专属可写目录（filesDir），供 sing-box cache.db 安全落盘防只读根目录报错。
type AndroidPlatformBridge interface {
	OpenTunFD() int32
	ProtectFD(fd int32) bool
	DefaultInterfaceInfo() string
	WriteLog(message string)
	WorkingDir() string
}

// androidLogWriter 实现 sing-box log.PlatformWriter，将进程内 libbox 的完整内核日志回传至 Flutter UI。
type androidLogWriter struct {
	bridge AndroidPlatformBridge
}

var _ sblog.PlatformWriter = (*androidLogWriter)(nil)

func (w *androidLogWriter) WriteMessage(level sblog.Level, message string) {
	if w.bridge == nil || message == "" {
		return
	}
	w.bridge.WriteLog("[" + strings.ToUpper(sblog.FormatLevel(level)) + "] " + message)
}

type androidPlatformWrapper struct {
	bridge         AndroidPlatformBridge
	networkManager adapter.NetworkManager
}

var _ adapter.PlatformInterface = (*androidPlatformWrapper)(nil)

func (w *androidPlatformWrapper) Initialize(networkManager adapter.NetworkManager) error {
	w.networkManager = networkManager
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

// resolveAndroidInterface 解析 Kotlin ConnectivityManager 返回的物理网卡信息（"name|index|mtu|isWifi"），
// 若未能读取则回退为有效默认接口描述，保证 sing-box 1.14 永不因空接口表报 "no available network interface"。
func resolveAndroidInterface(bridge AndroidPlatformBridge) adapter.NetworkInterface {
	name := "wlan0"
	idx := 1
	mtu := 1500
	ifType := C.InterfaceTypeWIFI

	if bridge != nil {
		raw := strings.TrimSpace(bridge.DefaultInterfaceInfo())
		parts := strings.Split(raw, "|")
		if len(parts) >= 1 && parts[0] != "" {
			name = parts[0]
		}
		if len(parts) >= 2 {
			if parsedIdx, err := strconv.Atoi(parts[1]); err == nil && parsedIdx > 0 {
				idx = parsedIdx
			}
		}
		if len(parts) >= 3 {
			if parsedMtu, err := strconv.Atoi(parts[2]); err == nil && parsedMtu > 0 {
				mtu = parsedMtu
			}
		}
		if len(parts) >= 4 && parts[3] == "0" {
			ifType = C.InterfaceTypeCellular
		}
	}

	var addrs []netip.Prefix
	if bridge != nil {
		raw := strings.TrimSpace(bridge.DefaultInterfaceInfo())
		parts := strings.Split(raw, "|")
		if len(parts) >= 5 && parts[4] != "" {
			for _, item := range strings.Split(parts[4], ",") {
				if p, err := netip.ParsePrefix(strings.TrimSpace(item)); err == nil {
					addrs = append(addrs, p)
				}
			}
		}
	}

	return adapter.NetworkInterface{
		Interface: control.Interface{
			Index:     idx,
			MTU:       mtu,
			Name:      name,
			Addresses: addrs,
			Flags:     net.FlagUp | net.FlagRunning | net.FlagMulticast,
		},
		Type: ifType,
	}
}

// androidNoopInterfaceMonitor 在 Android 11+ SELinux 沙箱中接管 DefaultInterfaceMonitor：
// 避免 sing-box 回退到原生 Linux netlink (RTM_GETLINK/RTM_GETROUTE) 触发 permission denied，
// 同时在 Start() 时主动触发 networkManager.UpdateInterfaces() 与回调，
// 让 sing-box 1.14 的 networkInterfaces 缓存立即可用，彻底根治 "no available network interface" (502)。
type androidNoopInterfaceMonitor struct {
	wrapper      *androidPlatformWrapper
	callbacks    list.List[tun.DefaultInterfaceUpdateCallback]
	myInterfaces []string
}

func (m *androidNoopInterfaceMonitor) Start() error {
	// 关键：主动触发 NetworkManager.UpdateInterfaces() 填充 networkInterfaces 原子缓存
	if m.wrapper != nil && m.wrapper.networkManager != nil {
		_ = m.wrapper.networkManager.UpdateInterfaces()
	}
	iface := m.DefaultInterface()
	for elem := m.callbacks.Front(); elem != nil; elem = elem.Next() {
		elem.Value(iface, 0)
	}
	return nil
}
func (m *androidNoopInterfaceMonitor) Close() error { return nil }
func (m *androidNoopInterfaceMonitor) DefaultInterface() *control.Interface {
	var bridge AndroidPlatformBridge
	if m.wrapper != nil {
		bridge = m.wrapper.bridge
	}
	ni := resolveAndroidInterface(bridge)
	iface := ni.Interface
	return &iface
}
func (m *androidNoopInterfaceMonitor) OverrideAndroidVPN() bool { return false }
func (m *androidNoopInterfaceMonitor) AndroidVPNEnabled() bool  { return true }
func (m *androidNoopInterfaceMonitor) RegisterCallback(cb tun.DefaultInterfaceUpdateCallback) *list.Element[tun.DefaultInterfaceUpdateCallback] {
	return m.callbacks.PushBack(cb)
}
func (m *androidNoopInterfaceMonitor) UnregisterCallback(element *list.Element[tun.DefaultInterfaceUpdateCallback]) {
	if element != nil {
		m.callbacks.Remove(element)
	}
}
func (m *androidNoopInterfaceMonitor) RegisterMyInterface(interfaceName string) {
	m.myInterfaces = append(m.myInterfaces, interfaceName)
}
func (m *androidNoopInterfaceMonitor) MyInterfaces() []string { return m.myInterfaces }

func (w *androidPlatformWrapper) UsePlatformDefaultInterfaceMonitor() bool { return w.bridge != nil }
func (w *androidPlatformWrapper) CreateDefaultInterfaceMonitor(logger logger.Logger) tun.DefaultInterfaceMonitor {
	return &androidNoopInterfaceMonitor{wrapper: w}
}
func (w *androidPlatformWrapper) UsePlatformNetworkInterfaces() bool { return w.bridge != nil }
func (w *androidPlatformWrapper) NetworkInterfaces() ([]adapter.NetworkInterface, error) {
	return []adapter.NetworkInterface{resolveAndroidInterface(w.bridge)}, nil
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
