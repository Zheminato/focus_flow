import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/data/repositories/prefs_plan_repository.dart';
import 'package:focus_flow/data/storage/json_store.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlanEntry _plan(String id, {String title = '安排一件事'}) {
  return PlanEntry(
    id: id,
    title: title,
    at: DateTime(2026, 12, 1, 9),
    createdAt: DateTime(2026, 12, 1, 8),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PrefsPlanRepository', () {
    test('首次装配写入 seed，第二次读到同一批数据', () async {
      final PrefsPlanRepository first = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('p1'), _plan('p2')],
      );
      expect(first.readAll().length, 2);
      await first.flush();

      final PrefsPlanRepository second = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('不该出现')],
      );
      expect(
        second.readAll().map((PlanEntry p) => p.id),
        <String>['p1', 'p2'],
      );
    });

    test('新增 / 修改 / 删除都会落盘', () async {
      final PrefsPlanRepository repo = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('p1', title: '原计划')],
      );
      repo.insert(_plan('p2', title: '新计划'));
      repo.update(_plan('p1', title: '改过的计划'));
      await repo.flush();

      final PrefsPlanRepository reloaded = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[],
      );
      expect(reloaded.readAll().length, 2);
      expect(reloaded.findById('p1')!.title, '改过的计划');
      expect(reloaded.findById('p2')!.title, '新计划');

      expect(reloaded.delete('p2'), isTrue);
      expect(reloaded.delete('p2'), isFalse);
      await reloaded.flush();

      final PrefsPlanRepository third = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[],
      );
      expect(third.readAll().map((PlanEntry p) => p.id), <String>['p1']);
    });

    test('全部删空后重启不会把演示计划重新插回来', () async {
      final PrefsPlanRepository repo = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('only')],
      );
      repo.delete('only');
      await repo.flush();

      final PrefsPlanRepository reloaded = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('演示计划')],
      );
      expect(reloaded.readAll(), isEmpty);
    });

    test('本地数据损坏时回落 seed 且不抛异常', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        StorageKeys.plans: '坏掉的内容',
      });
      final PrefsPlanRepository repo = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('fallback')],
      );
      expect(repo.readAll().map((PlanEntry p) => p.id), <String>['fallback']);
    });

    test('计划与待办存在不同的 key 下，互不覆盖', () async {
      final PrefsPlanRepository repo = await PrefsPlanRepository.load(
        seed: () => <PlanEntry>[_plan('p1')],
      );
      await repo.flush();

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(StorageKeys.plans), isNotNull);
      expect(prefs.getString(StorageKeys.tasks), isNull);
    });
  });
}
