package com.spendle.spendle

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Instala uma versão nova do próprio Spendle a partir de um APK já baixado.
 *
 * Usa o PackageInstaller do Android em vez de abrir o arquivo no navegador.
 * No Android 12 ou mais novo, como o app está atualizando a si mesmo, ele
 * pede para instalar sem a tela de confirmação (USER_ACTION_NOT_REQUIRED).
 * Se o Android ainda quiser confirmação, a tela dele aparece normalmente.
 * O Android só aceita o APK se ele for assinado com a mesma chave do app
 * instalado, então um arquivo trocado no caminho é recusado.
 */
object UpdateInstaller {
    const val CHANNEL = "spendle/updater"
    private const val ACTION_STATUS = "com.spendle.spendle.UPDATE_STATUS"

    @Volatile
    var channel: MethodChannel? = null

    fun canInstall(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    /** Abre a tela "Instalar apps desconhecidos" já no Spendle. */
    fun openInstallPermission(activity: Activity) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}"),
            )
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS)
        }
        activity.startActivity(intent)
    }

    fun install(context: Context, apk: File) {
        require(apk.isFile && apk.length() > 0) { "APK não encontrado" }
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        params.setAppPackageName(context.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(
                PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED,
            )
        }
        val sessionId = installer.createSession(params)
        try {
            installer.openSession(sessionId).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite("spendle.apk", 0, apk.length()).use { output ->
                        input.copyTo(output)
                        session.fsync(output)
                    }
                }
                val intent = Intent(context, UpdateStatusReceiver::class.java)
                    .setAction(ACTION_STATUS)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_MUTABLE
                    } else {
                        0
                    }
                val pending = PendingIntent.getBroadcast(context, sessionId, intent, flags)
                session.commit(pending.intentSender)
            }
        } catch (e: Exception) {
            installer.abandonSession(sessionId)
            throw e
        }
    }

    fun report(status: String, message: String? = null) {
        Handler(Looper.getMainLooper()).post {
            channel?.invokeMethod(
                "installStatus",
                mapOf("status" to status, "message" to message),
            )
        }
    }
}

/** Recebe do Android o resultado da instalação e avisa o Flutter. */
class UpdateStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm != null) {
                    confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(confirm)
                }
                UpdateInstaller.report("pending_user_action")
            }
            PackageInstaller.STATUS_SUCCESS -> UpdateInstaller.report("success")
            else -> UpdateInstaller.report(
                "failure",
                intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
                    ?: "status $status",
            )
        }
    }
}
