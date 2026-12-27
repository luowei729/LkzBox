package com.lkzbox.lkzbox

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.util.Log
import java.lang.reflect.Proxy
import java.util.concurrent.Executors

/**
 * LkzBox Android / Android TV 统一 VPN 服务。
 * 通过 AndroidPlatformBridge 动态代理将 VpnService 的 tunFd 与 protect(fd) 传入 libbox.aar，
 * 并在独立后台线程启动 sing-box 核心，确保 FlowTLS (h3/udp)、Hysteria v1/v2、AnyTLS 全协议畅通。
 */
class LkzBoxVpnService : VpnService() {

    private var tunInterface: ParcelFileDescriptor? = null
    private var libboxService: Any? = null
    private val coreExecutor = Executors.newSingleThreadExecutor()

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

        val pfd = builder.establish() ?: run {
            Log.e(TAG, "VpnService.Builder.establish() returned null")
            return
        }
        tunInterface = pfd

        coreExecutor.execute {
            try {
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
                Log.i(TAG, "FlowTLS sing-box core started on Android TUN fd=${pfd.fd}")
            } catch (t: Throwable) {
                Log.e(TAG, "Failed to start FlowTLS sing-box core via libbox.aar", t)
                stopVpn()
            }
        }
    }

    private fun stopVpn() {
        val svc = libboxService
        libboxService = null
        if (svc != null) {
            runCatching { svc.javaClass.getMethod("stop").invoke(svc) }
                .onFailure { Log.e(TAG, "Error stopping libbox service", it) }
        }
        runCatching { tunInterface?.close() }
        tunInterface = null
    }

    override fun onDestroy() {
        stopVpn()
        coreExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "LkzBoxVpnService"
        const val ACTION_START = "com.lkzbox.lkzbox.action.START_VPN"
        const val ACTION_STOP = "com.lkzbox.lkzbox.action.STOP_VPN"
        const val EXTRA_CONFIG = "config_json"
        const val EXTRA_PER_APP_ENABLED = "per_app_enabled"
        const val EXTRA_PER_APP_PACKAGES = "per_app_packages"
    }
}
