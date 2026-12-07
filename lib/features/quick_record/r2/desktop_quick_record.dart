import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/state/app_state.dart';
import '../../../shared/models/quadrant.dart';
import '../../plans/r2/intake/commit_plan_draft.dart';
import '../../plans/r2/intake/natural_plan_parser.dart';
import '../../plans/r2/intake/smart_intake_preference.dart';
import 'quick_record_plan_session.dart';

/// Persisted to the active preview's local preferences, never to OS settings.
class DesktopQuickRecordShortcut {
  const DesktopQuickRecordShortcut({
    this.enabled = true,
    this.modifiers = defaultModifiers,
    this.key = 0x4e,
  });

  static const alt = 0x01, control = 0x02, shift = 0x04;
  static const defaultModifiers = alt | control;
  static const storageKey = 'r2.quick_record.shortcut';
  final bool enabled;
  final int modifiers;
  final int key;

  bool get isValid =>
      (modifiers & ~(alt | control | shift)) == 0 &&
      (modifiers & (alt | control)) != 0 &&
      ((key >= 0x41 && key <= 0x5a) ||
          (key >= 0x30 && key <= 0x39) ||
          (key >= 0x70 && key <= 0x7b));

  String get label => [
    if (modifiers & control != 0) 'Ctrl',
    if (modifiers & alt != 0) 'Alt',
    if (modifiers & shift != 0) 'Shift',
    key >= 0x70 ? 'F${key - 0x70 + 1}' : String.fromCharCode(key),
  ].join('+');

  DesktopQuickRecordShortcut copyWith({
    bool? enabled,
    int? modifiers,
    int? key,
  }) => DesktopQuickRecordShortcut(
    enabled: enabled ?? this.enabled,
    modifiers: modifiers ?? this.modifiers,
    key: key ?? this.key,
  );
  Map<String, Object> get values => {
    'enabled': enabled,
    'modifiers': modifiers,
    'key': key,
  };

  static DesktopQuickRecordShortcut decode(String? saved) {
    if (saved == null) return const DesktopQuickRecordShortcut();
    try {
      final value = jsonDecode(saved);
      if (value is Map &&
          value['enabled'] is bool &&
          value['modifiers'] is int &&
          value['key'] is int) {
        final decoded = DesktopQuickRecordShortcut(
          enabled: value['enabled'] as bool,
          modifiers: value['modifiers'] as int,
          key: value['key'] as int,
        );
        if (decoded.isValid) return decoded;
      }
    } on FormatException {
      // Recover to the original shortcut from invalid stored metadata.
    }
    return const DesktopQuickRecordShortcut();
  }

  static Future<DesktopQuickRecordShortcut> read() async =>
      decode((await SharedPreferences.getInstance()).getString(storageKey));
}

enum QuickRecordConfigResult { applied, unavailable, storageError }

/// Only installed by the isolated Windows launch. The native window never reads
/// SQLite directly and receives only the outcome, not personal data.
abstract final class DesktopQuickRecord {
  static const _channel = MethodChannel('focus_flow/quick_record');
  static bool? _startupBindingAccepted;
  static Future<bool> Function(QuickRecordHandoff)? handoffEditor;
  static bool? get startupBindingAccepted => _startupBindingAccepted;

  static Future<bool> register(AppState state) async {
    final planSession = QuickRecordPlanSession(state);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'smartDefault') return R2SmartIntakePreference.read();
      if (call.method != 'submit' &&
          call.method != 'preview' &&
          call.method != 'handoff') {
        throw MissingPluginException(call.method);
      }
      final args = call.arguments;
      if (args is! Map || args['mode'] is! String || args['text'] is! String) {
        return {'ok': false, 'message': '无法读取草稿，原文仍保留。'};
      }
      final mode = args['mode'] as String;
      final raw = args['text'] as String;
      final category = args['quadrant'];
      final quadrant = category is String
          ? Quadrant.values.where((value) => value.name == category).firstOrNull
          : null;
      if (mode != 'note' && category != null && quadrant == null) {
        return {'ok': false, 'message': '无效的象限，原文仍保留。'};
      }
      if (call.method == 'handoff') {
        final editor = handoffEditor;
        final schedule = args['schedule'];
        final seed = planSession.handoff(
          mode: mode,
          raw: raw,
          schedule: schedule is String ? schedule : '',
          useDefaultReminder: args['useDefaultReminder'] != false,
          quadrant: quadrant,
        );
        if (editor == null || seed == null) {
          return {'ok': false, 'message': '不能打开完整编辑器，原文仍保留。'};
        }
        try {
          if (await editor(seed)) {
            planSession.clear();
            return {'ok': true};
          }
        } catch (_) {
          // Native draft stays intact on cancel, busy editor or dispatch failure.
        }
        return {'ok': false, 'message': '未保存，快捷记录草稿仍保留。'};
      }
      if (mode == 'note') {
        if (call.method != 'submit') return {'ok': false};
        planSession.clear();
        return submit(state, mode: mode, raw: raw);
      }
      final schedule = args['schedule'];
      return planSession.handle(
        mode: mode,
        raw: raw,
        schedule: schedule is String ? schedule : '',
        confirmed: call.method == 'submit',
        revision: args['revision'] is int ? args['revision'] as int : -1,
        useDefaultReminder: args['useDefaultReminder'] != false,
        quadrant: quadrant,
      );
    });
    try {
      final accepted = await _configure(
        await DesktopQuickRecordShortcut.read(),
      );
      _startupBindingAccepted = accepted;
      return accepted;
    } catch (_) {
      _startupBindingAccepted = false;
      return false;
    }
  }

  static Future<QuickRecordConfigResult> saveShortcut(
    DesktopQuickRecordShortcut candidate,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final before = DesktopQuickRecordShortcut.decode(
      prefs.getString(DesktopQuickRecordShortcut.storageKey),
    );
    if (!candidate.isValid || !await _configure(candidate)) {
      return QuickRecordConfigResult.unavailable;
    }
    try {
      if (await prefs.setString(
        DesktopQuickRecordShortcut.storageKey,
        jsonEncode(candidate.values),
      )) {
        _startupBindingAccepted = true;
        return QuickRecordConfigResult.applied;
      }
    } catch (_) {
      // Keep native registration consistent with the committed preference.
    }
    await _configure(before);
    try {
      await prefs.reload();
    } catch (_) {
      // A failed preference reload is still reported as a save failure.
    }
    return QuickRecordConfigResult.storageError;
  }

  static Future<bool> _configure(DesktopQuickRecordShortcut config) async {
    try {
      return await _channel.invokeMethod<bool>('configure', config.values) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<Map<String, Object>> submit(
    AppState state, {
    required String mode,
    required String raw,
    DateTime? now,
  }) async {
    if (raw.trim().isEmpty || raw.length > 16000) {
      return {'ok': false, 'message': '请输入不超过 16000 字的内容。'};
    }
    try {
      if (mode == 'note' && await state.saveRawIntakeToInbox(raw)) {
        return {'ok': true};
      }
      if (mode == 'plan') {
        final draft = const NaturalPlanParser().parse(
          raw,
          now: now ?? DateTime.now(),
        );
        final plan = await commitR2PlanDraft(state, draft);
        if (plan != null) return {'ok': true};
        return {'ok': false, 'message': '请补全明确的日期和时刻，或切回随记保存原文。'};
      }
      return {'ok': false, 'message': '未能保存，原文仍保留。'};
    } catch (_) {
      return {'ok': false, 'message': '写入失败，草稿仍保留。'};
    }
  }
}
