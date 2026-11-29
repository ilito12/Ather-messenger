package com.ather.messenger

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var vpnChannel: MethodChannel? = null
    private var pendingShare: Map<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ather/share")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShare" -> {
                    result.success(pendingShare ?: extractShare(intent))
                    pendingShare = null
                }
                else -> result.notImplemented()
            }
        }

        // SYS//: VPN detection without a broken third-party plugin.
        vpnChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ather/vpn")
        vpnChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isVpnActive" -> result.success(isVpnActive())
                else -> result.notImplemented()
            }
        }

        pendingShare = extractShare(intent)
    }

    /** True when any active network uses the VPN transport. */
    private fun isVpnActive(): Boolean {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val networks = cm.allNetworks
                for (network in networks) {
                    val caps = cm.getNetworkCapabilities(network) ?: continue
                    if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return true
                }
                false
            } else {
                @Suppress("DEPRECATION")
                val active = cm.activeNetworkInfo ?: return false
                active.type == ConnectivityManager.TYPE_VPN
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val data = extractShare(intent) ?: return
        channel?.invokeMethod("onShare", data)
    }

    @Suppress("DEPRECATION")
    private fun extractShare(intent: Intent?): Map<String, Any?>? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null

        val mime = intent.type ?: "text/plain"
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)

        var path: String? = null
        if (uri != null) {
            try {
                val ext = when {
                    mime.contains("pdf") -> "pdf"
                    mime.startsWith("image/") -> mime.substringAfter("/", "png")
                    else -> "bin"
                }
                val file = File(cacheDir, "share_${System.currentTimeMillis()}.$ext")
                contentResolver.openInputStream(uri)?.use { input ->
                    file.outputStream().use { output -> input.copyTo(output) }
                }
                if (file.length() > 0) path = file.absolutePath
            } catch (_: Exception) {
                path = null
            }
        }

        if (text == null && path == null) return null
        return mapOf("type" to mime, "text" to text, "path" to path)
    }
}
