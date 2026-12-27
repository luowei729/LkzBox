package com.lkzbox.lkzbox

import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor

/**
 * LkzBox Android / Android TV 统一 VPN 服务。
 * 通过建立系统 TUN 虚拟网卡，将流量交由 FlowTLS sing-box (libbox.aar) 核心处理，
 * 天然支持 FlowTLS h3 / udp 模式下的 protect(fd) 防回环与 Hysteria v1/v2。
 */
class LkzBoxVpnService : VpnService() {

    private var tunInterface: ParcelFileDescriptor? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopVpn()
                stopSelf()
            }
            ACTION_START -> {
                val configJson = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
                if (configJson.isNotBlank()) {
                    startVpn(configJson)
                }
            }
        }
        return START_STICKY
    }

    private fun startVpn(configJson: String) {
        stopVpn()
        val builder = Builder()
            .setSession("LkzBox")
            .setMtu(1400)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")

        // 排除本应用自身防止回环（与 FlowTLS sing-box protect(fd) 双重保障）
        runCatching { builder.addDisallowedApplication(packageName) }

        tunInterface = builder.establish()
        // TODO(libbox.aar): 集成 gomobile 产出的 Libbox.newService().start(configJson)
        // 并把 tunInterface?.fd 与 protect(fd) 回调传给 sing-box PlatformInterface。
    }

    private fun stopVpn() {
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
    }
}
