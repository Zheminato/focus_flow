package com.cantfocus.mobile

import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * 计时前台服务。
 *
 * 职责：
 * 1. 计时进行中把通知提升为前台服务（Android 8+ 需要，否则后台会被回收）；
 * 2. 暂停时把通知「脱离」前台服务——通知留着，服务退出，不白占一份前台资源；
 * 3. 把通知上的按钮点击转交 [FocusTimerNotifications]，由 Dart 侧统一执行；
 * 4. **倒计时到点兜底**：服务内 [Handler] 到点就撤常驻通知 + 弹完成通知。
 *
 * 第 4 点是关键：退到后台后 Dart ticker 会被停掉（省电），
 * 系统闹钟在不少厂商 ROM 上又会被延迟或吞掉。服务本身一直活着，
 * 用 `Handler.postDelayed` 在到点那一刻收尾——只要 CPU 醒着就一定准，
 * 不依赖任何厂商的闹钟策略。CPU 深度休眠时才需要靠系统闹钟（[FocusAlarms]）补位。
 *
 * 前台服务类型声明为 `specialUse`：这是一个用户可以随时暂停的计时器，
 * 不属于 dataSync（Android 15 对它有每日累计时长限制），也不是媒体播放。
 */
class FocusTimerService : Service() {

    private val handler = Handler(Looper.getMainLooper())
    private var endRunnable: Runnable? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        when (action) {
            FocusTimerNotifications.ACTION_CLEAR -> {
                cancelEndCheck()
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
            cancelEndCheck()
            stopForegroundCompat(remove = true)
            stopSelf()
            return START_NOT_STICKY
        }
        if (FocusTimerNotifications.isExpired(state)) {
            // 到点后不允许旧快照重新把负数计时以前台服务形式挂回去。
            // 走统一收尾：撤常驻 + 弹完成通知 + 通知 Dart。
            cancelEndCheck()
            stopForegroundCompat(remove = true)
            val copy = endCopy(state)
            FocusTimerNotifications.handleTimerEnd(
                this, copy.first, copy.second, copy.third
            )
            stopSelf()
            return START_NOT_STICKY
        }
        val notification = FocusTimerNotifications.build(this, state)
        if (notification == null) {
            cancelEndCheck()
            stopForegroundCompat(remove = true)
            stopSelf()
            return START_NOT_STICKY
        }

        if (state.status == "running") {
            startForeground(FocusTimerNotifications.NOTIFICATION_ID, notification)
            scheduleEndCheck(state)
            return START_STICKY
        }

        // 暂停：通知保留，前台身份撤掉
        cancelEndCheck()
        stopForegroundCompat(remove = false)
        val manager = getSystemService(NotificationManager::class.java)
        manager?.notify(FocusTimerNotifications.NOTIFICATION_ID, notification)
        stopSelf()
        return START_NOT_STICKY
    }

    /**
     * 倒计时到点的「服务内保险」。
     *
     * 只在倒计时运行时存在；每次状态推送都会重排（先撤旧的再排新的），
     * 不会堆出一串回调。到点后如果快照确实已过期，走统一收尾。
     */
    private fun scheduleEndCheck(state: FocusTimerNotifications.Snapshot) {
        cancelEndCheck()
        if (state.status != "running" || !state.countdown || state.endMs <= 0L) {
            return
        }
        val delay = state.endMs - System.currentTimeMillis()
        if (delay <= 0L) {
            return
        }
        val runnable = Runnable {
            endRunnable = null
            // 到点后重新读一次快照：用户可能在最后一秒按了暂停
            val current = FocusTimerNotifications.readState(this) ?: return@Runnable
            if (!FocusTimerNotifications.isExpired(current)) {
                return@Runnable
            }
            stopForegroundCompat(remove = true)
            val copy = endCopy(current)
            FocusTimerNotifications.handleTimerEnd(
                this, copy.first, copy.second, copy.third
            )
            stopSelf()
        }
        endRunnable = runnable
        handler.postDelayed(runnable, delay)
    }

    /**
     * 到点通知的标题 / 正文 / 展开正文。
     *
     * 优先用排闹钟时存下的「结束文案」：快照里的 `text` 是运行中的状态行
     * （`倒计时 · 计时中`），直接拿去当结束文案，用户会在到点那一刻看到
     * 一条「计时中」的通知。快照只在没有闹钟条目时兜底。
     */
    private fun endCopy(
        state: FocusTimerNotifications.Snapshot
    ): Triple<String, String, String> {
        val saved = FocusAlarms.savedTimerEndCopy(this)
        if (saved != null) {
            return Triple(
                saved.title.ifBlank { state.title },
                saved.text,
                saved.bigText
            )
        }
        return Triple(state.title, state.text, state.bigText)
    }

    private fun cancelEndCheck() {
        endRunnable?.let { handler.removeCallbacks(it) }
        endRunnable = null
    }

    override fun onDestroy() {
        cancelEndCheck()
        // 前台服务通知必须先 stopForeground 才能撤掉；
        // 不做这一步的话 manager.cancel() 撤不动，Chronometer 会一直跑到负数。
        stopForegroundCompat(remove = true)
        try {
            val manager = getSystemService(NotificationManager::class.java)
            manager?.cancel(FocusTimerNotifications.NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        super.onDestroy()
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
