package com.cantfocus.mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 系统闹钟到点后的接收器。
 *
 * 它运行在应用可能已经被系统回收的情况下，所以这里**不依赖 Flutter 引擎**：
 * 直接把通知发出去，然后尽力把事件回传给还活着的 Dart 侧（用于应用内的
 * 轻量提示与状态结算）。引擎不在时静默跳过，通知仍然会响。
 */
class FocusAlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val app = context.applicationContext
        FocusNotifications.ensureChannels(app)

        when (action) {
            FocusAlarms.ACTION_TIMER_END -> {
                val title = intent.getStringExtra("title") ?: "计时结束"
                val text = intent.getStringExtra("text") ?: ""
                val bigText = intent.getStringExtra("bigText") ?: text
                // 统一收尾：撤常驻通知 + 弹完成通知 + 通知 Dart
                FocusTimerNotifications.handleTimerEnd(app, title, text, bigText)
            }

            FocusAlarms.ACTION_PLAN_REMINDER -> {
                val id = intent.getIntExtra("id", 0)
                val title = intent.getStringExtra("title") ?: "计划提醒"
                val text = intent.getStringExtra("text") ?: ""
                val bigText = intent.getStringExtra("bigText") ?: text
                val planId = intent.getStringExtra("planId") ?: ""
                FocusNotifications.postPlanReminder(
                    app,
                    id,
                    title,
                    text,
                    bigText,
                    planId,
                    MainActivity.isForeground
                )
                FocusTimerNotifications.notifyEvent(
                    "onPlanReminder",
                    mapOf(
                        "id" to id,
                        "title" to title,
                        "text" to text,
                        "bigText" to bigText,
                        "planId" to planId
                    )
                )
            }
        }
    }
}

/**
 * 开机 / 应用更新后把还没到点的提醒重新排上。
 *
 * 没有这一层，用户重启一次手机，第二天的计划提醒就全没了。
 */
class BootReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            "android.intent.action.QUICKBOOT_POWERON" -> {
                val app = context.applicationContext
                FocusNotifications.ensureChannels(app)
                FocusAlarms.rescheduleAll(app)
            }
        }
    }
}
