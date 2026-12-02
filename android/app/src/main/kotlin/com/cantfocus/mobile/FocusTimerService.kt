package com.cantfocus.mobile

import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

/**
 * 计时前台服务。
 *
 * 只做三件事：
 * 1. 计时进行中把通知提升为前台服务（Android 8+ 需要，否则后台会被回收）；
 * 2. 暂停时把通知「脱离」前台服务——通知留着，服务退出，不白占一份前台资源；
 * 3. 把通知上的按钮点击转交 [FocusTimerNotifications]，由 Dart 侧统一执行。
 *
 * 前台服务类型声明为 `specialUse`：这是一个用户可以随时暂停的计时器，
 * 不属于 dataSync（Android 15 对它有每日累计时长限制），也不是媒体播放。
 */
class FocusTimerService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        when (action) {
            FocusTimerNotifications.ACTION_CLEAR -> {
                stopForegroundCompat(remove = true)
                stopSelf()
                return START_NOT_STICKY
            }
            FocusTimerNotifications.ACTION_PAUSE,
            FocusTimerNotifications.ACTION_RESUME,
            FocusTimerNotifications.ACTION_FINISH -> {
                FocusTimerNotifications.deliverAction(action, applicationContext)
                // 状态由 Dart 回推后再渲染；这里先保持原样，避免按钮闪一下
                return START_STICKY
            }
            else -> Unit
        }

        val state = FocusTimerNotifications.readState(this)
        if (state == null) {
            stopForegroundCompat(remove = true)
            stopSelf()
            return START_NOT_STICKY
        }
        val notification = FocusTimerNotifications.build(this, state)
        if (notification == null) {
            stopForegroundCompat(remove = true)
            stopSelf()
            return START_NOT_STICKY
        }

        if (state.status == "running") {
            startForeground(FocusTimerNotifications.NOTIFICATION_ID, notification)
            return START_STICKY
        }

        // 暂停：通知保留，前台身份撤掉
        stopForegroundCompat(remove = false)
        val manager = getSystemService(NotificationManager::class.java)
        manager?.notify(FocusTimerNotifications.NOTIFICATION_ID, notification)
        stopSelf()
        return START_NOT_STICKY
    }

    private fun stopForegroundCompat(remove: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(
                if (remove) Service.STOP_FOREGROUND_REMOVE
                else Service.STOP_FOREGROUND_DETACH
            )
        } else {
            @Suppress("DEPRECATION")
            stopForeground(remove)
        }
    }
}
