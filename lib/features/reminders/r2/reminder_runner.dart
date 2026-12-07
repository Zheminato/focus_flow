import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../app/state/app_state.dart';
import '../../date_events/r2/date_event_repository.dart';
import 'notice_ledger.dart';
import 'notice_projection.dart';

typedef R2NoticeDestination = ({
  R2NoticeKind kind,
  String id,
  R2Notice? source,
});

/// Opt-in preview scheduler. The process must still be running. Native success
/// means the shell accepted the request, not that a person saw it.
class R2ReminderRunner with WidgetsBindingObserver {
  R2ReminderRunner(
    this._state,
    this._dates,
    this._ledger, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final AppState _state;
  final R2DateEventRepository _dates;
  final R2NoticeLedger _ledger;
  static const _channel = MethodChannel('focus_flow/plan_notice');

  void Function(R2NoticeDestination target)? onActivate;
  final ValueNotifier<int> historyRevision = ValueNotifier(0);
  Future<List<R2NoticeHistoryEntry>> recentHistory() => _ledger.recentHistory();

  Future<void> markHistoryRead([String? key]) async {
    if (await _ledger.markHistoryRead(key, now: _clock())) {
      historyRevision.value++;
    }
  }

  Timer? _timer;
  bool _running = false;
  Future<void>? _deliveryInFlight;
  ({String presentedKey, R2Notice source})? _lastNativeNotice;

  void start() {
    if (_running) return;
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    _state.addListener(_tick);
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if ((call.method != 'activate' && call.method != 'snooze') ||
          args is! Map) {
        return;
      }
      final kind = switch (args['kind']) {
        'plan' => R2NoticeKind.plan,
        'dateEvent' => R2NoticeKind.dateEvent,
        _ => null,
      };
      final id = args['targetId'];
      if (kind != null && id is String && id.isNotEmpty) {
        final shown = _lastNativeNotice;
        final target = (
          kind: kind,
          id: id,
          source:
              shown?.presentedKey == args['noticeKey'] &&
                  shown?.source.targetId == id
              ? shown?.source
              : null,
        );
        if (call.method == 'snooze') {
          await snooze(target, const Duration(minutes: 10));
        } else {
          onActivate?.call(target);
          final key = args['noticeKey'];
          if (key is String && key.isNotEmpty) {
            try {
              await markHistoryRead(key);
            } catch (_) {
              // History must not obstruct the existing native click routing.
            }
          }
        }
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _tick());
    _tick();
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
    _state.removeListener(_tick);
    _channel.setMethodCallHandler(null);
    onActivate = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  void _tick() => unawaited(pollNow());

  @visibleForTesting
  Future<void> pollNow() => _deliveryInFlight ??= _deliver().whenComplete(() {
    _deliveryInFlight = null;
  });

  /// Invoked explicitly from the app after opening a notification.
  Future<bool> snooze(R2NoticeDestination target, Duration delay) async {
    final source = target.source;
    if (source == null ||
        delay <= Duration.zero ||
        delay > const Duration(days: 1)) {
      return false;
    }
    try {
      final current = await _recheckSource(source);
      if (current == null) return false;
      await _ledger.scheduleSnooze(
        R2SnoozedNotice(source: current, fireAt: _clock().add(delay)),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<R2Notice?> _recheckSource(R2Notice source) async {
    final start = source.due;
    final end = start.add(const Duration(microseconds: 1));
    if (source.kind == R2NoticeKind.plan) {
      final plan = _state.planById(source.targetId);
      return plan == null
          ? null
          : r2PlanNotices(
              plan,
              start: start,
              end: end,
            ).where((current) => current.key == source.key).firstOrNull;
    }
    final event = await _dates.get(source.targetId);
    final result = event == null
        ? null
        : r2DateEventNotice(event, start: start, end: end);
    return result?.key == source.key ? result : null;
  }

  Future<void> _deliver() async {
    if (!_running) return;
    try {
      final now = _clock();
      final start = now.subtract(const Duration(hours: 1));
      final end = now.add(const Duration(microseconds: 1));
      final events = await _dates.list();
      final scheduled = <R2Notice>[
        ..._state.planNoticesDueBetween(start, end),
        for (final event in events)
          ?r2DateEventNotice(event, start: start, end: end),
      ];
      final reminders =
          <({R2Notice source, R2SnoozedNotice? snooze})>[
            for (final notice in scheduled) (source: notice, snooze: null),
            for (final item in await _ledger.readySnoozes(
              start: start,
              end: end,
            ))
              (source: item.source, snooze: item),
          ]..sort(
            (a, b) => (a.snooze?.fireAt ?? a.source.due).compareTo(
              b.snooze?.fireAt ?? b.source.due,
            ),
          );
      for (final item in reminders) {
        if (!_running) return;
        final source = await _recheckSource(item.source);
        if (source == null) {
          if (item.snooze case final invalid?) {
            await _ledger.clearSnooze(invalid);
          }
          continue;
        }
        final notice = item.snooze?.presentation(source.title) ?? source;
        final accepted = await _ledger.dispatch(
          notice,
          now: now,
          handoff: (notice) async {
            if (!_running) return false;
            final latest = await _recheckSource(source);
            if (!_running || latest == null) return false;
            try {
              final accepted =
                  await _channel.invokeMethod<bool>('show', {
                    'kind': notice.kind.name,
                    'targetId': notice.targetId,
                    'title': latest.title,
                    'noticeKey': notice.key,
                  }) ??
                  false;
              if (accepted) {
                _lastNativeNotice = (presentedKey: notice.key, source: latest);
              }
              return accepted;
            } on MissingPluginException {
              return false;
            }
          },
        );
        if (accepted) {
          historyRevision.value++;
          if (item.snooze case final sent?) await _ledger.clearSnooze(sent);
          break; // Windows shell can show one reminder at a time.
        }
      }
    } catch (_) {
      // Keep input/drafts independent of platform delivery failures.
    }
  }
}
