package com.spendle.spendle

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel

/**
 * Arquivo da fatura (CSV ou OFX) mandado ao Spendle pelo "Compartilhar" do
 * app do banco, ou pelo "Abrir com". O arquivo é lido na hora (o acesso ao
 * link dele acaba quando a tela fecha) e fica na memória até o Flutter
 * buscar com "take". Nada vai para a internet.
 */
object SharedBillFile {
    const val CHANNEL = "spendle/shared_file"

    /** Uma fatura tem poucos KB; isso evita ler um arquivo enorme por engano. */
    private const val MAX_BYTES = 5 * 1024 * 1024

    var channel: MethodChannel? = null
    private var pending: Map<String, Any>? = null

    /**
     * Lê o arquivo do [intent]. Com [deliverNow] (app já aberto), manda
     * direto para o Flutter; senão guarda até o Flutter pedir com "take"
     * (na abertura, o Dart ainda não está ouvindo o canal).
     */
    fun receive(activity: Activity, intent: Intent?, deliverNow: Boolean) {
        if (intent == null) return
        val file = try {
            read(activity, intent)
        } catch (e: Exception) {
            null
        } ?: return
        // Não entrega de novo se a tela for recriada.
        intent.action = Intent.ACTION_MAIN
        val ch = channel
        if (deliverNow && ch != null) {
            ch.invokeMethod("fileShared", file)
        } else {
            pending = file
        }
    }

    fun take(): Map<String, Any>? {
        val file = pending
        pending = null
        return file
    }

    private fun read(activity: Activity, intent: Intent): Map<String, Any>? {
        val uri: Uri? = when (intent.action) {
            Intent.ACTION_SEND -> streamOf(intent)
            // Só arquivos (content://). O link da volta do login com Google
            // também chega como VIEW e não é uma fatura.
            Intent.ACTION_VIEW -> intent.data?.takeIf { it.scheme == "content" }
            else -> null
        }
        if (uri == null) return null
        val resolver = activity.contentResolver
        var name = uri.lastPathSegment ?: "fatura"
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (i >= 0) c.getString(i)?.let { name = it }
            }
        }
        val bytes = resolver.openInputStream(uri)?.use { input ->
            val out = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                out.write(buffer, 0, n)
                if (out.size() > MAX_BYTES) return null
            }
            out.toByteArray()
        } ?: return null
        if (bytes.isEmpty()) return null
        return mapOf("name" to name, "bytes" to bytes)
    }

    @Suppress("DEPRECATION")
    private fun streamOf(intent: Intent): Uri? =
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }
}
