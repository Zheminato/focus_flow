import 'package:sqflite/sqflite.dart';

import '../../shared/models/plan_entry.dart';
import '../../shared/models/plan_series.dart';
import '../../shared/models/quadrant.dart';
import '../../shared/models/recurrence_rule.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import '../sync/sync_change_log.dart';
import 'plan_series_repository.dart';

/// [PlanSeriesRepository] 的 SQLite 实现。
class SqlitePlanSeriesRepository implements PlanSeriesRepository {
  SqlitePlanSeriesRepository._(this._database, this._series, this._skipped);

  static Future<SqlitePlanSeriesRepository> load(
    FocusFlowDatabase database,
  ) async {
    final List<PlanSeries> series = <PlanSeries>[];
    for (final Map<String, Object?> row
        in await database.db.query('plan_series')) {
      final PlanSeries? item = _fromRow(row);
      if (item != null) {
        series.add(item);
      }
    }
    final Map<String, Set<String>> skipped = <String, Set<String>>{};
    for (final Map<String, Object?> row
        in await database.db.query('plan_exceptions')) {
      final Object? seriesId = row['series_id'];
      final Object? key = row['occurrence_key'];
      if (row['kind'] == 'skipped' && seriesId is String && key is String) {
        skipped.putIfAbsent(seriesId, () => <String>{}).add(key);
      }
    }
    return SqlitePlanSeriesRepository._(database, series, skipped);
  }

  final FocusFlowDatabase _database;
  final List<PlanSeries> _series;
  final Map<String, Set<String>> _skipped;
  final WriteQueue _writes = WriteQueue();

  @override
  List<PlanSeries> readAll() => List<PlanSeries>.unmodifiable(_series);

  @override
  PlanSeries? findById(String id) {
    for (final PlanSeries item in _series) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  @override
  void insert(PlanSeries series) {
    _series.add(series);
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.insert(
        'plan_series',
        _toRow(series),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'planSeries',
        id: series.id,
        payload: series.toJson(),
      );
    }));
  }

  @override
  void update(PlanSeries series) {
    final int index = _series.indexWhere((PlanSeries item) => item.id == series.id);
    if (index == -1) {
      return;
    }
    _series[index] = series;
    _writes.add(() => _database.db.transaction((Transaction txn) async {
      await txn.update(
        'plan_series',
        _toRow(series),
        where: 'id = ?',
        whereArgs: <Object?>[series.id],
      );
      await SyncChangeLog.upsert(
        txn,
        entity: 'planSeries',
        id: series.id,
        payload: series.toJson(),
      );
    }));
  }

  @override
  bool delete(String id) {
    final int index = _series.indexWhere((PlanSeries item) => item.id == id);
    if (index == -1) {
      return false;
    }
    _series.removeAt(index);
    _skipped.remove(id);
    _writes.add(() async {
      await _database.db.transaction((Transaction txn) async {
        await txn.delete(
          'plan_exceptions',
          where: 'series_id = ?',
          whereArgs: <Object?>[id],
        );
        await txn.delete('plan_series', where: 'id = ?', whereArgs: <Object?>[id]);
        await SyncChangeLog.delete(txn, entity: 'planSeries', id: id);
      });
    });
    return true;
  }

  @override
  Set<String> skippedKeys(String seriesId) =>
      Set<String>.unmodifiable(_skipped[seriesId] ?? const <String>{});

  @override
  void markSkipped(String seriesId, String occurrenceKey) {
    _skipped.putIfAbsent(seriesId, () => <String>{}).add(occurrenceKey);
    _writes.add(() => _database.db.insert(
      'plan_exceptions',
      <String, Object?>{
        'series_id': seriesId,
        'occurrence_key': occurrenceKey,
        'kind': 'skipped',
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    ));
  }

  @override
  void clearSkipped(String seriesId, String occurrenceKey) {
    _skipped[seriesId]?.remove(occurrenceKey);
    _writes.add(() => _database.db.delete(
      'plan_exceptions',
      where: 'series_id = ? AND occurrence_key = ?',
      whereArgs: <Object?>[seriesId, occurrenceKey],
    ));
  }

  Future<void> flush() => _writes.flush();

  Future<void> reload() async {
    final SqlitePlanSeriesRepository fresh = await load(_database);
    _series
      ..clear()
      ..addAll(fresh._series);
    _skipped
      ..clear()
      ..addAll(fresh._skipped);
  }

  Future<void> replaceAllIn(
    Transaction txn,
    List<PlanSeries> series, {
    Map<String, Set<String>> skipped = const <String, Set<String>>{},
  }) async {
    await txn.delete('plan_exceptions');
    await txn.delete('plan_series');
    for (final PlanSeries item in series) {
      await txn.insert(
        'plan_series',
        _toRow(item),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final MapEntry<String, Set<String>> entry in skipped.entries) {
      for (final String key in entry.value) {
        await txn.insert(
          'plan_exceptions',
          <String, Object?>{
            'series_id': entry.key,
            'occurrence_key': key,
            'kind': 'skipped',
            'created_at': DateTime.now().millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }
  }

  static Map<String, Object?> _toRow(PlanSeries series) {
    final RecurrenceRule rule = series.rule;
    return <String, Object?>{
      'id': series.id,
      'title': series.title,
      'note': series.note,
      'quadrant': series.quadrant.name,
      'start_at': series.startAt.millisecondsSinceEpoch,
      'end_at': series.endAt?.millisecondsSinceEpoch,
      'all_day': series.allDay ? 1 : 0,
      'freq': rule.freq.storageValue,
      'step': rule.step,
      'by_weekday': (rule.weekdays.toList()..sort()).join(','),
      'by_month_day': rule.monthDay,
      'until_at': rule.until?.millisecondsSinceEpoch,
      'archived': series.archived ? 1 : 0,
      'remind_before': series.remindBeforeMinutes,
      'remind_due': series.remindDue ? 1 : 0,
      'tag_ids': series.tagIds.join(','),
      'created_at': series.createdAt.millisecondsSinceEpoch,
      'updated_at': series.updatedAt?.millisecondsSinceEpoch ?? 0,
    };
  }

  static PlanSeries? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? title = row['title'];
    final Object? startAt = row['start_at'];
    if (id is! String || id.isEmpty || title is! String || startAt is! int) {
      return null;
    }
    final RecurrenceFreq? freq = RecurrenceFreq.fromStorage(row['freq'] as String?);
    if (freq == null) {
      return null;
    }
    final Set<int> weekdays = <int>{};
    final Object? rawDays = row['by_weekday'];
    if (rawDays is String && rawDays.isNotEmpty) {
      for (final String part in rawDays.split(',')) {
        final int? day = int.tryParse(part.trim());
        if (day != null && day >= 1 && day <= 7) {
          weekdays.add(day);
        }
      }
    }
    final Object? monthDay = row['by_month_day'];
    final Object? until = row['until_at'];
    final Object? endAt = row['end_at'];
    final Object? remind = row['remind_before'];
    final Object? createdAt = row['created_at'];
    final Object? updatedAt = row['updated_at'];

    return PlanSeries(
      id: id,
      title: title,
      note: row['note'] is String ? row['note']! as String : '',
      quadrant: _quadrantOf(row['quadrant']),
      startAt: DateTime.fromMillisecondsSinceEpoch(startAt),
      endAt: endAt is int ? DateTime.fromMillisecondsSinceEpoch(endAt) : null,
      allDay: row['all_day'] == 1,
      rule: RecurrenceRule(
        freq: freq,
        step: row['step'] is int && (row['step']! as int) >= 1
            ? row['step']! as int
            : 1,
        weekdays: Set<int>.unmodifiable(weekdays),
        monthDay: monthDay is int && monthDay >= 1 && monthDay <= 31
            ? monthDay
            : null,
        until: until is int ? DateTime.fromMillisecondsSinceEpoch(until) : null,
      ),
      archived: row['archived'] == 1,
      remindBeforeMinutes:
          remind is int && remind >= 0 && remind <= PlanEntry.maxRemindMinutes
          ? remind
          : PlanEntry.remindOff,
      remindDue: row['remind_due'] == 1,
      tagIds: _tagIdsOf(row['tag_ids']),
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : DateTime.fromMillisecondsSinceEpoch(startAt),
      updatedAt: updatedAt is int && updatedAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(updatedAt)
          : null,
    );
  }

  static List<String> _tagIdsOf(Object? value) {
    if (value is! String || value.isEmpty) {
      return const <String>[];
    }
    final List<String> ids = <String>[];
    for (final String part in value.split(',')) {
      final String id = part.trim();
      if (id.isNotEmpty && !ids.contains(id)) {
        ids.add(id);
      }
    }
    return List<String>.unmodifiable(ids);
  }

  static Quadrant _quadrantOf(Object? value) {
    if (value is String) {
      for (final Quadrant quadrant in Quadrant.values) {
        if (quadrant.name == value) {
          return quadrant;
        }
      }
    }
    return Quadrant.importantNotUrgent;
  }
}
