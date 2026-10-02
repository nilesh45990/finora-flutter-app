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
        if (messages.isEmpty()) {
            FinancialSmsSync.recordSuccessfulSync(applicationContext, 0, 0)
            return Result.success()
        }
        return try {
            var reviewCount = 0
            messages.chunked(batchSize).forEach { batch ->
                val upload = upload(apiBase, token, deviceId, batch)
                when (upload.status) {
                    in 200..299 -> reviewCount += upload.reviewCount
                    401 -> {
                        FinancialSmsSync.disableAfterAuthorizationFailure(applicationContext)
                        return Result.failure()
                    }
                    in 500..599 -> return Result.retry()
                    else -> return Result.failure()
                }
            }
            if (inputData.getBoolean(notifyReviewKey, false) && reviewCount > 0) {
                FinancialSmsNotification.show(
                    applicationContext,
                    reviewCount
                )
            }
            FinancialSmsSync.recordSuccessfulSync(applicationContext, messages.size, reviewCount)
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

    private fun upload(apiBase: String, token: String, deviceId: String, messages: List<SmsUpload>): UploadResult {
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
            val responseBody = (if (status in 200..299) connection.inputStream else connection.errorStream)
                ?.bufferedReader()
                ?.use { it.readText() }
                .orEmpty()
            return UploadResult(status, reviewCount(responseBody))
        } finally {
            connection.disconnect()
        }
    }

    private fun reviewCount(responseBody: String): Int = try {
        val summary = JSONObject(responseBody).optJSONObject("data")?.optJSONObject("summary")
        (summary?.optInt("drafted") ?: 0) + (summary?.optInt("needs_review") ?: 0)
    } catch (_: Exception) {
        0
    }

    private data class SmsUpload(
        val clientMessageId: String,
        val sender: String,
        val receivedAt: Long,
        val body: String
    )

    private data class UploadResult(val status: Int, val reviewCount: Int)

    companion object {
        const val notifyReviewKey = "notify_review"
        private const val syncWindowDays = 7L
        private const val messageLimit = 200
        private const val batchSize = 50
        private const val connectTimeoutMs = 15_000
        private const val readTimeoutMs = 20_000
    }
}
