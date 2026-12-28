package com.lkzbox.lkzbox

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy
import java.net.NetworkInterface
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * LkzBox Android / Android TV 统一 VPN 服务。
 * 1. 按 Android 8~15 规范启动前台服务通知，防止锁屏/切后台被系统回收；
 * 2. 通过 AndroidPlatformBridge 动态代理将 VpnService 的 tunFd 与 protect(fd) 传入 libbox.aar；
 * 3. 将核心真实启动结果同步回传给 MainActivity，彻底消除“点击无反应/静默失败”。
 */
class LkzBoxVpnService : VpnService() {

    private var tunInterface: ParcelFileDescriptor? = null
    private var libboxService: Any? = null
    private val coreExecutor = Executors.newSingleThreadExecutor()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                // 统一排入单线程 coreExecutor 串行停止，避免与正在启动中的 startVpn 发生竞态
                coreExecutor.execute {
                    stopVpn()
                    stopSelf()
                }
            }
            ACTION_START -> {
                val configJson = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
                val perAppEnabled = intent.getBooleanExtra(EXTRA_PER_APP_ENABLED, false)
                val perAppPackages = intent.getStringArrayListExtra(EXTRA_PER_APP_PACKAGES) ?: arrayListOf()
                if (configJson.isNotBlank()) {
                    startVpn(configJson, perAppEnabled, perAppPackages)
                } else {
                    notifyStartResult("配置内容为空")
                }
            }
        }
        return START_STICKY
    }

    private fun startForegroundCompat() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "LkzBox VPN 运行状态",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持 LkzBox 代理核心在后台稳定运行"
                setShowBadge(false)
            }
            manager?.createNotificationChannel(channel)
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("LkzBox 已连接")
            .setContentText("FlowTLS / sing-box 代理核心运行中")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setContentIntent(pendingIntent)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun startVpn(
        configJson: String,
        perAppEnabled: Boolean,
        perAppPackages: List<String>
    ) {
        // 统一放进单线程 coreExecutor 串行执行停旧->建TUN->启核，彻底消除快速切节点/启停的线程竞争
        coreExecutor.execute {
            stopVpn()
            runCatching { startForegroundCompat() }
                .onFailure { Log.w(TAG, "startForegroundCompat warning", it) }

            // 1. TUN MTU 对齐 RFC 8200 IPv6 最小保证值 1280，防大包黑洞；
            // 2. VPN DNS 使用 TUN 私有虚拟网关 172.19.0.2 / fdfe:dcba:9876::2（对齐 SFA / FlClash / v2rayNG 最佳实践），
            //    避免 Android/鸿蒙/Chrome 识别公网 1.1.1.1 后绕过 UDP 53 升级 DoT/DoH 导致 DNS 异常。
            val builder = Builder()
                .setSession("LkzBox")
                .setMtu(1280)
                .addAddress("172.19.0.1", 30)
                .addRoute("0.0.0.0", 0)
                .addDnsServer("172.19.0.2")

            // 若配置启用了 IPv6，同步为 Android TUN 添加 IPv6 地址、默认路由与私有 IPv6 虚拟 DNS
            if (configJson.contains("fdfe:dcba:9876::1")) {
                runCatching {
                    builder.addAddress("fdfe:dcba:9876::1", 126)
                    builder.addRoute("::", 0)
                    builder.addDnsServer("fdfe:dcba:9876::2")
                }
            }

            if (perAppEnabled && perAppPackages.isNotEmpty()) {
                for (pkg in perAppPackages) {
                    if (pkg != packageName) {
                        runCatching { builder.addAllowedApplication(pkg) }
                    }
                }
            } else {
                runCatching { builder.addDisallowedApplication(packageName) }
            }

            val pfd = builder.establish() ?: run {
                val err = "VpnService.Builder.establish() 返回空，请检查系统 VPN 权限或是否与其他 VPN 冲突"
                MainActivity.emitLog("[VPN][ERR] $err")
                notifyStartResult(err)
                stopSelf()
                return@execute
            }
            tunInterface = pfd
            MainActivity.emitLog("[VPN] 系统 TUN 通道已建立 fd=${pfd.fd}，正在初始化 FlowTLS sing-box 核心...")

            try {
                val libboxClazz = Class.forName("com.lkzbox.core.libbox.Libbox")
                val bridgeIf = Class.forName("com.lkzbox.core.libbox.AndroidPlatformBridge")
                val svc = libboxClazz.getMethod("newService").invoke(null)

                val bridgeProxy = Proxy.newProxyInstance(
                    bridgeIf.classLoader,
                    arrayOf(bridgeIf)
                ) { proxy, method, args ->
                    when (method.name) {
                        "openTunFD" -> pfd.fd
                        "protectFD" -> {
                            val fd = (args?.firstOrNull() as? Number)?.toInt() ?: -1
                            if (fd >= 0) protect(fd) else false
                        }
                        "defaultInterfaceInfo" -> queryDefaultPhysicalInterfaceInfo()
                        "writeLog" -> {
                            val msg = args?.firstOrNull()?.toString().orEmpty()
                            if (msg.isNotEmpty()) {
                                MainActivity.emitLog(msg)
                            }
                            null
                        }
                        "workingDir" -> filesDir.absolutePath
                        // 关键：gomobile Seq.incRef 会对 Java 接口代理调用 hashCode/equals/toString，
                        // 若返回 null 会触发基本类型拆箱 NullPointerException 导致 VPN 核心启动瞬间崩溃！
                        "hashCode" -> System.identityHashCode(proxy)
                        "equals" -> (proxy === args?.firstOrNull())
                        "toString" -> "LkzBoxAndroidPlatformBridge(fd=${pfd.fd})"
                        else -> null
                    }
                }

                val startWithPlatform = svc.javaClass.getMethod(
                    "startWithPlatform",
                    String::class.java,
                    bridgeIf
                )
                startWithPlatform.invoke(svc, configJson, bridgeProxy)
                libboxService = svc
                isRunning = true
                MainActivity.emitLog("[VPN] FlowTLS sing-box 核心启动成功 (TUN fd=${pfd.fd})")
                MainActivity.emitState("connected")
                notifyStartResult(null)
            } catch (t: Throwable) {
                val real = (t as? InvocationTargetException)?.targetException ?: t
                val msg = "${real.javaClass.simpleName}: ${real.message ?: real.toString()}"
                MainActivity.emitLog("[VPN][ERR] 核心启动失败: $msg")
                Log.e(TAG, "Failed to start FlowTLS sing-box core via libbox.aar: $msg", real)
                stopVpn()
                stopSelf()
                notifyStartResult(msg)
            }
        }
    }

    @Synchronized
    private fun stopVpn() {
        isRunning = false
        val svc = libboxService
        libboxService = null
        if (svc != null) {
            runCatching { svc.javaClass.getMethod("stop").invoke(svc) }
                .onFailure { Log.e(TAG, "Error stopping libbox service", it) }
        }
        runCatching { tunInterface?.close() }
        tunInterface = null
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
    }

    override fun onRevoke() {
        // 用户在系统设置或通知栏手动断开 VPN 时，立即释放核心并同步通知 Flutter UI
        MainActivity.emitLog("[VPN] 系统已撤销 VPN 连接，正在停止核心")
        stopVpn()
        MainActivity.emitState("disconnected")
        stopSelf()
        super.onRevoke()
    }

    /**
     * 通过 Android ConnectivityManager 查询当前可用的非 VPN 物理网卡（Wi-Fi / 蜂窝 / 以太网），
     * 返回格式 "name|index|mtu|isWifi" 给 Go 层，确保 sing-box 1.14 永不报 no available network interface。
     */
    @Suppress("DEPRECATION")
    private fun queryDefaultPhysicalInterfaceInfo(): String {
        return runCatching {
            val cm = getSystemService(ConnectivityManager::class.java) ?: return@runCatching "wlan0|1|1500|1"
            for (net in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(net) ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
                if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
                val lp = cm.getLinkProperties(net) ?: continue
                val ifName = lp.interfaceName ?: continue
                val netIf = runCatching { NetworkInterface.getByName(ifName) }.getOrNull()
                val idx = netIf?.index ?: 1
                val mtu = runCatching { netIf?.mtu ?: 1500 }.getOrDefault(1500)
                val isWifi = if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                ) "1" else "0"
                val cidrs = lp.linkAddresses.mapNotNull { la ->
                    val host = la.address?.hostAddress?.substringBefore('%') ?: return@mapNotNull null
                    "$host/${la.prefixLength}"
                }.joinToString(",")
                return@runCatching "$ifName|$idx|$mtu|$isWifi|$cidrs"
            }
            "wlan0|1|1500|1"
        }.getOrDefault("wlan0|1|1500|1")
    }

    override fun onDestroy() {
        stopVpn()
        coreExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "LkzBoxVpnService"
        private const val CHANNEL_ID = "lkzbox_vpn_channel"
        private const val NOTIF_ID = 1001
        const val ACTION_START = "com.lkzbox.lkzbox.action.START_VPN"
        const val ACTION_STOP = "com.lkzbox.lkzbox.action.STOP_VPN"
        const val EXTRA_CONFIG = "config_json"
        const val EXTRA_PER_APP_ENABLED = "per_app_enabled"
        const val EXTRA_PER_APP_PACKAGES = "per_app_packages"

        @Volatile
        var isRunning: Boolean = false

        @Volatile
        private var startLatch: CountDownLatch? = null

        @Volatile
        private var lastStartError: String? = null

        fun prepareStartAwait(): CountDownLatch {
            lastStartError = null
            val latch = CountDownLatch(1)
            startLatch = latch
            return latch
        }

        fun awaitStartResult(latch: CountDownLatch, timeoutSeconds: Long = 8): String? {
            val done = latch.await(timeoutSeconds, TimeUnit.SECONDS)
            if (!done) {
                return "启动 FlowTLS 核心超时（>${timeoutSeconds}s）"
            }
            return lastStartError
        }

        private fun notifyStartResult(error: String?) {
            lastStartError = error
            startLatch?.countDown()
        }
    }
}
