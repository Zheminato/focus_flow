import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../shared/models/focus_session.dart';
import '../../shared/models/inbox_note.dart';
import '../../shared/models/plan_entry.dart';
import '../../shared/models/task_item.dart';
import '../../shared/models/timer_group.dart';
import '../../features/date_events/r2/date_event.dart';
import '../../features/date_events/r2/date_event_repository.dart';
import '../database/database_schema.dart';

/// 备份文件读不出来的三种原因。
///
/// 分这么细是因为给用户的说法完全不同：
/// - [invalid]：压根不是 FocusFlow 的备份（选错文件了）；
/// - [incompatible]：是备份，但版本比当前应用新，不能读；
/// - [corrupt]：是这一版的备份，但内容坏了 / 自相矛盾，不能导入。
enum BackupProblem {
  /// 不是 JSON，或不是 FocusFlow 的备份文件
  invalid,

  /// 格式版本 / 数据库版本高于当前应用支持的
  incompatible,

  /// 字段缺失、id 重复、引用不存在等
  corrupt,
}

/// 备份校验失败。
class BackupException implements Exception {
  const BackupException(this.problem, [this.detail]);

  final BackupProblem problem;

  /// 具体是哪一条不对（日志与开发排查用，不直接展示给用户）
  final String? detail;

  @override
  String toString() =>
      'BackupException($problem${detail == null ? '' : ': $detail'})';
}

/// The database transaction succeeded, but the app's read model or another
/// post-commit step could not be refreshed. Do not report a rollback.
class BackupRestoreCommittedException implements Exception {
  const BackupRestoreCommittedException();
}

/// 一份备份文件的内容。
///
/// 结构（V1）：
/// ```json
/// {
///   "format": "focusflow.backup",
///   "formatVersion": 1,
///   "schemaVersion": 2,
///   "appVersion": "0.6.0+7",
///   "exportedAt": "2026-12-02T21:30:00.000",
///   "data": { "tasks": [], "plans": [], "notes": [], "timerGroups": [], "focusSessions": [] },
///   "preferences": { "copyStyle": "minimal", "themeMode": "system", ... },
///   "timer": { ... }        // 活动计时，导入时以暂停态恢复；没有则为 null
/// }
/// ```
@immutable
class BackupDocument {
  const BackupDocument({
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.exportedAt,
    required this.tasks,
    required this.plans,
    required this.notes,
    required this.groups,
    required this.sessions,
    this.preferences = const <String, Object?>{},
    this.timer,
    this.dateEvents = const [],
  });

  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final DateTime exportedAt;

  final List<TaskItem> tasks;
  final List<PlanEntry> plans;
  final List<InboxNote> notes;
  final List<TimerGroup> groups;
  final List<FocusSession> sessions;
  final List<R2DateEvent> dateEvents;

  /// 外观偏好（文案风格、明暗模式、配色）
  final Map<String, Object?> preferences;

  /// 活动计时（可能为 null：备份时没有正在进行的计时）
  final Map<String, Object?>? timer;

  bool get hasTimer => timer != null;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'format': BackupCodec.signature,
      'formatVersion': formatVersion,
      'schemaVersion': schemaVersion,
      'appVersion': appVersion,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'data': <String, Object?>{
        'tasks': <Object?>[for (final TaskItem task in tasks) task.toJson()],
        'plans': <Object?>[for (final PlanEntry plan in plans) plan.toJson()],
        'notes': <Object?>[for (final InboxNote note in notes) note.toJson()],
        'timerGroups': <Object?>[
          for (final TimerGroup group in groups) group.toJson(),
        ],
        if (formatVersion == BackupCodec.r2FormatVersion)
          'dateEvents': [
            for (final e in dateEvents) R2DateEventRepository.syncPayload(e),
          ],
        'focusSessions': <Object?>[
          for (final FocusSession session in sessions) session.toJson(),
        ],
      },
      'preferences': preferences,
      'timer': timer,
    };
  }
}

/// 备份文件的编码 / 解码与校验。
///
/// 校验放在导入前一次性做完（格式、版本、字段、id、外键、成员顺序），
/// 任何一处不对就整份拒绝，绝不做「能读多少读多少」——
/// 导入是整体替换，读一半等于毁掉用户现有数据。
class BackupCodec {
  const BackupCodec._();

  /// 文件里的格式标记
  static const String signature = 'focusflow.backup';

  /// 当前支持的格式版本
  static const int formatVersion = 1;
  static const int r2FormatVersion = 2;

  static const String fileNamePrefix = 'FocusFlow_Backup_';
  static const String fileNameSuffix = '.focusflow.json';

  /// `FocusFlow_Backup_2026-12-02.focusflow.json`
  static String fileName(DateTime exportedAt) {
    final String month = exportedAt.month.toString().padLeft(2, '0');
    final String day = exportedAt.day.toString().padLeft(2, '0');
    return '$fileNamePrefix${exportedAt.year}-$month-$day$fileNameSuffix';
  }

  /// 编码成带缩进的 UTF-8 文本（人眼可读，方便用户自己留档）
  static String encode(BackupDocument document) {
    return const JsonEncoder.withIndent('  ').convert(document.toJson());
  }

  /// 解析并校验一份备份文本；任何问题都抛 [BackupException]。
  static BackupDocument decode(String raw, {bool allowR2 = false}) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const BackupException(BackupProblem.invalid, '不是合法的 JSON');
    }
    if (decoded is! Map) {
      throw const BackupException(BackupProblem.invalid, '顶层不是对象');
    }
    if (decoded['format'] != signature) {
      throw const BackupException(BackupProblem.invalid, 'format 标记不匹配');
    }

    final Object? version = decoded['formatVersion'];
    if (version is! int || version <= 0) {
      throw const BackupException(BackupProblem.invalid, '缺少 formatVersion');
    }
    if (version > (allowR2 ? r2FormatVersion : formatVersion)) {
      throw BackupException(
        BackupProblem.incompatible,
        'formatVersion=$version',
      );
    }

    final Object? schema = decoded['schemaVersion'];
    if (schema is! int || schema <= 0) {
      throw const BackupException(BackupProblem.invalid, '缺少 schemaVersion');
    }
    if (schema > kDatabaseVersion) {
      throw BackupException(
        BackupProblem.incompatible,
        'schemaVersion=$schema',
      );
    }

    final Object? exportedAtRaw = decoded['exportedAt'];
    final DateTime? exportedAt = exportedAtRaw is String
        ? DateTime.tryParse(exportedAtRaw)
        : null;
    if (exportedAt == null) {
      throw const BackupException(BackupProblem.corrupt, 'exportedAt 不可解析');
    }

    final Object? data = decoded['data'];
    if (data is! Map) {
      throw const BackupException(BackupProblem.corrupt, '缺少 data');
    }

    final List<TaskItem> tasks = _parseList<TaskItem>(
      data['tasks'],
      'tasks',
      TaskItem.fromJson,
      (TaskItem item) => item.id,
    );
    final List<PlanEntry> plans = _parseList<PlanEntry>(
      data['plans'],
      'plans',
      PlanEntry.fromJson,
      (PlanEntry item) => item.id,
    );
    final List<InboxNote> notes = _parseList<InboxNote>(
      data['notes'],
      'notes',
      InboxNote.fromJson,
      (InboxNote item) => item.id,
    );
    final List<TimerGroup> groups = _parseList<TimerGroup>(
      data['timerGroups'],
      'timerGroups',
      TimerGroup.fromJson,
      (TimerGroup item) => item.id,
    );
    final List<FocusSession> sessions = _parseList<FocusSession>(
      data['focusSessions'],
      'focusSessions',
      FocusSession.fromJson,
      (FocusSession item) => item.id,
    );

    // 外键：计时集里的成员必须真的存在，否则导入后会有一项永远跑不到
    final Set<String> taskIds = <String>{
      for (final TaskItem task in tasks) task.id,
    };
    for (final TimerGroup group in groups) {
      for (final String taskId in group.taskIds) {
        if (!taskIds.contains(taskId)) {
          throw BackupException(
            BackupProblem.corrupt,
            '计时集 ${group.id} 引用了不存在的计时项 $taskId',
          );
        }
      }
    }

    final Object? preferences = decoded['preferences'];
    final Object? timer = decoded['timer'];
    if (timer != null && timer is! Map) {
      throw const BackupException(BackupProblem.corrupt, 'timer 不是对象');
    }

    return BackupDocument(
      formatVersion: version,
      schemaVersion: schema,
      appVersion: decoded['appVersion'] is String
          ? decoded['appVersion']! as String
          : '',
      exportedAt: exportedAt,
      tasks: tasks,
      plans: plans,
      notes: notes,
      groups: groups,
      sessions: sessions,
      dateEvents: version == r2FormatVersion
          ? _parseList<R2DateEvent>(
              data['dateEvents'],
              'dateEvents',
              (value) => value is Map<String, Object?>
                  ? R2DateEventRepository.parseSyncPayload(value)
                  : null,
              (event) => event.id,
            )
          : const [],
      preferences: preferences is Map
          ? preferences.map<String, Object?>(
              (Object? key, Object? value) =>
                  MapEntry<String, Object?>('$key', value),
            )
          : const <String, Object?>{},
      timer: timer is Map
          ? timer.map<String, Object?>(
              (Object? key, Object? value) =>
                  MapEntry<String, Object?>('$key', value),
            )
          : null,
    );
  }

  /// 逐个解析并检查 id：数组必须是数组，每一条都要能读出来且 id 不重复。
  static List<T> _parseList<T>(
    Object? raw,
    String field,
    T? Function(Object?) parse,
    String Function(T) idOf,
  ) {
    if (raw is! List) {
      throw BackupException(BackupProblem.corrupt, '$field 不是数组');
    }
    final List<T> items = <T>[];
    final Set<String> ids = <String>{};
    for (int i = 0; i < raw.length; i++) {
      final T? item = parse(raw[i]);
      if (item == null) {
        throw BackupException(BackupProblem.corrupt, '$field[$i] 字段不完整');
      }
      if (!ids.add(idOf(item))) {
        throw BackupException(
          BackupProblem.corrupt,
          '$field[$i] 的 id 重复：${idOf(item)}',
        );
      }
      items.add(item);
    }
    return items;
  }
}
