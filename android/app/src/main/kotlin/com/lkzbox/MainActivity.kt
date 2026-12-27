package com.lkzbox

import android.app.Activity
import android.content.Intent
import android.net.VpnService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * LkzBox Android / Android TV 主入口 Activity。
 * 注册 MethodChannel("com.lkzbox/core")，承接 Flutter 层的 startVpn / stopVpn 调用，
 * 并在首次启动 VPN 时自动申请系统 VpnService 授权。
 */
class MainActivity : FlutterActivity() {

    private var pendingConfig: String? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVpn" -> {
                        val config = call.argument<String>("config").orEmpty()
                        val prepareIntent = VpnService.prepare(this)
                        if (prepareIntent != null) {
                            pendingConfig = config
                            pendingResult = result
                            startActivityForResult(prepareIntent, REQ_VPN_PERMISSION)
                        } else {
                            dispatchStartVpn(config)
                            result.success(null)
                        }
                    }
                    "stopVpn" -> {
                        val intent = Intent(this, LkzBoxVpnService::class.java).apply {
                            action = LkzBoxVpnService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN_PERMISSION) {
            val res = pendingResult
            val cfg = pendingConfig
            pendingResult = null
            pendingConfig = null
            if (resultCode == Activity.RESULT_OK && !cfg.isNullOrBlank()) {
                dispatchStartVpn(cfg)
                res?.success(null)
            } else {
                res?.error("VPN_DENIED", "用户取消了 VPN 授权", null)
            }
        }
    }

    private fun dispatchStartVpn(configJson: String) {
        val intent = Intent(this, LkzBoxVpnService::class.java).apply {
            action = LkzBoxVpnService.ACTION_START
            putExtra(LkzBoxVpnService.EXTRA_CONFIG, configJson)
        }
        startService(intent)
    }

    companion object {
        private const val CHANNEL = "com.lkzbox/core"
        private const val REQ_VPN_PERMISSION = 10086
    }
}
