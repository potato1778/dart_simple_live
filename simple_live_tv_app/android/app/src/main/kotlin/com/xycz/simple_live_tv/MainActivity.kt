package com.xycz.simple_live_tv

import android.annotation.SuppressLint
import android.os.Handler
import android.os.Looper
import android.webkit.WebView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray

class MainActivity: FlutterActivity() {
    private var jsWebView: WebView? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    @SuppressLint("SetJavaScriptEnabled")
    private fun getOrCreateJsWebView(): WebView {
        var wv = jsWebView
        if (wv == null) {
            wv = WebView(applicationContext).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = false
                settings.blockNetworkImage = true
                settings.loadsImagesAutomatically = false
            }
            jsWebView = wv
        }
        return wv
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "simple_live_tv/js_eval"
        ).setMethodCallHandler { call, result ->
            if (call.method == "eval") {
                val script = call.argument<String>("script") ?: ""
                mainHandler.post {
                    try {
                        val wv = getOrCreateJsWebView()
                        wv.evaluateJavascript(script) { raw ->
                            try {
                                if (raw == null || raw == "null") {
                                    result.success("")
                                } else {
                                    val decoded = JSONArray("[$raw]").optString(0, "")
                                    result.success(decoded)
                                }
                            } catch (e: Exception) {
                                result.error("JS_DECODE_ERROR", e.message, null)
                            }
                        }
                    } catch (e: Exception) {
                        result.error("JS_EVAL_ERROR", e.message, null)
                    }
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        jsWebView?.destroy()
        jsWebView = null
        super.onDestroy()
    }
}
