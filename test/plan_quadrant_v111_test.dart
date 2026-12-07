import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:focus_flow/app/app.dart';
import 'package:focus_flow/app/copy/lazy_copy.dart';
import 'package:focus_flow/app/copy/minimal_copy.dart';
import 'package:focus_flow/app/navigation/floating_nav_bar.dart';
import 'package:focus_flow/app/state/app_state.dart';
import 'package:focus_flow/data/backup/backup_format.dart';
import 'package:focus_flow/data/backup/backup_service.dart';
import 'package:focus_flow/data/database/focus_flow_database.dart';
import 'package:focus_flow/data/repositories/in_memory_note_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_plan_repository.dart';
import 'package:focus_flow/data/repositories/in_memory_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_focus_session_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_note_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_plan_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_task_repository.dart';
import 'package:focus_flow/data/repositories/sqlite_timer_group_repository.dart';
import 'package:focus_flow/features/plans/presentation/widgets/plan_editor_sheet.dart';
import 'package:focus_flow/features/timer/data/timer_state_store.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:focus_flow/shared/models/plan_series.dart';
import 'package:focus_flow/shared/models/quadrant.dart';
import 'package:focus_flow/shared/models/recurrence_rule.dart';

/// V1.1.1 Bug 1：计划创建时可以选择四象限归类，也可以选择不加入。
///
/// 这组用例锁住三件事：
/// 1. **默认不归类**——没主动选就不会出现在任何象限（V1.1.0 一律塞进
///    「重要但不紧急」是这次要修的行为）；
/// 2. **归类可改、可清空，且不会被子改动悄悄重置**；
/// 3. **改完立刻生效、重启还在、导出导入还在**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 固定「今天」，让用例不受运行时间影响
  final DateTime today = DateTime(2026, 12, 2);

  AppState buildState({List<PlanEntry> plans = const <PlanEntry>[]}) {
    return AppState.withRepositories(
      taskRepository: InMemoryTaskRepository(),
      noteRepository: InMemoryNoteRepository(),
      planRepository: InMemoryPlanRepository(plans),
      now: DateTime(2026, 12, 2, 9),
    );
  }

  /// 四个象限里各有哪些标题
  Map<Quadrant, List<String>> titlesByQuadrant(AppState state) {
    return <Quadrant, List<String>>{
      for (final Quadrant quadrant in Quadrant.values)
        quadrant: state
            .plansInQuadrant(quadrant)
            .map((PlanEntry plan) => plan.title)
            .toList(),
    };
  }

  group('归类选择与保存', () {
    test('新建计划默认不加入四象限', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      final PlanEntry? plan = state.createPlan(
        title: '看一集纪录片',
        at: DateTime(today.year, today.month, today.day, 20),
      );

      expect(plan, isNotNull);
      expect(plan!.quadrant, isNull, reason: '没选象限就该是未归类');
      expect(plan.inQuadrant, isFalse);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(state.plansInQuadrant(quadrant), isEmpty);
      }
    });

    test('四个象限各自只出现在对应象限里', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      const Map<Quadrant, String> titles = <Quadrant, String>{
        Quadrant.urgentImportant: '马上回邮件',
        Quadrant.importantNotUrgent: '写季度总结',
        Quadrant.urgentNotImportant: '取快递',
        Quadrant.notUrgentNotImportant: '整理相册',
      };

      for (final Quadrant quadrant in Quadrant.values) {
        state.createPlan(
          title: titles[quadrant]!,
          at: DateTime(today.year, today.month, today.day, 10),
          quadrant: quadrant,
        );
      }

      final Map<Quadrant, List<String>> grouped = titlesByQuadrant(state);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(
          grouped[quadrant],
          <String>[titles[quadrant]!],
          reason: '$quadrant 只应包含自己那一条',
        );
      }
    });

    test('显式选择不加入四象限时，四个象限都不显示', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      state.createPlan(
        title: '随手记一下',
        at: DateTime(today.year, today.month, today.day, 11),
        quadrant: null,
      );

      for (final Quadrant quadrant in Quadrant.values) {
        expect(state.plansInQuadrant(quadrant), isEmpty);
      }
    });

    test('改归类立即生效，清空归类立即移出四象限', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      final PlanEntry plan = state.createPlan(
        title: '做一版原型',
        at: DateTime(today.year, today.month, today.day, 14),
        quadrant: Quadrant.urgentImportant,
      )!;
      expect(state.plansInQuadrant(Quadrant.urgentImportant), hasLength(1));

      // 换到另一个象限：旧格子立刻空，新格子立刻有
      expect(
        state.updatePlan(plan.id, quadrant: Quadrant.importantNotUrgent),
        isTrue,
      );
      expect(state.plansInQuadrant(Quadrant.urgentImportant), isEmpty);
      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), hasLength(1));

      // 改成「不加入」：四个格子全空
      expect(state.updatePlan(plan.id, quadrant: null), isTrue);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(state.plansInQuadrant(quadrant), isEmpty);
      }
      expect(state.planById(plan.id)!.quadrant, isNull);
    });

    test('改其他字段不会重置归类', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      final PlanEntry plan = state.createPlan(
        title: '整理会议纪要',
        at: DateTime(today.year, today.month, today.day, 15),
        quadrant: Quadrant.urgentNotImportant,
      )!;

      state.updatePlan(plan.id, title: '整理会议纪要（补）', note: '带上录音');
      expect(
        state.planById(plan.id)!.quadrant,
        Quadrant.urgentNotImportant,
        reason: '只改标题和备注，归类必须原样保留',
      );

      // 连「挪到另一天」也不该动归类
      state.movePlanToDay(plan.id, today.add(const Duration(days: 3)));
      expect(state.planById(plan.id)!.quadrant, Quadrant.urgentNotImportant);
    });

    test('打开编辑不传归类时保持原样（哨兵值区分「不改」与「清空」）', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      final PlanEntry classified = state.createPlan(
        title: '已经归过类',
        at: DateTime(today.year, today.month, today.day, 16),
        quadrant: Quadrant.notUrgentNotImportant,
      )!;
      final PlanEntry unclassified = state.createPlan(
        title: '本来就没归类',
        at: DateTime(today.year, today.month, today.day, 17),
      )!;

      state.updatePlan(classified.id, title: '改个名字');
      state.updatePlan(unclassified.id, title: '也改个名字');

      expect(state.planById(classified.id)!.quadrant, Quadrant.notUrgentNotImportant);
      expect(state.planById(unclassified.id)!.quadrant, isNull);
    });

    test('表里已有的计划可以被重新归类', () {
      // 模拟 V1.1.0 升级上来的数据：库里带着旧的象限
      final AppState state = buildState(
        plans: <PlanEntry>[
          PlanEntry(
            id: 'old_1',
            title: '老计划',
            at: DateTime(2026, 12, 2, 9),
            quadrant: Quadrant.importantNotUrgent,
            createdAt: DateTime(2026, 12, 1, 8),
          ),
        ],
      );
      addTearDown(state.dispose);

      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), hasLength(1));
      state.updatePlan('old_1', quadrant: Quadrant.urgentImportant);
      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), isEmpty);
      expect(state.plansInQuadrant(Quadrant.urgentImportant), hasLength(1));
    });
  });

  group('重复系列的归类', () {
    test('新建重复计划时选定的象限由首期继承', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      state.createRecurringPlan(
        title: '每天背单词',
        startAt: DateTime(2026, 12, 2, 8),
        rule: const RecurrenceRule(freq: RecurrenceFreq.daily),
        quadrant: Quadrant.importantNotUrgent,
      );

      final List<PlanEntry> visible = state.plansInQuadrant(
        Quadrant.importantNotUrgent,
      );
      expect(visible.map((PlanEntry p) => p.title), <String>['每天背单词']);
      expect(visible.single.seriesId, isNotNull);
    });

    test('重复计划选「不加入」时系列实例都不进四象限', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      state.createRecurringPlan(
        title: '每天拉伸',
        startAt: DateTime(2026, 12, 2, 7),
        rule: const RecurrenceRule(freq: RecurrenceFreq.daily),
      );

      expect(state.plansBySeries(state.planSeries.single.id), isNotEmpty);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(state.plansInQuadrant(quadrant), isEmpty);
      }
    });

    test('整个系列改归类后，今天这一期跟着换格子', () {
      final AppState state = buildState();
      addTearDown(state.dispose);

      final PlanSeries? series = state.createRecurringPlan(
        title: '每天读十页',
        startAt: DateTime(2026, 12, 2, 8),
        rule: const RecurrenceRule(freq: RecurrenceFreq.daily),
        quadrant: Quadrant.importantNotUrgent,
      );
      expect(series, isNotNull);

      state.updateRecurringSeries(
        series!.copyWith(quadrant: Quadrant.urgentImportant),
      );

      expect(state.plansInQuadrant(Quadrant.importantNotUrgent), isEmpty);
      expect(
        state
            .plansInQuadrant(Quadrant.urgentImportant)
            .map((PlanEntry p) => p.title),
        <String>['每天读十页'],
      );
      // 历史实例一条都没删
      expect(state.plansBySeries(state.planSeries.single.id), isNotEmpty);
    });
  });

  group('落盘与备份', () {
    setUpAll(sqfliteFfiInit);

    test('SQLite 里未归类存成空串，读回来仍是未归类', () async {
      final FocusFlowDatabase database = await FocusFlowDatabase.openInMemory(
        factory: databaseFactoryFfi,
      );
      addTearDown(database.close);

      final SqlitePlanRepository plans = await SqlitePlanRepository.load(
        database,
      );
      plans.insert(
        PlanEntry(
          id: 'p_none',
          title: '不进象限',
          at: DateTime(2026, 12, 2, 9),
          createdAt: DateTime(2026, 12, 1, 8),
        ),
      );
      plans.insert(
        PlanEntry(
          id: 'p_urgent',
          title: '进象限',
          at: DateTime(2026, 12, 2, 10),
          quadrant: Quadrant.urgentImportant,
          createdAt: DateTime(2026, 12, 1, 8),
        ),
      );
      await plans.flush();

      // 换一个仓储实例再读一次 = 重启应用
      final SqlitePlanRepository reopened = await SqlitePlanRepository.load(
        database,
      );
      expect(reopened.findById('p_none')!.quadrant, isNull);
      expect(
        reopened.findById('p_urgent')!.quadrant,
        Quadrant.urgentImportant,
      );
    });

    test('JSON 往返保留未归类与已归类两种状态', () {
      final PlanEntry none = PlanEntry(
        id: 'a',
        title: '未归类',
        at: DateTime(2026, 12, 2, 9),
        createdAt: DateTime(2026, 12, 1, 8),
      );
      final PlanEntry urgent = none.copyWith(
        quadrant: Quadrant.urgentImportant,
      );

      expect(PlanEntry.fromJson(none.toJson())!.quadrant, isNull);
      expect(
        PlanEntry.fromJson(urgent.toJson())!.quadrant,
        Quadrant.urgentImportant,
      );
      // 老备份里没有这个键：读成未归类，不替用户选象限
      final Map<String, Object?> legacy = none.toJson()..remove('quadrant');
      expect(PlanEntry.fromJson(legacy)!.quadrant, isNull);
    });

    test('导出再导入，归类状态一条不差', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final FocusFlowDatabase database = await FocusFlowDatabase.openInMemory(
        factory: databaseFactoryFfi,
      );
      addTearDown(database.close);

      final SqliteTaskRepository tasks = await SqliteTaskRepository.load(
        database,
      );
      final SqlitePlanRepository plans = await SqlitePlanRepository.load(
        database,
      );
      final SqliteNoteRepository notes = await SqliteNoteRepository.load(
        database,
      );
      final SqliteTimerGroupRepository groups =
          await SqliteTimerGroupRepository.load(database);
      final SqliteFocusSessionRepository sessions =
          await SqliteFocusSessionRepository.load(database);
      final BackupService service = BackupService(
        database: database,
        tasks: tasks,
        plans: plans,
        notes: notes,
        groups: groups,
        sessions: sessions,
        timerStore: InMemoryTimerStateStore(),
      );

      plans.insert(
        PlanEntry(
          id: 'p1',
          title: '归了类',
          at: DateTime(2026, 12, 2, 9),
          quadrant: Quadrant.notUrgentNotImportant,
          createdAt: DateTime(2026, 12, 1, 8),
        ),
      );
      plans.insert(
        PlanEntry(
          id: 'p2',
          title: '没归类',
          at: DateTime(2026, 12, 2, 10),
          createdAt: DateTime(2026, 12, 1, 8),
        ),
      );
      await plans.flush();

      final BackupDocument document = await service.build();
      // 用文本编码再解码一遍，等于走真实的「导出文件 → 导入文件」
      final BackupDocument decoded = BackupCodec.decode(
        BackupCodec.encode(document),
      );
      await service.clearAll();
      await service.apply(decoded);
      await plans.reload();

      expect(
        plans.findById('p1')!.quadrant,
        Quadrant.notUrgentNotImportant,
      );
      expect(plans.findById('p2')!.quadrant, isNull);
    });
  });

  group('双文案风格', () {
    test('两套文案下象限名称都来自同一份象限模型', () {
      const MinimalCopy minimal = MinimalCopy();
      const LazyCopy lazy = LazyCopy();

      for (final Quadrant quadrant in Quadrant.values) {
        expect(minimal.quadrantName(quadrant), quadrant.label);
        expect(lazy.quadrantName(quadrant), isNotEmpty);
      }
      // 摆烂风格用别名，但小字里仍保留真实分类名
      expect(
        lazy.quadrantName(Quadrant.urgentImportant),
        isNot(minimal.quadrantName(Quadrant.urgentImportant)),
      );
      for (final Quadrant quadrant in Quadrant.values) {
        expect(lazy.quadrantCaption(quadrant), contains(quadrant.label));
      }
    });

    test('归类区域的标题与「不加入」选项两套文案都齐备', () {
      expect(const MinimalCopy().planSheetQuadrantLabel, '四象限归类');
      expect(const LazyCopy().planSheetQuadrantLabel, '四象限归类');
      expect(const MinimalCopy().planSheetQuadrantNone, isNotEmpty);
      expect(const LazyCopy().planSheetQuadrantNone, isNotEmpty);
    });
  });

  group('编辑器界面', () {
    Finder navItem(String label) => find.descendant(
      of: find.byType(FloatingNavBar),
      matching: find.text(label),
    );

    /// 打开计划页并弹出添加计划窗口
    Future<AppState> openEditor(
      WidgetTester tester, {
      required Size size,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final AppState state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        now: DateTime(2026, 12, 2, 9),
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(FocusFlowApp(appState: state));
      await tester.pumpAndSettle();

      // 窄屏走底部导航，宽屏（>=1024）走没有文字标签的侧边栏
      final Finder bar = find.byType(FloatingNavBar);
      if (bar.evaluate().isNotEmpty) {
        await tester.tap(
          find.descendant(of: bar, matching: find.text('计划')),
        );
      } else {
        await tester.tap(find.byIcon(Icons.event_note_outlined).first);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加计划'));
      await tester.pumpAndSettle();
      expect(find.byType(PlanEditorSheet), findsOneWidget);
      return state;
    }

    /// 弹窗里的某个文字
    Finder inSheet(String text) => find.descendant(
      of: find.byType(PlanEditorSheet),
      matching: find.text(text),
    );

    Future<void> submit(WidgetTester tester, String title) async {
      await tester.enterText(
        find
            .descendant(
              of: find.byType(PlanEditorSheet),
              matching: find.byType(TextField),
            )
            .first,
        title,
      );
      await tester.pumpAndSettle();
      final Finder button = find.descendant(
        of: find.byType(PlanEditorSheet),
        matching: find.byType(FilledButton),
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      // 提醒重排有 400ms 合并窗口，收尾时把它跑完
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('手机端能选象限，选完只出现在该象限', (WidgetTester tester) async {
      final AppState state = await openEditor(
        tester,
        size: const Size(400, 780),
      );

      expect(inSheet('四象限归类'), findsOneWidget);
      expect(inSheet('不加入四象限'), findsOneWidget);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(inSheet(quadrant.label), findsOneWidget);
      }

      // 默认选中「不加入四象限」：只有它是加重字重
      expect(
        tester.widget<Text>(inSheet('不加入四象限')).style?.fontWeight,
        FontWeight.w600,
      );
      expect(
        tester.widget<Text>(inSheet(Quadrant.urgentImportant.label)).style
            ?.fontWeight,
        FontWeight.w500,
      );

      final Finder choice = inSheet(Quadrant.urgentImportant.label);
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();

      await submit(tester, '手机上加的急事');

      final PlanEntry created = state.planById(
        state.plansInQuadrant(Quadrant.urgentImportant).single.id,
      )!;
      expect(created.title, '手机上加的急事');
      expect(created.quadrant, Quadrant.urgentImportant);
      for (final Quadrant other in Quadrant.values) {
        if (other == Quadrant.urgentImportant) {
          continue;
        }
        expect(state.plansInQuadrant(other), isEmpty);
      }
    });

    testWidgets('手机端默认不归类，四个象限都不出现', (WidgetTester tester) async {
      final AppState state = await openEditor(
        tester,
        size: const Size(400, 780),
      );

      await submit(tester, '默认不归类的事');

      expect(state.plansOn(state.today).single.quadrant, isNull);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(state.plansInQuadrant(quadrant), isEmpty);
      }
    });

    testWidgets('平板端五个选项排得下，也能切换选择', (WidgetTester tester) async {
      final AppState state = await openEditor(
        tester,
        size: const Size(1200, 1600),
      );

      expect(inSheet('四象限归类'), findsOneWidget);
      for (final Quadrant quadrant in Quadrant.values) {
        expect(inSheet(quadrant.label), findsOneWidget);
      }

      final Finder choice = inSheet(Quadrant.notUrgentNotImportant.label);
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();

      await submit(tester, '平板上加的闲事');

      expect(
        state
            .plansInQuadrant(Quadrant.notUrgentNotImportant)
            .map((PlanEntry p) => p.title),
        <String>['平板上加的闲事'],
      );
    });

    testWidgets('编辑已有计划时回显原归类，改完保存生效', (WidgetTester tester) async {
      final AppState state = AppState.withRepositories(
        taskRepository: InMemoryTaskRepository(),
        noteRepository: InMemoryNoteRepository(),
        planRepository: InMemoryPlanRepository(<PlanEntry>[
          PlanEntry(
            id: 'p_edit',
            title: '原来归在紧急不重要',
            at: DateTime(2026, 12, 2, 9),
            quadrant: Quadrant.urgentNotImportant,
            createdAt: DateTime(2026, 12, 1, 8),
          ),
        ]),
        now: DateTime(2026, 12, 2, 9),
      );
      addTearDown(state.dispose);

      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(FocusFlowApp(appState: state));
      await tester.pumpAndSettle();
      await tester.tap(navItem('计划'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('原来归在紧急不重要').first);
      await tester.pumpAndSettle();
      expect(find.byType(PlanEditorSheet), findsOneWidget);

      // 原象限是选中态
      expect(
        tester
            .widget<Text>(inSheet(Quadrant.urgentNotImportant.label))
            .style
            ?.fontWeight,
        FontWeight.w600,
      );
      expect(
        tester.widget<Text>(inSheet('不加入四象限')).style?.fontWeight,
        FontWeight.w500,
      );

      final Finder target = inSheet(Quadrant.importantNotUrgent.label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();

      final Finder button = find.descendant(
        of: find.byType(PlanEditorSheet),
        matching: find.byType(FilledButton),
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));

      expect(state.planById('p_edit')!.quadrant, Quadrant.importantNotUrgent);
      expect(state.plansInQuadrant(Quadrant.urgentNotImportant), isEmpty);
    });
  });
}
