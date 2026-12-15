package com.example.flutter_client

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 处理系统「分享到 notPad」和桌面快捷方式，转交给 Flutter：
 * - getInitialIntent：冷启动时的意图
 * - onIntent：应用运行中收到的新意图
 * 载荷：{ "action": "share" | "shortcut", "text": String?, "subject": String?, "target": String? }
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pending: Map<String, String?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pending = parse(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notpad/intent").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialIntent" -> {
                        result.success(pending)
                        pending = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = parse(intent) ?: return
        channel?.invokeMethod("onIntent", payload)
    }

    private fun parse(intent: Intent?): Map<String, String?>? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_SEND -> {
                if (intent.type?.startsWith("text/") != true) return null
                val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
                mapOf(
                    "action" to "share",
                    "text" to text,
                    "subject" to intent.getStringExtra(Intent.EXTRA_SUBJECT),
                )
            }
            Intent.ACTION_VIEW -> {
                val data = intent.data ?: return null
                if (data.scheme != "notpad") return null
                mapOf("action" to "shortcut", "target" to data.host)
            }
            else -> null
        }
    }
}
