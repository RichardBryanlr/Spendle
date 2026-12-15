package com.spendle.spendle

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UpdateInstaller.CHANNEL)
        UpdateInstaller.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updatesDir" -> {
                    val dir = File(cacheDir, "updates").apply { mkdirs() }
                    result.success(dir.absolutePath)
                }
                "canInstall" -> result.success(UpdateInstaller.canInstall(this))
                "openInstallPermission" -> {
                    UpdateInstaller.openInstallPermission(this)
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("args", "Caminho do APK faltando", null)
                    } else {
                        try {
                            UpdateInstaller.install(this, File(path))
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("install", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Compras pelas notificações dos bancos (PurchaseNotificationListener).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PurchaseNotificationListener.CHANNEL,
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "hasAccess" -> result.success(PurchaseNotificationListener.hasAccess(this))
                    "openAccessSettings" -> {
                        PurchaseNotificationListener.openAccessSettings(this)
                        result.success(null)
                    }
                    "configure" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        PurchaseNotificationListener.configure(this, enabled, packages)
                        result.success(null)
                    }
                    "drain" -> result.success(PurchaseNotificationListener.drain(this))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("notifications", e.message, null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        UpdateInstaller.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
