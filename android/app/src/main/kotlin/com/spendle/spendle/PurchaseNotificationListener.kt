package com.spendle.spendle

import android.app.Activity
import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Recebe as notificações do celular para o Spendle montar as despesas das
 * compras aprovadas nos apps de banco.
 *
 * O Android só liga este serviço depois que o usuário dá ao Spendle o
 * "Acesso a notificações" nas configurações. Mesmo assim, ele não guarda
 * nada enquanto a leitura estiver desligada no app ([PREF_ENABLED]) e
 * ignora qualquer app que não esteja na lista de bancos passada pelo app.
 *
 * Das notificações dos bancos, guarda só as que falam de compra e têm um
 * valor em reais, num arquivo dentro do app (fora do backup). O app lê e
 * apaga o arquivo quando é aberto ([drain]). Nada é mandado para a internet.
 *
 * Se o serviço ficar parado (o Android o desliga ao atualizar o app ou para
 * poupar bateria), as compras que chegarem nesse meio-tempo não se perdem
 * enquanto a notificação estiver na barra: ao ligar de novo, e cada vez que o
 * app é aberto, o serviço lê as notificações que estão lá.
 */
class PurchaseNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) keep(this, sbn)
    }

    // Ligado (de novo) pelo Android: depois de atualizar o app, reiniciar o
    // celular ou o sistema matar o serviço. As compras que chegaram enquanto
    // ele estava parado e ainda estão na barra de notificações entram agora.
    override fun onListenerConnected() {
        instance = this
        scanActive()
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
        // Pede para o Android ligar o serviço de novo em vez de esperar o
        // próximo reinício do celular.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                NotificationListenerService.requestRebind(
                    ComponentName(this, PurchaseNotificationListener::class.java),
                )
            } catch (e: Exception) {
                // Sem acesso: o app avisa na tela das notificações.
            }
        }
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    /** Guarda as compras das notificações que ainda estão na barra. */
    fun scanActive() {
        try {
            for (sbn in activeNotifications ?: return) keep(this, sbn)
        } catch (e: Exception) {
            // O Android recusa enquanto o serviço não está ligado.
        }
    }

    companion object {
        const val CHANNEL = "spendle/notifications"
        private const val PREFS = "spendle_notifications"
        private const val PREF_ENABLED = "enabled"
        private const val PREF_PACKAGES = "packages"
        private const val INBOX = "notification_inbox.json"
        private const val MAX_ITEMS = 200
        private const val MAX_TEXT = 600
        private const val RESTART_EVERY_MS = 60_000L
        private val lock = Any()

        /** O serviço ligado agora, se estiver. */
        @Volatile
        private var instance: PurchaseNotificationListener? = null

        /**
         * Guarda a notificação se for de um banco da lista e falar de compra.
         * A mesma notificação lida duas vezes (postada e depois achada na
         * barra) não se repete: o app ignora a compra que já viu.
         */
        private fun keep(service: PurchaseNotificationListener, sbn: StatusBarNotification) {
            val context: Context = service
            try {
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                if (!prefs.getBoolean(PREF_ENABLED, false)) return
                val packages = prefs.getStringSet(PREF_PACKAGES, emptySet()) ?: emptySet()
                if (sbn.packageName !in packages) return
                // Resumo de um grupo de notificações: as de dentro chegam
                // sozinhas. Mas há app que marca como resumo a notificação
                // única, sem nenhuma dentro: essa é lida.
                if ((sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0 &&
                    hasChildren(service, sbn)
                ) {
                    return
                }

                val extras = sbn.notification.extras ?: return
                val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
                val text = (
                    extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                        ?: extras.getCharSequence(Notification.EXTRA_TEXT)
                    )?.toString() ?: ""
                val all = "$title $text".lowercase()
                if (!all.contains("compr") || !all.contains("r$")) return

                append(
                    context,
                    JSONObject()
                        .put("package", sbn.packageName)
                        .put("title", title.take(MAX_TEXT))
                        .put("text", text.take(MAX_TEXT))
                        .put("postedAt", sbn.postTime),
                )
            } catch (e: Exception) {
                // Uma notificação estranha nunca pode derrubar o serviço.
            }
        }

        /** O grupo do resumo [summary] tem outras notificações na barra. */
        private fun hasChildren(
            service: PurchaseNotificationListener,
            summary: StatusBarNotification,
        ): Boolean = try {
            (service.activeNotifications ?: emptyArray()).any {
                it.packageName == summary.packageName &&
                    it.groupKey == summary.groupKey &&
                    it.key != summary.key &&
                    (it.notification.flags and Notification.FLAG_GROUP_SUMMARY) == 0
            }
        } catch (e: Exception) {
            true
        }

        /** Última vez que o app tentou religar o serviço. */
        @Volatile
        private var lastRestart = 0L

        /**
         * Antes de o app buscar as compras: com o serviço ligado, lê de novo
         * as notificações que estão na barra (pega a compra que chegou com o
         * serviço parado). Com o serviço parado mas o acesso dado, religa o
         * serviço; ao ligar, ele lê a barra sozinho e o app busca de novo
         * logo depois.
         */
        private fun catchUp(context: Context) {
            val running = instance
            if (running != null) {
                running.scanActive()
                return
            }
            if (!hasAccess(context)) return
            val now = System.currentTimeMillis()
            if (now - lastRestart < RESTART_EVERY_MS) return
            lastRestart = now
            val component = ComponentName(context, PurchaseNotificationListener::class.java)
            // O requestRebind só religa um serviço que pediu para se desligar.
            // Para o que o Android parou sozinho, desligar e ligar o serviço no
            // app faz o Android ligá-lo de novo (o acesso dado continua).
            try {
                val pm = context.packageManager
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP,
                )
            } catch (e: Exception) {
                // Segue para o pedido normal abaixo.
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    NotificationListenerService.requestRebind(component)
                } catch (e: Exception) {
                    // O Android pode recusar; a próxima abertura tenta de novo.
                }
            }
        }

        private fun inbox(context: Context) = File(context.noBackupFilesDir, INBOX)

        private fun read(context: Context): JSONArray {
            val file = inbox(context)
            if (!file.isFile) return JSONArray()
            return try {
                JSONArray(file.readText())
            } catch (e: Exception) {
                JSONArray()
            }
        }

        private fun append(context: Context, item: JSONObject) {
            synchronized(lock) {
                val list = read(context)
                // A mesma notificação pode ser postada de novo (atualizada).
                for (i in 0 until list.length()) {
                    val old = list.optJSONObject(i) ?: continue
                    if (old.optString("package") == item.optString("package") &&
                        old.optString("text") == item.optString("text") &&
                        old.optString("title") == item.optString("title")
                    ) {
                        return
                    }
                }
                list.put(item)
                // Guarda só as mais novas, se o app ficar muito tempo fechado.
                val start = maxOf(0, list.length() - MAX_ITEMS)
                val trimmed = JSONArray()
                for (i in start until list.length()) trimmed.put(list.get(i))
                inbox(context).writeText(trimmed.toString())
            }
        }

        /** Devolve as notificações guardadas e apaga o arquivo. */
        fun drain(context: Context): List<Map<String, Any>> {
            catchUp(context)
            synchronized(lock) {
                val list = read(context)
                inbox(context).delete()
                val out = ArrayList<Map<String, Any>>()
                for (i in 0 until list.length()) {
                    val o = list.optJSONObject(i) ?: continue
                    out.add(
                        mapOf(
                            "package" to o.optString("package"),
                            "title" to o.optString("title"),
                            "text" to o.optString("text"),
                            "postedAt" to o.optLong("postedAt"),
                        ),
                    )
                }
                return out
            }
        }

        fun configure(context: Context, enabled: Boolean, packages: List<String>) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean(PREF_ENABLED, enabled)
                .putStringSet(PREF_PACKAGES, packages.toSet())
                .apply()
            if (!enabled) {
                synchronized(lock) { inbox(context).delete() }
            }
        }

        fun hasAccess(context: Context): Boolean {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val mine = ComponentName(context, PurchaseNotificationListener::class.java)
            return flat.split(":").any {
                ComponentName.unflattenFromString(it) == mine
            }
        }

        /** Abre a tela do Android onde se dá o acesso, já no Spendle se der. */
        fun openAccessSettings(activity: Activity) {
            val component = ComponentName(activity, PurchaseNotificationListener::class.java)
            val detail = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                    .putExtra(
                        Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                        component.flattenToString(),
                    )
            } else {
                null
            }
            try {
                activity.startActivity(
                    detail ?: Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS),
                )
            } catch (e: Exception) {
                activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            }
        }
    }
}
