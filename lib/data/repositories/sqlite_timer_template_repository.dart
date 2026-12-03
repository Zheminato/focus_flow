import 'package:sqflite/sqflite.dart';

import '../../features/timer/domain/timer_mode.dart';
import '../../shared/models/task_timer_config.dart';
import '../../shared/models/timer_template.dart';
import '../database/focus_flow_database.dart';
import '../database/write_queue.dart';
import 'timer_template_repository.dart';

/// [TimerTemplateRepository] 的 SQLite 实现。
class SqliteTimerTemplateRepository implements TimerTemplateRepository {
  SqliteTimerTemplateRepository._(this._database, this._templates);

  static Future<SqliteTimerTemplateRepository> load(
    FocusFlowDatabase database,
  ) async {
    final List<Map<String, Object?>> rows = await database.db.query(
      'timer_templates',
      orderBy: 'sort_order ASC',
    );
    final List<TimerTemplate> templates = <TimerTemplate>[];
    for (final Map<String, Object?> row in rows) {
      final TimerTemplate? template = _fromRow(row);
      if (template != null) {
        templates.add(template);
      }
    }
    final SqliteTimerTemplateRepository repository =
        SqliteTimerTemplateRepository._(database, templates);
    await repository._ensureBuiltins();
    return repository;
  }

  final FocusFlowDatabase _database;
  final List<TimerTemplate> _templates;
  final WriteQueue _writes = WriteQueue();

  /// 内置模板补齐：只补缺失的 id，不覆盖用户改过的参数。
  ///
  /// 这样「用户把深度工作改成 45 分钟」能保留，而删了内置模板的库
  /// 下次启动又能恢复出来——内置模板应当是能力，不是易失数据。
  Future<void> _ensureBuiltins() async {
    for (final TimerTemplate builtin in TimerTemplate.builtins()) {
      if (findById(builtin.id) != null) {
        continue;
      }
      _templates.add(builtin);
      await _database.db.insert(
        'timer_templates',
        _toRow(builtin),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  @override
  List<TimerTemplate> readAll() {
    final List<TimerTemplate> sorted = List<TimerTemplate>.of(_templates)
      ..sort((TimerTemplate a, TimerTemplate b) {
        if (a.builtin != b.builtin) {
          return a.builtin ? -1 : 1;
        }
        return a.sortOrder.compareTo(b.sortOrder);
      });
    return List<TimerTemplate>.unmodifiable(sorted);
  }

  @override
  TimerTemplate? findById(String id) {
    for (final TimerTemplate template in _templates) {
      if (template.id == id) {
        return template;
      }
    }
    return null;
  }

  @override
  void insert(TimerTemplate template) {
    _templates.add(template);
    _writes.add(() => _database.db.insert(
      'timer_templates',
      _toRow(template),
      conflictAlgorithm: ConflictAlgorithm.replace,
    ));
  }

  @override
  void update(TimerTemplate template) {
    final int index = _templates.indexWhere(
      (TimerTemplate item) => item.id == template.id,
    );
    if (index == -1) {
      return;
    }
    _templates[index] = template;
    _writes.add(() => _database.db.update(
      'timer_templates',
      _toRow(template),
      where: 'id = ?',
      whereArgs: <Object?>[template.id],
    ));
  }

  @override
  bool delete(String id) {
    final int index = _templates.indexWhere((TimerTemplate item) => item.id == id);
    if (index == -1 || _templates[index].builtin) {
      return false;
    }
    _templates.removeAt(index);
    _writes.add(
      () => _database.db.delete(
        'timer_templates',
        where: 'id = ?',
        whereArgs: <Object?>[id],
      ),
    );
    return true;
  }

  Future<void> flush() => _writes.flush();

  Future<void> reload() async {
    final List<Map<String, Object?>> rows = await _database.db.query(
      'timer_templates',
      orderBy: 'sort_order ASC',
    );
    _templates.clear();
    for (final Map<String, Object?> row in rows) {
      final TimerTemplate? template = _fromRow(row);
      if (template != null) {
        _templates.add(template);
      }
    }
    await _ensureBuiltins();
  }

  Future<void> replaceAllIn(Transaction txn, List<TimerTemplate> items) async {
    await txn.delete('timer_templates');
    for (final TimerTemplate template in items) {
      await txn.insert(
        'timer_templates',
        _toRow(template),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  static Map<String, Object?> _toRow(TimerTemplate template) {
    final TaskTimerConfig c = template.config;
    return <String, Object?>{
      'id': template.id,
      'name': template.name,
      'builtin': template.builtin ? 1 : 0,
      'mode': c.mode.storageValue,
      'countdown_minutes': c.countdownMinutes,
      'focus_minutes': c.focusMinutes,
      'short_break_minutes': c.shortBreakMinutes,
      'long_break_minutes': c.longBreakMinutes,
      'long_break_interval': c.longBreakInterval,
      'target_focus_rounds': c.targetFocusRounds,
      'sort_order': template.sortOrder,
      'created_at': template.createdAt.millisecondsSinceEpoch,
    };
  }

  static TimerTemplate? _fromRow(Map<String, Object?> row) {
    final Object? id = row['id'];
    final Object? name = row['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      return null;
    }
    final Object? createdAt = row['created_at'];
    final Object? order = row['sort_order'];
    return TimerTemplate(
      id: id,
      name: name,
      builtin: row['builtin'] == 1,
      sortOrder: order is int ? order : 0,
      createdAt: createdAt is int
          ? DateTime.fromMillisecondsSinceEpoch(createdAt)
          : DateTime.now(),
      config: TaskTimerConfig(
        // 模板里的模式非法时回落番茄钟：模板的语义就是「预设一段专注」
        mode: TimerMode.fromStorage(row['mode'] as String?) ?? TimerMode.pomodoro,
        countdownMinutes: _int(row['countdown_minutes'], 25),
        focusMinutes: _int(row['focus_minutes'], 25),
        shortBreakMinutes: _int(row['short_break_minutes'], 5),
        longBreakMinutes: _int(row['long_break_minutes'], 15),
        longBreakInterval: _int(row['long_break_interval'], 4),
        targetFocusRounds: _int(row['target_focus_rounds'], 1),
      ).normalized(),
    );
  }

  static int _int(Object? value, int fallback) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return fallback;
  }
}
