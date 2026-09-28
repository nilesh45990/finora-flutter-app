package com.finora.finora_app

import android.content.Context
import android.database.Cursor
import android.provider.Telephony
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

class FinancialSmsSyncWorker(context: Context, parameters: WorkerParameters) : Worker(context, parameters) {
    override fun doWork(): Result {
        if (!FinancialSmsSync.isEnabled(applicationContext) || !FinancialSmsSync.hasRequiredPermissions(applicationContext)) {
            return Result.success()
        }
        val apiBase = FinancialSmsSync.apiBase(applicationContext) ?: return Result.failure()
        val token = FinancialSmsSync.token(applicationContext) ?: return Result.failure()
        val deviceId = FinancialSmsSync.deviceId(applicationContext) ?: return Result.failure()
        val messages = readRecentMessages()
        if (messages.isEmpty()) return Result.success()
        return try {
            messages.chunked(batchSize).forEach { batch ->
                when (upload(apiBase, token, deviceId, batch)) {
                    in 200..299 -> Unit
                    401 -> {
                        FinancialSmsSync.disableAfterAuthorizationFailure(applicationContext)
                        return Result.failure()
                    }
                    in 500..599 -> return Result.retry()
                    else -> return Result.failure()
                }
            }
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }

    private fun readRecentMessages(): List<SmsUpload> {
        val since = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(syncWindowDays)
        val messages = mutableListOf<SmsUpload>()
        var cursor: Cursor? = null
        try {
            cursor = applicationContext.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.DATE, Telephony.Sms.BODY),
                "${Telephony.Sms.DATE} >= ?",
                arrayOf(since.toString()),
                "${Telephony.Sms.DATE} DESC"
            )
            if (cursor != null) {
                val idIndex = cursor.getColumnIndexOrThrow(Telephony.Sms._ID)
                val addressIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
                val dateIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.DATE)
                val bodyIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.BODY)
                while (cursor.moveToNext() && messages.size < messageLimit) {
                    val body = cursor.getString(bodyIndex)?.trim().orEmpty()
                    if (!FinancialSmsSync.isProbableFinancialMessage(body)) continue
                    messages.add(
                        SmsUpload(
                            cursor.getString(idIndex),
                            cursor.getString(addressIndex) ?: "Unknown",
                            cursor.getLong(dateIndex),
                            body
                        )
                    )
                }
            }
        } finally {
            cursor?.close()
        }
        return messages
    }

    private fun upload(apiBase: String, token: String, deviceId: String, messages: List<SmsUpload>): Int {
        val payload = JSONObject().put("device_id", deviceId).put(
            "messages",
            JSONArray().apply {
                messages.forEach { message ->
                    put(
                        JSONObject()
                            .put("client_message_id", message.clientMessageId.take(100))
                            .put("sender", message.sender.take(80))
                            .put("received_at", message.receivedAt)
                            .put("body", message.body.take(1000))
                    )
                }
            }
        )
        val connection = URL("$apiBase/api/v1/message-imports/batches").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = connectTimeoutMs
            connection.readTimeout = readTimeoutMs
            connection.doOutput = true
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Content-Type", "application/json")
            connection.outputStream.use { it.write(payload.toString().toByteArray(Charsets.UTF_8)) }
            val status = connection.responseCode
            (if (status in 200..299) connection.inputStream else connection.errorStream)?.close()
            return status
        } finally {
            connection.disconnect()
        }
    }

    private data class SmsUpload(
        val clientMessageId: String,
        val sender: String,
        val receivedAt: Long,
        val body: String
    )

    companion object {
        private const val syncWindowDays = 7L
        private const val messageLimit = 200
        private const val batchSize = 50
        private const val connectTimeoutMs = 15_000
        private const val readTimeoutMs = 20_000
    }
}
