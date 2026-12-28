package com.lkzbox.lkzbox

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * LkzBox Android / Android TV 主入口 Activity。
 * 1. 启用 Edge-to-Edge 全透明状态栏与底部手势导航栏，彻底消除底部横条不沉浸黑框；
 * 2. 提供 MethodChannel("com.lkzbox/core")：startVpn / stopVpn / urlTest / getInstalledApps。
 */
class MainActivity : FlutterActivity() {

    private var pendingConfig: String? = null
    private var pendingPerAppEnabled: Boolean = false
    private var pendingPerAppPackages: ArrayList<String> = arrayListOf()
    private var pendingResult: MethodChannel.Result? = null
    private val ioExecutor = Executors.newCachedThreadPool()

    /**
     * 关键：显式使用 RenderMode.texture (FlutterTextureView) 替代默认 SurfaceView。
     * 在 HarmonyOS (鸿蒙兼容层) 与部分 Android 定制 ROM 上，独立硬件叠加层 SurfaceView
     * 在切入后台后会被系统销毁底图，导致多任务卡片纯黑、切回前台偶发无法重建 Surface 触发黑屏；
     * 改用 TextureView 融入普通 View 层级，后台快照清晰且恢复前台永不黑屏。
     */
    override fun getRenderMode(): RenderMode = RenderMode.texture

    override fun onCreate(savedInstanceState: Bundle?) {
        // 关键：在 super.onCreate 之前开启 Edge-to-Edge 沉浸，确保底部手势条与顶部状态栏完全透明融入主题背景
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        coreChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVpn" -> {
                        val config = call.argument<String>("config").orEmpty()
                        val perAppEnabled = call.argument<Boolean>("perAppEnabled") ?: false
                        val perAppPackages = ArrayList(call.argument<List<String>>("perAppPackages") ?: emptyList())
                        val prepareIntent = VpnService.prepare(this)
                        if (prepareIntent != null) {
                            pendingConfig = config
                            pendingPerAppEnabled = perAppEnabled
                            pendingPerAppPackages = perAppPackages
                            pendingResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(prepareIntent, REQ_VPN_PERMISSION)
                        } else {
                            dispatchStartVpnAndAwait(config, perAppEnabled, perAppPackages, result)
                        }
                    }
                    "stopVpn" -> {
                        val intent = Intent(this, LkzBoxVpnService::class.java).apply {
                            action = LkzBoxVpnService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(null)
                    }
                    "isVpnRunning" -> {
                        result.success(LkzBoxVpnService.isRunning)
                    }
                    "moveToBackground" -> {
                        // 主页左划/按返回键时平滑退回后台保活，不销毁 Activity 与 FlutterEngine，
                        // 彻底根治鸿蒙/Android 左划退出后再点图标打开黑屏与重载卡顿。
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    "urlTest" -> {
                        val config = call.argument<String>("config").orEmpty()
                        val testUrl = call.argument<String>("url") ?: "http://www.gstatic.com/generate_204"
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 8000
                        ioExecutor.execute {
                            val latency = invokeLibboxUrlTest(config, testUrl, timeoutMs)
                            runOnUiThread { result.success(latency) }
                        }
                    }
                    "batchUrlTest" -> {
                        val config = call.argument<String>("config").orEmpty()
                        val tagsCsv = call.argument<String>("tagsCsv").orEmpty()
                        val testUrl = call.argument<String>("url") ?: "http://www.gstatic.com/generate_204"
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 3500
                        val concurrency = call.argument<Int>("concurrency") ?: 12
                        val batchId = call.argument<String>("batchId").orEmpty()
                        ioExecutor.execute {
                            val jsonMap = invokeLibboxBatchUrlTest(config, tagsCsv, testUrl, timeoutMs, concurrency, batchId)
                            runOnUiThread { result.success(jsonMap) }
                        }
                    }
                    "getInstalledApps" -> {
                        ioExecutor.execute {
                            val apps = queryInstalledApps()
                            runOnUiThread { result.success(apps) }
                        }
                    }
                    "getDynamicSeedColor" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val accent = resources.getColor(android.R.color.system_accent1_200, theme)
                            result.success(accent)
                        } else {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 通过反射调用 gomobile 编译打入的 libbox.aar 中的 Libbox.urlTest，
     * 完整支持 Hy1 / Hy2 / TUIC / FlowTLS 三模真实协议握手测速，并输出详细错误日志。
     */
    private fun invokeLibboxUrlTest(configJson: String, testUrl: String, timeoutMs: Int): Int {
        return try {
            val clazz = Class.forName("com.lkzbox.core.libbox.Libbox")
            val method = clazz.getMethod(
                "urlTest",
                String::class.java,
                String::class.java,
                String::class.java,
                Long::class.javaPrimitiveType
            )
            val ms = method.invoke(null, configJson, "proxy", testUrl, timeoutMs.toLong()) as Number
            ms.toInt()
        } catch (t: Throwable) {
            val real = (t as? InvocationTargetException)?.targetException ?: t
            Log.e(TAG, "Libbox.urlTest failed: ${real.javaClass.simpleName}: ${real.message}", real)
            -1
        }
    }

    /**
     * 调用单实例并发批量测速 Libbox.batchUrlTestWithCallback，每测完 1 个节点立刻通过
     * onBatchTestResult 实时推送给 Flutter UI，不再等全部 40+ 节点测完才显示结果。
     */
    private fun invokeLibboxBatchUrlTest(
        configJson: String,
        tagsCsv: String,
        testUrl: String,
        timeoutMs: Int,
        concurrency: Int,
        batchId: String
    ): String {
        val collected = ConcurrentHashMap<String, Int>()
        return try {
            val clazz = Class.forName("com.lkzbox.core.libbox.Libbox")
            val cbIf = Class.forName("com.lkzbox.core.libbox.BatchTestCallback")
            val cbProxy = Proxy.newProxyInstance(
                cbIf.classLoader,
                arrayOf(cbIf)
            ) { proxy, method, args ->
                when (method.name) {
                    "onResult" -> {
                        val tag = args?.getOrNull(0)?.toString().orEmpty()
                        val ms = (args?.getOrNull(1) as? Number)?.toInt() ?: -1
                        if (tag.isNotEmpty()) {
                            collected[tag] = ms
                            mainHandler.post {
                                runCatching {
                                    coreChannel?.invokeMethod(
                                        "onBatchTestResult",
                                        mapOf("batchId" to batchId, "tag" to tag, "ms" to ms)
                                    )
                                }
                            }
                        }
                        null
                    }
                    "hashCode" -> System.identityHashCode(proxy)
                    "equals" -> (proxy === args?.firstOrNull())
                    "toString" -> "LkzBoxBatchTestCallback($batchId)"
                    else -> null
                }
            }
            val method = clazz.getMethod(
                "batchUrlTestWithCallback",
                String::class.java,
                String::class.java,
                String::class.java,
                Long::class.javaPrimitiveType,
                Long::class.javaPrimitiveType,
                cbIf
            )
            method.invoke(
                null,
                configJson,
                tagsCsv,
                testUrl,
                timeoutMs.toLong(),
                concurrency.toLong(),
                cbProxy
            )
            val sb = StringBuilder("{")
            var first = true
            for ((k, v) in collected) {
                if (!first) sb.append(',')
                first = false
                sb.append('"').append(k).append("\":").append(v)
            }
            sb.append('}').toString()
        } catch (t: Throwable) {
            val real = (t as? InvocationTargetException)?.targetException ?: t
            Log.e(TAG, "Libbox.batchUrlTestWithCallback failed: ${real.javaClass.simpleName}: ${real.message}", real)
            "{}"
        }
    }

    private fun queryInstalledApps(): List<Map<String, Any>> {
        val pm = packageManager
        val list = pm.getInstalledApplications(0)
        return list.mapNotNull { info ->
            if (info.packageName == packageName) return@mapNotNull null
            val isSystem = (info.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val label = runCatching { pm.getApplicationLabel(info).toString() }
                .getOrDefault(info.packageName)
            mapOf(
                "packageName" to info.packageName,
                "name" to label,
                "isSystem" to isSystem
            )
        }.sortedBy { (it["name"] as String).lowercase() }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN_PERMISSION) {
            val res = pendingResult
            val cfg = pendingConfig
            val perApp = pendingPerAppEnabled
            val pkgs = pendingPerAppPackages
            pendingResult = null
            pendingConfig = null
            if (resultCode == Activity.RESULT_OK && !cfg.isNullOrBlank()) {
                dispatchStartVpnAndAwait(cfg, perApp, pkgs, res)
            } else {
                res?.error("VPN_DENIED", "用户取消了 VPN 授权", null)
            }
        }
    }

    private fun dispatchStartVpnAndAwait(
        configJson: String,
        perAppEnabled: Boolean,
        perAppPackages: ArrayList<String>,
        result: MethodChannel.Result?
    ) {
        val latch = LkzBoxVpnService.prepareStartAwait()
        val intent = Intent(this, LkzBoxVpnService::class.java).apply {
            action = LkzBoxVpnService.ACTION_START
            putExtra(LkzBoxVpnService.EXTRA_CONFIG, configJson)
            putExtra(LkzBoxVpnService.EXTRA_PER_APP_ENABLED, perAppEnabled)
            putStringArrayListExtra(LkzBoxVpnService.EXTRA_PER_APP_PACKAGES, perAppPackages)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
        ioExecutor.execute {
            val err = LkzBoxVpnService.awaitStartResult(latch, timeoutSeconds = 8)
            runOnUiThread {
                if (err == null) {
                    result?.success(null)
                } else {
                    result?.error("VPN_START_FAILED", err, null)
                }
            }
        }
    }

    override fun onDestroy() {
        coreChannel = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "LkzBoxMainActivity"
        private const val CHANNEL = "com.lkzbox/core"
        private const val REQ_VPN_PERMISSION = 10086
        private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

        @Volatile
        var coreChannel: MethodChannel? = null

        /**
         * 将 Android 原生 VPN / libbox 日志实时推送至 Flutter 运行日志页，
         * 确保用户在手机端打开代理或排障时可直观看到每一步进展与报错详情。
         */
        fun emitLog(message: String) {
            Log.i(TAG, message)
            mainHandler.post {
                runCatching { coreChannel?.invokeMethod("onLog", message) }
            }
        }

        fun emitState(state: String) {
            mainHandler.post {
                runCatching { coreChannel?.invokeMethod("onStateChanged", state) }
            }
        }
    }
}
