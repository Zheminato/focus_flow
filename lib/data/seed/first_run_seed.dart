import '../../shared/models/quadrant.dart';
import '../../shared/models/sample_content.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/task_timer_config.dart';
import '../../shared/models/timer_group.dart';
import '../database/focus_flow_database.dart';
import '../repositories/note_repository.dart';
import '../repositories/plan_repository.dart';
import '../repositories/task_repository.dart';
import '../repositories/timer_group_repository.dart';
import '../../features/timer/domain/timer_mode.dart';

/// 首次安装的初始化内容。
///
/// V0.6.0 起只写**一个示例计时集**（以及它的三个成员）：
/// - 计划、收集箱、专注历史全部保持空白，不伪造任何「今天做过的事」；
/// - 示例项用固定 id 标记，界面会打出「示例」角标，用户可改可删；
/// - 只按 `app_kv.seeded` 标记执行一次。用户删掉示例、或使用「删除当前数据」
///   清了库，这个标记都还在，下次启动不会把示例又塞回来。
///
/// 从 V0.5.0 升级的用户已经有这个标记，因此不会被追加示例内容。
class FirstRunSeeder {
  const FirstRunSeeder._();

  /// 示例计时集的名称
  static const String groupTitle = '学习流程';

  /// 是否需要执行（测试与 `main()` 共用同一判断）
  static Future<bool> isNeeded(FocusFlowDatabase database) async {
    return await database.readValue(DatabaseKeys.seeded) == null;
  }

  /// 执行初始化；已经执行过就直接返回。
  static Future<bool> seedIfNeeded({
    required FocusFlowDatabase database,
    required TaskRepository tasks,
    required PlanRepository plans,
    required NoteRepository notes,
    required TimerGroupRepository groups,
  }) async {
    if (!await isNeeded(database)) {
      return false;
    }

    // 只有「全新安装」才写示例：迁移失败回落到旧存储、或导入过备份的库，
    // 都不应该突然多出一个示例计时集。
    if (tasks.readAll().isEmpty && groups.readAll().isEmpty) {
      // 倒着写：计时页按 sort_order 倒序展示（新项在上面），
      // 反过来插才能让首次打开就看到「预习 → 专注学习 → 复盘」。
      for (final TaskItem task in buildSampleTasks().reversed) {
        tasks.insert(task);
      }
      groups.insert(buildSampleGroup());
    }
    // 计划与收集箱保持空白：这里刻意什么都不写。

    await database.writeValue(DatabaseKeys.seeded, '1');
    return true;
  }

  /// 示例计时项：预习 10 分钟 / 专注学习 25 分钟 / 复盘 5 分钟
  static List<TaskItem> buildSampleTasks() {
    final DateTime base = DateTime(2026, 1, 1, 8);
    return <TaskItem>[
      TaskItem(
        id: SampleContent.previewTaskId,
        title: '预习',
        createdAt: base,
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 10,
        ),
      ),
      TaskItem(
        id: SampleContent.focusTaskId,
        title: '专注学习',
        createdAt: base.add(const Duration(minutes: 1)),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 25,
        ),
      ),
      TaskItem(
        id: SampleContent.reviewTaskId,
        title: '复盘',
        createdAt: base.add(const Duration(minutes: 2)),
        quadrant: Quadrant.importantNotUrgent,
        tag: '学习',
        timerConfig: const TaskTimerConfig(
          mode: TimerMode.countdown,
          countdownMinutes: 5,
        ),
      ),
    ];
  }

  /// 示例计时集：成员直接从 [buildSampleTasks] 的 id 取，避免写死两处
  static TimerGroup buildSampleGroup() {
    return TimerGroup(
      id: SampleContent.groupId,
      title: groupTitle,
      taskIds: SampleContent.groupTaskIds,
      createdAt: DateTime(2026, 1, 1, 8),
    );
  }
}
