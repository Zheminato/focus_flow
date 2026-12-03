package com.cantfocus.mobile

import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 *
 * 除了跑 Flutter，还负责两件系统层的事：
 *
 * 1. 切换桌面入口（activity-alias）。应用名和图标打包后就固定了，只有
 *    「组件启用状态」能在运行时改；两个 alias 各带一套名称和图标，
 *    同一时刻只启用一个，就能不改包名、不重装地换掉桌面上的样子。
 * 2. 同步「最近任务」里的名称与图标。最近任务卡片读的是任务
 *    TaskDescription，它在任务创建那一刻按当前 Activity 的 label 生成。
 *    我们切换品牌时会重开界面（新的任务描述来自 MainActivity 的静态 label，
 *    也就是「专注不了一点」），所以必须显式 setTaskDescription，
 *    否则会出现「桌面叫坐看云起时、最近任务却叫专注不了一点」。
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "focus_flow/launcher"
        private const val ALIAS_SERENE = ".LauncherSerene"
        private const val ALIAS_LAZY = ".LauncherLazy"

        /** 重开界面时把目标品牌带过去，新实例冷启动也能立刻用对名称 */
        const val EXTRA_BRAND = "focus_flow.brand"

        /** 通知 / 小组件点进来的动作，交给 Dart 侧执行（见 FocusTimerNotifications） */
        const val EXTRA_TIMER_ACTION = "focus_flow.timer_action"

        /** 点计划提醒进来时带上的计划 id */
        const val EXTRA_PLAN_ID = "focus_flow.plan_id"

        /** 通知权限的请求码 */
        const val REQUEST_NOTIFICATION_PERMISSION = 4102

        /** 冷启动时待处理的计时操作，引擎就绪后交给 Dart */
        var pendingTimerAction: String? = null

        /** 冷启动时待处理的计划 id（点计划提醒进来的） */
        var pendingPlanId: String? = null

        /**
         * 应用是否在前台（有界面可见）。
         *
         * 通知侧用它决定「弹不弹系统横幅」：前台已经有应用内提示，
         * 再弹一次系统横幅就是重复打扰。
         */
        @Volatile
        var isForeground: Boolean = false
            private set
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 渠道必须在任何通知之前建好；重复建不会覆盖用户改过的设置
        FocusNotifications.ensureChannels(this)
        // 通知栏 / 桌面小组件在应用没起来时点了按钮：先把动作收下，
        // 等 Flutter 侧装好回调再执行（见 FocusFlowApp 的 TimerBridge 初始化）。
        intent?.getStringExtra(EXTRA_TIMER_ACTION)?.let { pendingTimerAction = it }
        intent?.getStringExtra(EXTRA_PLAN_ID)?.let { pendingPlanId = it }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "applyBrand" -> {
                        val alias = call.argument<String>("alias")
                        val relaunch = call.argument<Boolean>("relaunch") ?: true
                        result.success(
                            alias != null && applyBrand(alias, relaunch)
                        )
                    }
                    "currentBrand" -> result.success(currentBrand())
                    else -> result.notImplemented()
                }
            }

        // 通知栏计时：Dart 推送状态、原生回传按钮操作
        FocusTimerNotifications.bind(flutterEngine, this)
        // 桌面小组件：Dart 推送显示状态
        FocusWidgets.bind(flutterEngine, this)
        // 凭据安全存储：WebDAV 密码经 Keystore 加密后落盘
        SecureStore.bind(flutterEngine, this)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATION_PERMISSION) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            FocusTimerNotifications.onPermissionResult(granted)
        }
    }

    override fun onDestroy() {
        FocusTimerNotifications.detach()
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        isForeground = true
        // 每次回到前台都校准一次：用户可能刚在系统设置里换了语言/主题，
        // 或者从最近任务里恢复；名称与图标必须始终对应当前品牌。
        applyTaskDescription(
            currentBrand() ?: intent?.getStringExtra(EXTRA_BRAND) ?: runningAlias()
        )
    }

    override fun onPause() {
        super.onPause()
        isForeground = false
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(EXTRA_PLAN_ID)?.let { pendingPlanId = it }
        intent.getStringExtra(EXTRA_TIMER_ACTION)?.let {
            FocusTimerNotifications.deliverAction(it)
        }
    }

    // -------------------------------------------------------------------------
    // 最近任务：名称与图标
    // -------------------------------------------------------------------------

    /** 当前生效品牌对应的显示名 */
    private fun labelOf(alias: String): String {
        return if (alias == ALIAS_LAZY) {
            getString(R.string.app_name)
        } else {
            getString(R.string.app_name_serene)
        }
    }

    private fun iconOf(alias: String): Int {
        return if (alias == ALIAS_LAZY) R.mipmap.ic_launcher else R.mipmap.ic_serene
    }

    /**
     * 把「最近任务」卡片的标题和图标换成当前品牌。
     *
     * 自适应图标（anydpi-v26 的 XML）不能直接当 Bitmap 用，先按系统给它的
     * 尺寸渲染成位图再交给 TaskDescription；渲染失败就只换标题，
     * 图标继续用应用默认图标——聊胜于无，但不至于崩。
     */
    private fun applyTaskDescription(alias: String?) {
        val target = alias ?: currentBrand() ?: ALIAS_SERENE
        val label = labelOf(target)
        val icon = iconBitmap(iconOf(target))
        try {
            val description = if (icon != null) {
                ActivityManager.TaskDescription(label, icon)
            } else {
                ActivityManager.TaskDescription(label)
            }
            setTaskDescription(description)
        } catch (e: Exception) {
            // 少数 ROM 不允许改任务描述：名称退化成 Activity label，功能不受影响
        }
    }

    private fun iconBitmap(id: Int, sizePx: Int = 192): Bitmap? {
        return try {
            val drawable: Drawable = resources.getDrawable(id, theme)
            val bitmap = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, sizePx, sizePx)
            drawable.draw(canvas)
            bitmap
        } catch (e: Exception) {
            null
        }
    }

    // -------------------------------------------------------------------------
    // 桌面入口切换
    // -------------------------------------------------------------------------

    private fun component(alias: String) = ComponentName(packageName, packageName + alias)

    private fun setAliasEnabled(alias: String, enabled: Boolean): Boolean {
        return try {
            packageManager.setComponentEnabledSetting(
                component(alias),
                if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                // 不要因为改组件状态就杀掉进程：用户可能正在计时
                PackageManager.DONT_KILL_APP
            )
            true
        } catch (e: Exception) {
            false
        }
    }

    /** 当前界面所在的是哪个入口（没通过 alias 启动时为 null） */
    private fun runningAlias(): String? {
        val name = componentName?.className ?: return null
        return when (name) {
            packageName + ALIAS_SERENE -> ALIAS_SERENE
            packageName + ALIAS_LAZY -> ALIAS_LAZY
            else -> null
        }
    }

    /**
     * 把界面重开一次。
     *
     * 当前 Activity 挂在即将被禁用的入口上时，禁用会让系统直接销毁这个
     * 任务，用户会莫名回到桌面。这里用 CLEAR_TASK 起一个**新的干净任务**：
     * 旧任务被清掉，新任务以 MainActivity 为根，之后禁用旧 alias 不会再
     * 连带杀掉它。品牌通过 extra 带过去，新实例 onResume 立刻写对任务描述。
     */
    private fun relaunch(brand: String) {
        try {
            val intent = Intent(applicationContext, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                putExtra(EXTRA_BRAND, brand)
            }
            applicationContext.startActivity(intent)
        } catch (e: Exception) {
            // 重开失败最坏是回到桌面，用户再点一次图标即可
        }
    }

    private fun isEnabled(alias: String): Boolean {
        return when (packageManager.getComponentEnabledSetting(component(alias))) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED_USER,
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED_UNTIL_USED -> false
            // 没被运行时改过：以 Manifest 里的 android:enabled 为准
            else -> try {
                packageManager.getActivityInfo(component(alias), 0).enabled
            } catch (e: Exception) {
                false
            }
        }
    }

    /**
     * 切换桌面入口。
     *
     * 顺序：先启用目标 → 必要时重开界面 → 再禁用另一个。
     * 万一中间失败，最坏也只是两个图标同时存在（用户还能进应用），
     * 不会出现「一个都不剩」。
     */
    private fun applyBrand(alias: String, relaunch: Boolean): Boolean {
        if (alias != ALIAS_SERENE && alias != ALIAS_LAZY) {
            return false
        }
        if (!setAliasEnabled(alias, true)) {
            return false
        }
        val other = if (alias == ALIAS_SERENE) ALIAS_LAZY else ALIAS_SERENE
        val needRelaunch = relaunch && runningAlias() == other
        if (needRelaunch) {
            this.relaunch(alias)
        }
        setAliasEnabled(other, false)
        // 重开走的是新任务；当前实例稍后会被 CLEAR_TASK 清掉，这里顺手把描述改对，
        // 免得中间那一瞬间最近任务里还是旧名字。
        applyTaskDescription(alias)
        return isEnabled(alias) && !isEnabled(other)
    }

    /** 当前生效的入口；两个都开或都关时返回 null，交给 Dart 侧修复 */
    private fun currentBrand(): String? {
        val serene = isEnabled(ALIAS_SERENE)
        val lazy = isEnabled(ALIAS_LAZY)
        return when {
            serene && !lazy -> ALIAS_SERENE
            lazy && !serene -> ALIAS_LAZY
            else -> null
        }
    }
}
