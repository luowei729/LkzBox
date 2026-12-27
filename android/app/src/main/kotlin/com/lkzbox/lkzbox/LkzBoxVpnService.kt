package com.lkzbox.lkzbox

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor
import java.lang.reflect.Proxy

/**
 * LkzBox Android / Android TV 统一 VPN 服务。
 * 通过 AndroidPlatformBridge 动态代理将 VpnService 的 tunFd 与 protect(fd) 传入 sing-box 核心，
 * 确保 FlowTLS (h3/udp)、Hysteria v1/v2、AnyTLS 等全协议在无 Root Android 上完整通畅。
 */
class LkzBoxVpnService : VpnService() {

    private var tunInterface: ParcelFileDescriptor? = null
    private var libboxService: Any? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn()
                stopSelf()
            }
            ACTION_START -> {
                val configJson = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
                val perAppEnabled = intent.getBooleanExtra(EXTRA_PER_APP_ENABLED, false)
                val perAppPackages = intent.getStringArrayListExtra(EXTRA_PER_APP_PACKAGES) ?: arrayListOf()
                if (configJson.isNotBlank()) {
                    startVpn(configJson, perAppEnabled, perAppPackages)
                }
            }
        }
        return START_STICKY
    }

    private fun startVpn(
        configJson: String,
        perAppEnabled: Boolean,
        perAppPackages: List<String>
    ) {
        stopVpn()
        val builder = Builder()
            .setSession("LkzBox")
            .setMtu(1400)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")

        if (perAppEnabled && perAppPackages.isNotEmpty()) {
            for (pkg in perAppPackages) {
                if (pkg != packageName) {
                    runCatching { builder.addAllowedApplication(pkg) }
                }
            }
        } else {
            runCatching { builder.addDisallowedApplication(packageName) }
        }

        val pfd = builder.establish() ?: return
        tunInterface = pfd

        // 将 tunFd 与 protect(fd) 经 AndroidPlatformBridge 注入 libbox.aar 启动真实 sing-box 核心
        runCatching {
            val libboxClazz = Class.forName("com.lkzbox.core.libbox.Libbox")
            val bridgeIf = Class.forName("com.lkzbox.core.libbox.AndroidPlatformBridge")
            val svc = libboxClazz.getMethod("newService").invoke(null)

            val bridgeProxy = Proxy.newProxyInstance(
                bridgeIf.classLoader,
                arrayOf(bridgeIf)
            ) { _, method, args ->
                when (method.name) {
                    "openTunFD" -> pfd.fd
                    "protectFD" -> {
                        val fd = (args?.firstOrNull() as? Number)?.toInt() ?: -1
                        if (fd >= 0) protect(fd) else false
                    }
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
        }
    }

    private fun stopVpn() {
        runCatching {
            libboxService?.let { svc ->
                svc.javaClass.getMethod("stop").invoke(svc)
            }
        }
        libboxService = null
        runCatching { tunInterface?.close() }
        tunInterface = null
    }

    override fun onDestroy() {
        stopVpn()
        super.onDestroy()
    }

    companion object {
        const val ACTION_START = "com.lkzbox.lkzbox.action.START_VPN"
        const val ACTION_STOP = "com.lkzbox.lkzbox.action.STOP_VPN"
        const val EXTRA_CONFIG = "config_json"
        const val EXTRA_PER_APP_ENABLED = "per_app_enabled"
        const val EXTRA_PER_APP_PACKAGES = "per_app_packages"
    }
}
