package com.hisabniti.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

object FinancialSmsNotification {
    const val navigationRouteExtra = "hisabniti_navigation_route"
    const val reviewRoute = "/message-imports"

    private const val channelId = "financial_sms_reviews"
    private const val channelName = "Transaction reviews"

    fun show(context: Context, reviewCount: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, channelName, NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Financial SMS transactions ready for review"
                    lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                }
            )
        }

        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra(navigationRouteExtra, reviewRoute)
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            reviewRoute.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val title = if (reviewCount == 1) {
            "Transaction ready to review"
        } else {
            "$reviewCount transactions ready to review"
        }
        val preview = if (reviewCount == 1) {
            "A draft was prepared from a financial SMS. Open Hisabniti to review it."
        } else {
            "Drafts were prepared from financial SMS. Open Hisabniti to review them."
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_hisabniti)
            .setContentTitle(title)
            .setContentText(preview)
            .setStyle(Notification.BigTextStyle().bigText(preview))
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setVisibility(Notification.VISIBILITY_PRIVATE)

        manager.notify((System.currentTimeMillis() and 0x7fffffff).toInt(), builder.build())
    }
}
