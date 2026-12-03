import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/features/tasks/presentation/timer_templates_page.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/tag_manager_sheet.dart';
import 'package:focus_flow/features/tasks/presentation/widgets/task_editor_sheet.dart';
import 'package:focus_flow/features/timer/application/timer_controller.dart';
import 'package:focus_flow/shared/models/task_item.dart';
import 'package:focus_flow/shared/models/tag.dart';
import 'package:focus_flow/shared/models/timer_template.dart';

import 'support/fake_clock.dart';

/// V1.1.0 计时页：标签、搜索、筛选、排序、归档与计时模板。
void main() {
  late AppState state;
  late TimerController timer;

  Future<void> pumpTasks(WidgetTester tester) async {
    timer = TimerController(clock: FakeClock(DateTime(2026, 12, 2, 9)));
    state = AppState.demo(now: DateTime(2026, 12, 2, 9));
    addTearDown(timer.dispose);
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(440, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      FocusFlowApp(timerController: timer, appState: state),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('计时'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inSheet(Finder matching) =>
      find.descendant(of: find.byType(TaskEditorSheet), matching: matching);

  group('标签', () {
    testWidgets('新建标签并打到计时项上，卡片能看到', (WidgetTester tester) async {
      await pumpTasks(tester);
      await tester.tap(find.text('新建计时项').last);
      await tester.pumpAndSettle();

      await tester.enterText(inSheet(find.byType(TextField)).first, '刷题');
      await tester.pumpAndSettle();

      // 编辑器里的「＋」就地新建标签
      await tester.tap(inSheet(find.byIcon(Icons.add_rounded)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '英语口语');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      final TaskItem created = state.tasks.firstWhere(
        (TaskItem task) => task.title == '刷题',
      );
      final Tag newTag = state.taskTags.firstWhere(
        (Tag tag) => tag.name == '英语口语',
      );
      expect(created.tagIds, <String>[newTag.id]);
      // 卡片上也显示这个标签
      expect(find.text('英语口语'), findsWidgets);
    });

    testWidgets('点标签只显示带这个标签的计时项', (WidgetTester tester) async {
      await pumpTasks(tester);
      final Tag? tag = state.addTag('工作', scope: TagScope.task);
      final String a = state.addTask(title: '写周报')!;
      state.addTask(title: '跑步');
      state.setTaskTags(a, <String>[tag!.id]);
      await tester.pumpAndSettle();

      await tester.tap(find.text('工作').first);
      await tester.pumpAndSettle();

      expect(find.text('写周报'), findsWidgets);
      expect(find.text('跑步'), findsNothing);
    });

    testWidgets('删标签不删任务：任务还在，只是不再带它', (WidgetTester tester) async {
      await pumpTasks(tester);
      final Tag tag = state.addTag('临时', scope: TagScope.task)!;
      final String id = state.addTask(title: '整理桌面')!;
      state.setTaskTags(id, <String>[tag.id]);
      await tester.pumpAndSettle();

      // 筛选行是横向滚动的，先把「标签管理」滚进可视区再点
      await tester.ensureVisible(find.text('标签管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标签管理'));
      await tester.pumpAndSettle();

      // 只删「临时」这一行，不依赖列表顺序
      final Finder row = find.ancestor(
        of: find.descendant(
          of: find.byType(TagManagerSheet),
          matching: find.text('临时'),
        ),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byIcon(Icons.delete_outline_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('删除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(state.taskTags.where((Tag item) => item.id == tag.id), isEmpty);
      expect(state.taskById(id), isNotNull);
      expect(state.taskById(id)!.tagIds, isEmpty);
    });
  });

  group('搜索与筛选', () {
    testWidgets('搜索按名称过滤', (WidgetTester tester) async {
      await pumpTasks(tester);
      state.addTask(title: '背单词');
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '单');
      await tester.pumpAndSettle();

      expect(find.text('背单词'), findsWidgets);
      expect(find.text('高数 45 分钟'), findsNothing);
    });

    testWidgets('可以只看未打标签的计时项', (WidgetTester tester) async {
      await pumpTasks(tester);
      final Tag tag = state.addTag('工作', scope: TagScope.task)!;
      final String id = state.addTask(title: '写周报')!;
      state.addTask(title: '跑步');
      state.setTaskTags(id, <String>[tag.id]);
      await tester.pumpAndSettle();

      await tester.tap(find.text('未打标签'));
      await tester.pumpAndSettle();

      expect(find.text('写周报'), findsNothing);
      expect(find.text('跑步'), findsWidgets);
    });
  });

  group('归档', () {
    testWidgets('归档后从主列表消失，在归档视图里能恢复', (WidgetTester tester) async {
      await pumpTasks(tester);
      final String id = state.addTask(title: '旧项目')!;
      await tester.pumpAndSettle();

      expect(find.text('旧项目'), findsWidgets);
      state.setTaskArchived(id, true);
      await tester.pumpAndSettle();
      expect(find.text('旧项目'), findsNothing);

      // 归档入口只在有归档内容时出现
      await tester.tap(find.byTooltip('已归档的计时项'));
      await tester.pumpAndSettle();
      expect(find.text('旧项目'), findsWidgets);

      // 点进编辑界面恢复
      await tester.tap(find.text('旧项目').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复'));
      await tester.pumpAndSettle();

      expect(state.taskById(id)!.archived, isFalse);
    });
  });

  group('计时模板', () {
    testWidgets('点模板把参数填进表单，创建出来的计时项用它', (WidgetTester tester) async {
      await pumpTasks(tester);
      await tester.tap(find.text('新建计时项').last);
      await tester.pumpAndSettle();

      await tester.enterText(inSheet(find.byType(TextField)).first, '深度学习');
      await tester.tap(find.text('深度工作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      final TaskItem created = state.tasks.firstWhere(
        (TaskItem task) => task.title == '深度学习',
      );
      expect(created.timerConfig.focusMinutes, 50);
      expect(created.timerConfig.shortBreakMinutes, 10);
    });

    testWidgets('模板管理页可以改内置模板的参数', (WidgetTester tester) async {
      await pumpTasks(tester);
      await tester.tap(find.text('新建计时项').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('管理').last);
      await tester.pumpAndSettle();

      expect(find.byType(TimerTemplatesPage), findsOneWidget);
      await tester.tap(find.text('深度工作'));
      await tester.pumpAndSettle();

      // 三个参数分居两行：专注 / 短休 / 长休 / 间隔 / 轮数，改专注即可
      await tester.enterText(inSheet(find.byType(TextField)).at(1), '30');
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(
        state.templateById(TimerTemplate.builtinDeepWork)!.config.focusMinutes,
        30,
      );
    });
  });
}
