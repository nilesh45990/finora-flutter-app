package com.hisabniti.app

import android.Manifest
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.workDataOf
import java.io.File
import java.util.concurrent.TimeUnit

object FinancialSmsSync {
    // Names used before the product was renamed. Only the migration reads them.
    private const val legacyPreferencesName = "finora_message_sync"
    private const val renamedPreferencesName = "finora_message_sync_secure"
    private const val renamedWorkTag = "finora_financial_sms_sync"
    private const val securePreferencesName = "hisabniti_message_sync_secure"
    private const val enabledKey = "automatic_sync_enabled"
    private const val apiBaseKey = "api_base"
    private const val tokenKey = "auth_token"
    private const val deviceIdKey = "device_id"
    private const val ownerIdKey = "owner_id"
    private const val lastSyncAtKey = "last_sync_at"
    private const val lastScannedKey = "last_scanned"
    private const val lastReviewCountKey = "last_review_count"
    private const val periodicWorkName = "hisabniti_financial_sms_catch_up"
    private const val immediateWorkName = "hisabniti_financial_sms_immediate"
    private const val workTag = "hisabniti_financial_sms_sync"
    private const val periodicHours = 6L

    fun isEnabled(context: Context): Boolean = preferences(context).getBoolean(enabledKey, false)

    fun configure(context: Context, enabled: Boolean, apiBase: String?, token: String?, deviceId: String?, ownerId: String?) {
        if (!enabled) {
            preferences(context).edit()
                .putBoolean(enabledKey, false)
                .remove(apiBaseKey)
                .remove(tokenKey)
                .remove(deviceIdKey)
                .remove(ownerIdKey)
                .apply()
            WorkManager.getInstance(context).cancelAllWorkByTag(workTag)
            return
        }
        require(!apiBase.isNullOrBlank() && !token.isNullOrBlank() && !deviceId.isNullOrBlank() && !ownerId.isNullOrBlank())
        preferences(context).edit()
            .putBoolean(enabledKey, true)
            .putString(apiBaseKey, apiBase.trimEnd('/'))
            .putString(tokenKey, token)
            .putString(deviceIdKey, deviceId)
            .putString(ownerIdKey, ownerId)
            .apply()
        schedulePeriodic(context)
        enqueueCatchUp(context)
    }

    fun apiBase(context: Context): String? = preferences(context).getString(apiBaseKey, null)
    fun token(context: Context): String? = preferences(context).getString(tokenKey, null)
    fun deviceId(context: Context): String? = preferences(context).getString(deviceIdKey, null)
    fun ownerId(context: Context): String? = preferences(context).getString(ownerIdKey, null)

    fun isEnabledFor(context: Context, ownerId: String?): Boolean {
        if (!isEnabled(context) || ownerId.isNullOrBlank()) return false
        val savedOwner = ownerId(context)
        return savedOwner.isNullOrBlank() || savedOwner == ownerId
    }

    fun hasActiveSession(context: Context): Boolean =
        !apiBase(context).isNullOrBlank() && !token(context).isNullOrBlank() && !deviceId(context).isNullOrBlank()

    fun pauseSession(context: Context) {
        preferences(context).edit()
            .remove(apiBaseKey)
            .remove(tokenKey)
            .apply()
        WorkManager.getInstance(context).cancelAllWorkByTag(workTag)
    }

    fun resumeSession(context: Context, apiBase: String?, token: String?, ownerId: String?): Boolean {
        if (!isEnabledFor(context, ownerId) || apiBase.isNullOrBlank() || token.isNullOrBlank()) return false
        val savedDeviceId = deviceId(context)
        if (savedDeviceId.isNullOrBlank() || !hasRequiredPermissions(context)) return false
        preferences(context).edit()
            .putString(apiBaseKey, apiBase.trimEnd('/'))
            .putString(tokenKey, token)
            .putString(ownerIdKey, ownerId)
            .apply()
        schedulePeriodic(context)
        enqueueCatchUp(context)
        return true
    }

    fun lastSyncAt(context: Context): Long = preferences(context).getLong(lastSyncAtKey, 0L)
    fun lastScanned(context: Context): Int = preferences(context).getInt(lastScannedKey, 0)
    fun lastReviewCount(context: Context): Int = preferences(context).getInt(lastReviewCountKey, 0)

    fun recordSuccessfulSync(context: Context, scanned: Int, reviewCount: Int) {
        preferences(context).edit()
            .putLong(lastSyncAtKey, System.currentTimeMillis())
            .putInt(lastScannedKey, scanned)
            .putInt(lastReviewCountKey, reviewCount)
            .apply()
    }

    fun disableAfterAuthorizationFailure(context: Context) {
        pauseSession(context)
    }

    fun enqueueIncoming(context: Context, body: String) {
        if (!isEnabled(context) || !hasActiveSession(context) || !isProbableFinancialMessage(body)) return
        val request = OneTimeWorkRequestBuilder<FinancialSmsSyncWorker>()
            .setInputData(
                workDataOf(
                    FinancialSmsSyncWorker.notifyReviewKey to true
                )
            )
            .setInitialDelay(2, TimeUnit.SECONDS)
            .setConstraints(networkConstraints())
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .addTag(workTag)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(
            immediateWorkName,
            ExistingWorkPolicy.REPLACE,
            request
        )
    }

    fun isProbableFinancialMessage(body: String): Boolean {
        val text = body.lowercase()
        val hasCurrency = text.contains("₹") || Regex("\\b(?:rs\\.?|inr)\\s*[0-9]").containsMatchIn(text)
        val hasPosting = Regex("\\b(?:debited|credited|deposited|spent|paid|purchase|withdrawn|received|refund|reversal|cashback|sent|transferred|charged|deducted|processed|successful|installment|instalment|premium|dividend|interest|invested|allotted|booked|opened|contribution|cash deposit|transaction of|txn of)\\b").containsMatchIn(text)
        val hasAccountPosting = Regex("\\b(?:a/c|acct|account)\\b.{0,40}\\b(?:cr|dr)(?:ed)? by\\b").containsMatchIn(text)
        val isSensitiveOrNonPosting = Regex("\\b(?:otp|one[ -]?time password|verification code|promotional|offer|declined|failed|unsuccessful|insufficient|pre[- ]?debit|will be debited|scheduled (?:debit|payment)|due for payment|due date|amount due|bill(?: is)? pending|pending bill|overdue bill|payment reminder|service disconnection|services? will be barred|ensure sufficient funds?|clear your bill|ignore if already paid|collect request|payment request|requested you to pay|transaction (?:initiated|pending|processing)|refund (?:initiated|pending)|reversal (?:initiated|pending)|authorization hold|temporary hold|lien (?:marked|created)|e-?nach (?:registered|created)|upi[- ]?mandate|mandate (?:collect|created|registered|approved)|blocking of funds|funds? (?:will be )?blocked|amount (?:is |has been )?blocked)\\b").containsMatchIn(text)
        return hasCurrency && (hasPosting || hasAccountPosting) && !isSensitiveOrNonPosting
    }

    fun hasRequiredPermissions(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED &&
            context.checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED

    private fun enqueueCatchUp(context: Context) {
        val request = OneTimeWorkRequestBuilder<FinancialSmsSyncWorker>()
            .setInputData(workDataOf(FinancialSmsSyncWorker.notifyReviewKey to true))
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
            .setInputData(workDataOf(FinancialSmsSyncWorker.notifyReviewKey to true))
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

    @Synchronized
    private fun preferences(context: Context): SharedPreferences {
        val secure = securePreferences(context, securePreferencesName)
        migratePlaintextPreferences(context, secure)
        migrateRenamedPreferences(context, secure)
        return secure
    }

    private fun securePreferences(context: Context, name: String): SharedPreferences {
        val masterKey = MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        return EncryptedSharedPreferences.create(
            context,
            name,
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM
        )
    }

    private fun migratePlaintextPreferences(context: Context, secure: SharedPreferences) {
        val legacy = context.getSharedPreferences(legacyPreferencesName, Context.MODE_PRIVATE)
        // Remove the plaintext copy only after the encrypted write has completed successfully.
        if (legacy.all.isNotEmpty() && copyPreferences(legacy, secure)) legacy.edit().clear().apply()
    }

    /** Moves settings saved under the old product name and replaces the jobs scheduled under it. */
    private fun migrateRenamedPreferences(context: Context, secure: SharedPreferences) {
        val oldFile = File(context.applicationInfo.dataDir, "shared_prefs/$renamedPreferencesName.xml")
        if (!oldFile.exists()) return
        if (!copyPreferences(securePreferences(context, renamedPreferencesName), secure)) return
        context.deleteSharedPreferences(renamedPreferencesName)

        WorkManager.getInstance(context).cancelAllWorkByTag(renamedWorkTag)
        val hasSession = listOf(apiBaseKey, tokenKey, deviceIdKey).all { !secure.getString(it, null).isNullOrBlank() }
        if (secure.getBoolean(enabledKey, false) && hasSession) {
            schedulePeriodic(context)
            // Reads the recent inbox again, which covers any message job cancelled above.
            enqueueCatchUp(context)
        }
    }

    private fun copyPreferences(source: SharedPreferences, target: SharedPreferences): Boolean {
        val editor = target.edit()
        source.all.forEach { (key, value) ->
            when (value) {
                is Boolean -> editor.putBoolean(key, value)
                is Float -> editor.putFloat(key, value)
                is Int -> editor.putInt(key, value)
                is Long -> editor.putLong(key, value)
                is String -> editor.putString(key, value)
                is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
            }
        }
        return editor.commit()
    }
}
