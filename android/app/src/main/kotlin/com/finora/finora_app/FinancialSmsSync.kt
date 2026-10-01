package com.finora.finora_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import java.util.concurrent.TimeUnit

object FinancialSmsSync {
    private const val preferencesName = "finora_message_sync"
    private const val enabledKey = "automatic_sync_enabled"
    private const val apiBaseKey = "api_base"
    private const val tokenKey = "auth_token"
    private const val deviceIdKey = "device_id"
    private const val periodicWorkName = "finora_financial_sms_catch_up"
    private const val workTag = "finora_financial_sms_sync"
    private const val periodicHours = 6L

    fun isEnabled(context: Context): Boolean = preferences(context).getBoolean(enabledKey, false)

    fun configure(context: Context, enabled: Boolean, apiBase: String?, token: String?, deviceId: String?) {
        if (!enabled) {
            preferences(context).edit()
                .putBoolean(enabledKey, false)
                .remove(apiBaseKey)
                .remove(tokenKey)
                .remove(deviceIdKey)
                .apply()
            WorkManager.getInstance(context).cancelAllWorkByTag(workTag)
            return
        }
        require(!apiBase.isNullOrBlank() && !token.isNullOrBlank() && !deviceId.isNullOrBlank())
        preferences(context).edit()
            .putBoolean(enabledKey, true)
            .putString(apiBaseKey, apiBase.trimEnd('/'))
            .putString(tokenKey, token)
            .putString(deviceIdKey, deviceId)
            .apply()
        schedulePeriodic(context)
        enqueueCatchUp(context)
    }

    fun apiBase(context: Context): String? = preferences(context).getString(apiBaseKey, null)
    fun token(context: Context): String? = preferences(context).getString(tokenKey, null)
    fun deviceId(context: Context): String? = preferences(context).getString(deviceIdKey, null)

    fun disableAfterAuthorizationFailure(context: Context) {
        preferences(context).edit()
            .putBoolean(enabledKey, false)
            .remove(apiBaseKey)
            .remove(tokenKey)
            .remove(deviceIdKey)
            .apply()
        WorkManager.getInstance(context).cancelAllWorkByTag(workTag)
    }

    fun enqueueIncoming(context: Context, body: String) {
        if (!isEnabled(context) || !isProbableFinancialMessage(body)) return
        val request = OneTimeWorkRequestBuilder<FinancialSmsSyncWorker>()
            .setInputData(
                workDataOf(
                    FinancialSmsSyncWorker.notifyReviewKey to true,
                    FinancialSmsSyncWorker.notificationBodyKey to body.take(1000)
                )
            )
            .setInitialDelay(2, TimeUnit.SECONDS)
            .setConstraints(networkConstraints())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .addTag(workTag)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            "finora_financial_sms_immediate",
            ExistingWorkPolicy.REPLACE,
            request
        )
    }

    fun isProbableFinancialMessage(body: String): Boolean {
        val text = body.lowercase()
        val hasCurrency = text.contains("₹") || Regex("\\b(?:rs\\.?|inr)\\s*[0-9]").containsMatchIn(text)
        val hasPosting = Regex("\\b(?:debited|credited|deposited|spent|paid|purchase|withdrawn|received|refund|reversal|cashback|sent|transferred|charged|deducted|processed|successful|installment|instalment|premium|dividend|interest|cash deposit|transaction of|txn of)\\b").containsMatchIn(text)
        val hasAccountPosting = Regex("\\b(?:a/c|acct|account)\\b.{0,40}\\b(?:cr|dr)(?:ed)? by\\b").containsMatchIn(text)
        val isSensitiveOrNonPosting = Regex("\\b(?:otp|one[ -]?time password|verification code|promotional|offer|declined|failed|unsuccessful|insufficient|pre[- ]?debit|will be debited|scheduled (?:debit|payment)|due for payment|due date|amount due|bill(?: is)? pending|pending bill|overdue bill|payment reminder|service disconnection|services? will be barred|ensure sufficient funds?|clear your bill|ignore if already paid|collect request|payment request|requested you to pay|transaction (?:initiated|pending|processing)|refund (?:initiated|pending)|reversal (?:initiated|pending)|authorization hold|temporary hold|lien (?:marked|created)|e-?nach (?:registered|created)|upi[- ]?mandate|mandate (?:collect|created|registered|approved)|blocking of funds|funds? (?:will be )?blocked|amount (?:is |has been )?blocked)\\b").containsMatchIn(text)
        return hasCurrency && (hasPosting || hasAccountPosting) && !isSensitiveOrNonPosting
    }

    fun hasRequiredPermissions(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED &&
            context.checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED

    private fun enqueueCatchUp(context: Context) {
        val request = OneTimeWorkRequestBuilder<FinancialSmsSyncWorker>()
            .setConstraints(networkConstraints())
            .addTag(workTag)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            "${periodicWorkName}_initial",
            ExistingWorkPolicy.REPLACE,
            request
        )
    }

    private fun schedulePeriodic(context: Context) {
        val request = PeriodicWorkRequestBuilder<FinancialSmsSyncWorker>(periodicHours, TimeUnit.HOURS)
            .setConstraints(networkConstraints())
            .addTag(workTag)
            .build()
        WorkManager.getInstance(context).enqueueUniquePeriodicWork(
            periodicWorkName,
            ExistingPeriodicWorkPolicy.UPDATE,
            request
        )
    }

    private fun networkConstraints() = Constraints.Builder()
        .setRequiredNetworkType(NetworkType.CONNECTED)
        .build()

    private fun preferences(context: Context) =
        context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
}
