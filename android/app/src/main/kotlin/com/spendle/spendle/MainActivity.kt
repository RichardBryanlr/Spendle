package com.spendle.spendle

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Só na primeira vez: ao girar a tela o Android recria a tela com o
        // mesmo intent, e a fatura já tinha sido entregue.
        if (savedInstanceState == null) SharedBillFile.receive(this, intent, deliverNow = false)
    }

    override fun onResume() {
        super.onResume()
        // A tela de confirmação de uma atualização abre daqui, com o app na
        // frente (UpdateInstaller.kt).
        UpdateInstaller.onActivityResumed(this)
    }

    override fun onPause() {
        UpdateInstaller.onActivityPaused(this)
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        SharedBillFile.receive(this, intent, deliverNow = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Fatura do banco mandada pelo "Compartilhar" ou "Abrir com".
        val shared = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SharedBillFile.CHANNEL)
        SharedBillFile.channel = shared
        shared.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> result.success(SharedBillFile.take())
                else -> result.notImplemented()
            }
        }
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
                        // Copiar o APK para o instalador leva alguns segundos:
                        // fora da linha principal, para a tela não travar.
                        val main = Handler(Looper.getMainLooper())
                        Thread {
                            try {
                                UpdateInstaller.install(this, File(path))
                                main.post { result.success(null) }
                            } catch (e: Exception) {
                                main.post { result.error("install", e.message, null) }
                            }
                        }.start()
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
        SharedBillFile.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
