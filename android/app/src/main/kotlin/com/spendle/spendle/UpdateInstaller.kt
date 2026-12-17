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
import java.lang.ref.WeakReference

/**
 * Instala uma versão nova do próprio Spendle a partir de um APK já baixado.
 *
 * Usa o PackageInstaller do Android em vez de abrir o arquivo no navegador.
 * No Android 12 ou mais novo, como o app está atualizando a si mesmo, ele
 * pede para instalar sem a tela de confirmação (USER_ACTION_NOT_REQUIRED).
 * Se o Android ainda quiser confirmação, a tela dele aparece normalmente.
 * O Android só aceita o APK se ele for assinado com a mesma chave do app
 * instalado, então um arquivo trocado no caminho é recusado.
 *
 * Xiaomi (MIUI e HyperOS, também Redmi e POCO):
 * - O sistema recusa a instalação sem confirmação de apps que não estão na
 *   lista da Xiaomi, com "INSTALL_FAILED_ABORTED: Permission denied", antes
 *   de mostrar qualquer tela. Nesses aparelhos o app pede logo a instalação
 *   com a tela de confirmação. Em outro aparelho que recuse do mesmo jeito,
 *   o app tenta de novo na hora com a tela e lembra disso para as próximas.
 * - Abrir uma tela a partir do BroadcastReceiver é bloqueado em silêncio
 *   quando falta a permissão da Xiaomi de "abrir janelas em segundo plano".
 *   Por isso a tela de confirmação é aberta pela própria tela do Spendle
 *   (MainActivity), que está na frente; se o app não estiver na frente, ela
 *   abre quando a pessoa voltar para ele.
 */
object UpdateInstaller {
    const val CHANNEL = "spendle/updater"
    private const val ACTION_STATUS = "com.spendle.spendle.UPDATE_STATUS"
    const val EXTRA_APK = "com.spendle.spendle.UPDATE_APK"
    const val EXTRA_SILENT = "com.spendle.spendle.UPDATE_SILENT"
    private const val PREFS = "spendle_updater"
    private const val KEY_NEEDS_CONFIRM = "needsConfirm"

    @Volatile
    var channel: MethodChannel? = null

    /** A tela do Spendle quando está na frente (entre onResume e onPause). */
    private var resumed: WeakReference<Activity>? = null

    /** Tela de confirmação do Android esperando o app voltar para a frente. */
    private var pendingConfirm: Intent? = null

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

    /** Aparelho da Xiaomi (inclui Redmi e POCO, que saem como Xiaomi). */
    fun isXiaomi(): Boolean = listOf(Build.MANUFACTURER, Build.BRAND).any {
        it.equals("Xiaomi", ignoreCase = true) ||
            it.equals("Redmi", ignoreCase = true) ||
            it.equals("POCO", ignoreCase = true)
    }

    /** Este aparelho precisa da tela de confirmação para atualizar? */
    private fun needsConfirm(context: Context): Boolean =
        isXiaomi() ||
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getBoolean(KEY_NEEDS_CONFIRM, false)

    private fun rememberNeedsConfirm(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(KEY_NEEDS_CONFIRM, true).apply()
    }

    /**
     * Entrega o APK ao instalador. [forceConfirm] pede a tela de
     * confirmação mesmo onde o app costuma instalar sem ela.
     */
    fun install(context: Context, apk: File, forceConfirm: Boolean = false) {
        require(apk.isFile && apk.length() > 0) { "APK não encontrado" }
        val app = context.applicationContext
        val installer = app.packageManager.packageInstaller
        // Uma tentativa anterior que ficou parada (tela fechada sem resposta)
        // não pode atrapalhar esta.
        for (old in installer.mySessions) {
            try {
                installer.abandonSession(old.sessionId)
            } catch (_: Exception) {
            }
        }
        val silent = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            !forceConfirm && !needsConfirm(app)
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        params.setAppPackageName(app.packageName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(
                if (silent) {
                    PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                } else {
                    PackageInstaller.SessionParams.USER_ACTION_REQUIRED
                },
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
                val intent = Intent(app, UpdateStatusReceiver::class.java)
                    .setAction(ACTION_STATUS)
                    .putExtra(EXTRA_APK, apk.absolutePath)
                    .putExtra(EXTRA_SILENT, silent)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_MUTABLE
                    } else {
                        0
                    }
                val pending = PendingIntent.getBroadcast(app, sessionId, intent, flags)
                session.commit(pending.intentSender)
            }
        } catch (e: Exception) {
            installer.abandonSession(sessionId)
            throw e
        }
    }

    /**
     * O instalador sem confirmação foi recusado antes de mostrar qualquer
     * tela: lembra e tenta de novo, na hora, com a tela de confirmação.
     * Devolve false se nem deu para tentar de novo.
     */
    fun retryWithConfirmation(context: Context, apkPath: String?): Boolean {
        rememberNeedsConfirm(context)
        val apk = apkPath?.let(::File) ?: return false
        return try {
            install(context, apk, forceConfirm = true)
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Mostra a tela de confirmação do Android a partir da tela do Spendle. */
    fun showConfirmation(confirm: Intent) {
        val activity = resumed?.get()
        if (activity != null && !activity.isFinishing) {
            try {
                activity.startActivity(confirm)
                return
            } catch (_: Exception) {
            }
        }
        // O app não está na frente: abre quando a pessoa voltar para ele.
        pendingConfirm = confirm
    }

    fun onActivityResumed(activity: Activity) {
        resumed = WeakReference(activity)
        val confirm = pendingConfirm ?: return
        pendingConfirm = null
        try {
            activity.startActivity(confirm)
        } catch (_: Exception) {
        }
    }

    fun onActivityPaused(activity: Activity) {
        if (resumed?.get() === activity) resumed = null
    }

    fun report(status: String, message: String? = null, code: Int? = null) {
        Handler(Looper.getMainLooper()).post {
            channel?.invokeMethod(
                "installStatus",
                mapOf("status" to status, "message" to message, "code" to code),
            )
        }
    }
}

/** Recebe do Android o resultado da instalação e avisa o Flutter. */
class UpdateStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm == null) {
                    UpdateInstaller.report("failure", "Tela de confirmação ausente", status)
                    return
                }
                Handler(Looper.getMainLooper()).post {
                    UpdateInstaller.showConfirmation(confirm)
                }
                UpdateInstaller.report("pending_user_action")
            }
            PackageInstaller.STATUS_SUCCESS -> UpdateInstaller.report("success")
            else -> {
                // Sem tela nenhuma ainda, então não foi a pessoa que cancelou:
                // o sistema (MIUI/HyperOS) recusou instalar sem confirmação.
                val silent = intent.getBooleanExtra(UpdateInstaller.EXTRA_SILENT, false)
                if (status == PackageInstaller.STATUS_FAILURE_ABORTED && silent) {
                    // Copiar o APK de novo leva alguns segundos: fora da linha
                    // principal, para a tela não travar.
                    val done = goAsync()
                    val apk = intent.getStringExtra(UpdateInstaller.EXTRA_APK)
                    Thread {
                        try {
                            if (!UpdateInstaller.retryWithConfirmation(context, apk)) {
                                UpdateInstaller.report("failure", message ?: "status $status", status)
                            }
                        } finally {
                            done.finish()
                        }
                    }.start()
                    return
                }
                UpdateInstaller.report("failure", message ?: "status $status", status)
            }
        }
    }
}
