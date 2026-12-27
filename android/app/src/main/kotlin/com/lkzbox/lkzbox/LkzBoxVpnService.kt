package com.lkzbox.lkzbox

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor

/**
 * LkzBox Android / Android TV 统一 VPN 服务。
 * 支持分应用代理白名单与 libbox.aar 核心启动（包含 FlowTLS 三模 + Hysteria v1/v2）。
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
            // 开启分应用代理时：仅代理用户勾选的应用（排除本应用自身防回环）
            for (pkg in perAppPackages) {
                if (pkg != packageName) {
                    runCatching { builder.addAllowedApplication(pkg) }
                }
            }
        } else {
            // 全局代理模式：排除本应用自身防止回环
            runCatching { builder.addDisallowedApplication(packageName) }
        }

        tunInterface = builder.establish()

        // 自动对接 gomobile 打入的 libbox.aar 启动真实 sing-box 核心
        runCatching {
            val clazz = Class.forName("com.lkzbox.core.libbox.Libbox")
            val newSvc = clazz.getMethod("newService")
            val svc = newSvc.invoke(null)
            val startMethod = svc.javaClass.getMethod("start", String::class.java)
            startMethod.invoke(svc, configJson)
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
