import '../../../../shared/models/plan_reminder.dart';
import '../../../../shared/models/quadrant.dart';
import '../recurrence/recurrence_engine.dart';

enum PlanIntakeField {
  title,
  scheduleDate,
  scheduleTime,
  deadlineDate,
  deadlineTime,
  repeat,
  repeatUntil,
  repeatCount,
  reminderMinutes,
  quadrant,
}

enum PlanIntakeSource { explicit, context, manual, suggested, inherited }

enum PlanIntakeRepeatKind {
  daily,
  workdays,
  weekly,
  intervalDays,
  monthly,
  monthlyLastDay,
  monthlyNthWeekday,
  yearly,
  afterCompletion,
}

class PlanIntakeRepeat {
  const PlanIntakeRepeat(
    this.kind, {
    this.interval = 1,
    this.weekdays = const [],
    this.month,
    this.day,
    this.nth,
  });

  final PlanIntakeRepeatKind kind;
  final int interval;
  final List<int> weekdays;
  final int? month;
  final int? day;
  final int? nth;

  bool allows(DateTime dayValue) => switch (kind) {
    PlanIntakeRepeatKind.workdays => dayValue.weekday <= 5,
    PlanIntakeRepeatKind.weekly =>
      weekdays.isEmpty || weekdays.contains(dayValue.weekday),
    PlanIntakeRepeatKind.monthly => day == null || day == dayValue.day,
    PlanIntakeRepeatKind.monthlyLastDay =>
      DateTime(dayValue.year, dayValue.month, dayValue.day + 1).month !=
          dayValue.month,
    PlanIntakeRepeatKind.monthlyNthWeekday =>
      weekdays.length == 1 &&
          dayValue.weekday == weekdays.single &&
          (nth == -1
              ? DateTime(
                      dayValue.year,
                      dayValue.month,
                      dayValue.day + 7,
                    ).month !=
                    dayValue.month
              : (dayValue.day - 1) ~/ 7 + 1 == nth),
    PlanIntakeRepeatKind.yearly =>
      (month == null || month == dayValue.month) &&
          (day == null || day == dayValue.day),
    _ => true,
  };
}

class PlanIntakeSpan {
  const PlanIntakeSpan(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

class PlanIntakeCandidate {
  const PlanIntakeCandidate(this.value, this.source, [this.spans = const []]);
  final Object value;
  final PlanIntakeSource source;
  final List<PlanIntakeSpan> spans;
}

class PlanIntakeIssue {
  const PlanIntakeIssue(
    this.code,
    this.message, {
    this.blocking = true,
    this.field,
    this.spans = const [],
  });
  final String code;
  final String message;
  final bool blocking;
  final PlanIntakeField? field;
  final List<PlanIntakeSpan> spans;
}

class PlanIntakeDraft {
  PlanIntakeDraft._(
    this.rawText,
    this.unrecognizedText,
    this.title,
    Map<PlanIntakeField, PlanIntakeCandidate> fields,
    List<PlanIntakeIssue> issues,
    Set<PlanIntakeField> missing,
    Set<PlanIntakeField> dismissed, {
    Iterable<PlanReminder> manualReminders = const [],
    Map<PlanReminder, List<PlanIntakeSpan>> parsedReminders = const {},
    Set<PlanReminder> dismissedReminders = const {},
    List<DateTime> legalStartDates = const [],
    this.defaultReminderMinutes,
    this.defaultReminderResolved = false,
    this.literalRaw = false,
  }) : legalStartDates = List.unmodifiable(legalStartDates),
       manualReminders = List.unmodifiable(manualReminders),
       parsedReminders = Map.unmodifiable(
         parsedReminders.map(
           (rule, spans) =>
               MapEntry(rule, List<PlanIntakeSpan>.unmodifiable(spans)),
         ),
       ),
       dismissedReminders = Set.unmodifiable(dismissedReminders),
       fields = Map.unmodifiable(fields),
       issues = List.unmodifiable(issues),
       missing = Set.unmodifiable(missing),
       dismissed = Set.unmodifiable(dismissed);
  final String rawText;
  final String unrecognizedText;
  final String title;
  final Map<PlanIntakeField, PlanIntakeCandidate> fields;
  final List<PlanIntakeIssue> issues;
  final Set<PlanIntakeField> missing;
  final Set<PlanIntakeField> dismissed;
  final List<PlanReminder> manualReminders;
  final Map<PlanReminder, List<PlanIntakeSpan>> parsedReminders;
  final Set<PlanReminder> dismissedReminders;
  final List<DateTime> legalStartDates;
  final int? defaultReminderMinutes;
  final bool defaultReminderResolved;
  final bool literalRaw;

  // Explicit rules, explicit refusal, or dismissed/ambiguous reminder text
  // must never fall through to a global default.
  bool get allowsDefaultReminder =>
      !fields.containsKey(PlanIntakeField.reminderMinutes) &&
      !dismissed.contains(PlanIntakeField.reminderMinutes) &&
      !issues.any((issue) => issue.field == PlanIntakeField.reminderMinutes) &&
      dismissedReminders.isEmpty &&
      parsedReminders.isEmpty &&
      manualReminders.isEmpty &&
      !RegExp(r'(?:不(?:用|需(?:要)?|要)|无需|取消)[，,。\s]*提醒').hasMatch(rawText);
  RecurrenceRule? get recurrenceRule => _asRule(
    value<PlanIntakeRepeat>(PlanIntakeField.repeat),
    value<DateTime>(PlanIntakeField.repeatUntil),
    value<int>(PlanIntakeField.repeatCount),
  );
  List<PlanReminder> get additionalReminders =>
      List.unmodifiable({...parsedReminders.keys, ...manualReminders});

  PlanIntakeDraft withAdditionalReminders(Iterable<PlanReminder> rules) =>
      PlanIntakeDraft._(
        rawText,
        unrecognizedText,
        title,
        fields,
        issues,
        missing,
        dismissed,
        manualReminders: rules,
        parsedReminders: parsedReminders,
        dismissedReminders: dismissedReminders,
        legalStartDates: legalStartDates,
        defaultReminderMinutes: defaultReminderMinutes,
        defaultReminderResolved: defaultReminderResolved,
        literalRaw: literalRaw,
      );

  /// Preserve a literal capture when a fresh editor opens in manual mode.
  PlanIntakeDraft withLiteralRawText(String raw) => PlanIntakeDraft._(
    raw,
    raw,
    title,
    fields,
    issues,
    missing,
    dismissed,
    manualReminders: manualReminders,
    parsedReminders: parsedReminders,
    dismissedReminders: dismissedReminders,
    legalStartDates: legalStartDates,
    defaultReminderMinutes: defaultReminderMinutes,
    defaultReminderResolved: defaultReminderResolved,
    literalRaw: true,
  );

  PlanIntakeDraft withDefaultReminder(int? minutes) => PlanIntakeDraft._(
    rawText,
    unrecognizedText,
    title,
    fields,
    issues,
    missing,
    dismissed,
    manualReminders: manualReminders,
    parsedReminders: parsedReminders,
    dismissedReminders: dismissedReminders,
    legalStartDates: legalStartDates,
    defaultReminderResolved: true,
    literalRaw: literalRaw,
    defaultReminderMinutes: minutes,
  );

  bool get canSubmit =>
      missing.isEmpty &&
      !issues.any((i) => i.blocking) &&
      (fields.containsKey(PlanIntakeField.deadlineDate) ||
          !additionalReminders.any(
            (r) => r.basis == PlanReminderBasis.deadline,
          ));
  T? value<T>(PlanIntakeField field) => fields[field]?.value as T?;
}

RecurrenceRule? _asRule(
  PlanIntakeRepeat? repeat,
  DateTime? until,
  int? count,
) => repeat == null
    ? null
    : RecurrenceRule(
        frequency: switch (repeat.kind) {
          PlanIntakeRepeatKind.daily ||
          PlanIntakeRepeatKind.intervalDays => RecurrenceFrequency.daily,
          PlanIntakeRepeatKind.workdays => RecurrenceFrequency.workdays,
          PlanIntakeRepeatKind.weekly => RecurrenceFrequency.weekly,
          PlanIntakeRepeatKind.monthly ||
          PlanIntakeRepeatKind.monthlyLastDay ||
          PlanIntakeRepeatKind.monthlyNthWeekday => RecurrenceFrequency.monthly,
          PlanIntakeRepeatKind.yearly => RecurrenceFrequency.yearly,
          PlanIntakeRepeatKind.afterCompletion =>
            RecurrenceFrequency.afterCompletion,
        },
        interval: repeat.interval,
        weekdays: repeat.kind == PlanIntakeRepeatKind.monthlyNthWeekday
            ? const {}
            : repeat.weekdays.toSet(),
        dayOfMonth: repeat.day,
        monthOfYear: repeat.month,
        monthlyPattern: switch (repeat.kind) {
          PlanIntakeRepeatKind.monthlyLastDay => MonthlyPattern.lastDay,
          PlanIntakeRepeatKind.monthlyNthWeekday => MonthlyPattern.nthWeekday,
          _ => MonthlyPattern.day,
        },
        nth: repeat.nth,
        weekday: repeat.kind == PlanIntakeRepeatKind.monthlyNthWeekday
            ? repeat.weekdays.single
            : null,
        until: until,
        count: count,
      );

typedef _F = PlanIntakeField;
typedef _S = PlanIntakeSource;
typedef _K = PlanIntakeRepeatKind;
const _n = r'[0-9零〇一二两三四五六七八九十百千]+';

/// Interprets a known subset of Chinese, with no environment or I/O dependency.
/// DateTime values are civil local days; time fields are minutes after midnight.
class NaturalPlanParser {
  const NaturalPlanParser();

  PlanIntakeDraft parse(
    String text, {
    required DateTime now,
    Map<PlanIntakeField, Object> context = const {},
    Map<PlanIntakeField, Object> manual = const {},
    Set<PlanIntakeField> dismissed = const {},
    Set<PlanReminder> dismissedReminders = const {},
  }) => _Parse(
    text,
    now.toLocal(),
    context,
    manual,
    dismissed,
    dismissedReminders,
  ).run();
}

int? _num(String? text) {
  if (text == null || text.isEmpty) return null;
  final arabic = int.tryParse(text);
  if (arabic != null) return arabic;
  const digits = '零一二三四五六七八九';
  final normalized = text.replaceAll('〇', '零').replaceAll('两', '二');
  if (!RegExp(r'[十百千]').hasMatch(normalized)) {
    final codes = normalized.split('').map(digits.indexOf).toList();
    return codes.contains(-1) ? null : int.tryParse(codes.join());
  }
  int total = 0, current = 0, lastUnit = 10000;
  for (final char in normalized.split('')) {
    final unit = const {'十': 10, '百': 100, '千': 1000}[char];
    if (unit != null) {
      if (unit >= lastUnit) return null;
      total += (current == 0 ? 1 : current) * unit;
      current = 0;
      lastUnit = unit;
    } else {
      current = digits.indexOf(char);
      if (current < 0) return null;
    }
  }
  return total + current;
}

DateTime _civil(DateTime value) => DateTime(value.year, value.month, value.day);
DateTime _days(DateTime value, int amount) =>
    DateTime(value.year, value.month, value.day + amount);
DateTime? _date(int year, int month, int day) {
  if (year < 1 ||
      year > 9999 ||
      month < 1 ||
      month > 12 ||
      day < 1 ||
      day > 31) {
    return null;
  }
  final value = DateTime(year, month, day);
  return value.month == month && value.day == day ? value : null;
}

int _weekday(String char) => const {
  '一': 1,
  '二': 2,
  '三': 3,
  '四': 4,
  '五': 5,
  '六': 6,
  '日': 7,
  '天': 7,
}[char]!;

Iterable<RegExpMatch> _matches(String pattern, String source) =>
    RegExp(pattern).allMatches(source);

class _Parse {
  _Parse(
    this.raw,
    this.now,
    this.context,
    this.manual,
    this.dismissed,
    this.dismissedReminders,
  ) : today = _civil(now);
  final String raw;
  final DateTime now, today;
  final Map<_F, Object> context, manual;
  final Set<_F> dismissed;
  final Set<PlanReminder> dismissedReminders;
  final parsedReminders = <PlanReminder, List<PlanIntakeSpan>>{};
  bool recognizedReminderClause = false;
  final fields = <_F, PlanIntakeCandidate>{};
  final errors = <PlanIntakeIssue>[];
  final used = <PlanIntakeSpan>[];
  final reserved = <PlanIntakeSpan>[];
  bool get hasExplicitReminder =>
      RegExp(r'提前.{0,18}提醒|提醒我|提醒[\s，,。；;]*$').hasMatch(raw);

  PlanIntakeSpan span(int start, int end) =>
      PlanIntakeSpan(start, end, raw.substring(start, end));
  bool overlap(PlanIntakeSpan a, PlanIntakeSpan b) =>
      a.start < b.end && a.end > b.start;
  bool blocked(PlanIntakeSpan s) => reserved.any((r) => overlap(r, s));
  void issue(
    String code,
    String message, {
    _F? field,
    bool blocking = true,
    List<PlanIntakeSpan> spans = const [],
  }) {
    if (field != null &&
        (manual.containsKey(field) || dismissed.contains(field))) {
      return;
    }
    errors.add(
      PlanIntakeIssue(
        code,
        message,
        field: field,
        blocking: blocking,
        spans: spans,
      ),
    );
  }

  void put(_F f, Object value, PlanIntakeSpan s) {
    if (dismissed.contains(f)) return;
    if (fields.containsKey(f)) {
      final previous = fields[f]!;
      if (previous.value == value) {
        fields[f] = PlanIntakeCandidate(
          value,
          _S.explicit,
          List.unmodifiable([...previous.spans, s]),
        );
        used.add(s);
        return;
      }
      issue(
        'ambiguous',
        '识别到多个候选，请手动确认。',
        field: f,
        spans: [...previous.spans, s],
      );
      return;
    }
    fields[f] = PlanIntakeCandidate(value, _S.explicit, List.unmodifiable([s]));
    used.add(s);
  }
}

extension _ParseMethods on _Parse {
  PlanIntakeDraft run() {
    // Quoted task identifiers are literal title text, never scheduling syntax.
    for (final m in _matches(
      r'《[^》\r\n]*》|〈[^〉\r\n]*〉|“[^”\r\n]*”|「[^」\r\n]*」|『[^』\r\n]*』|"[^"\r\n]*"',
      raw,
    )) {
      reserved.add(span(m.start, m.end));
    }
    _repeat();
    _ends();
    _reminder();
    _temporals();
    if (hasExplicitReminder &&
        !recognizedReminderClause &&
        !fields.containsKey(_F.reminderMinutes) &&
        !errors.any((i) => i.field == _F.reminderMinutes)) {
      issue(
        'reminder_incomplete',
        '未识别提醒时间，可手动添加或取消提醒标签。',
        field: _F.reminderMinutes,
      );
    }
    for (final e in context.entries) {
      if (!dismissed.contains(e.key) &&
          _valid(e.key, e.value) &&
          !errors.any((issue) => issue.field == e.key && issue.blocking)) {
        fields.putIfAbsent(
          e.key,
          () => PlanIntakeCandidate(e.value, _S.context),
        );
      }
    }
    for (final e in manual.entries) {
      if (!_valid(e.key, e.value)) {
        errors.add(PlanIntakeIssue('invalid_manual', '手动字段无效。', field: e.key));
        continue;
      }
      fields[e.key] = PlanIntakeCandidate(
        e.value,
        _S.manual,
        fields[e.key]?.spans ?? const [],
      );
    }

    final pieces = _remaining();
    final unrecognized = pieces.map((s) => s.text).join();
    final title = (fields[_F.title]?.value as String? ?? unrecognized).trim();
    if (title.isNotEmpty && !fields.containsKey(_F.title)) {
      fields[_F.title] = PlanIntakeCandidate(
        title,
        _S.explicit,
        List.unmodifiable(pieces),
      );
    }
    final repeat = fields[_F.repeat]?.value as PlanIntakeRepeat?;
    final time = fields[_F.scheduleTime]?.value as int?;
    final until = fields[_F.repeatUntil]?.value as DateTime?;
    final rule = _asRule(repeat, until, fields[_F.repeatCount]?.value as int?);
    final start = fields[_F.scheduleDate];
    final proposed = start?.value as DateTime?;
    final dateContextNeedsSuggestion =
        repeat != null &&
        start?.source == _S.context &&
        !context.containsKey(_F.scheduleTime) &&
        !repeat.allows(proposed!);
    List<DateTime> lawfulDatesFrom(DateTime origin) {
      if (rule == null) return const [];
      final minutes = time ?? 0;
      final originWithClock = DateTime(
        origin.year,
        origin.month,
        origin.day,
        minutes ~/ 60,
        minutes % 60,
      );
      final dueDate = fields[_F.deadlineDate]?.value as DateTime?;
      final dueTime = fields[_F.deadlineTime]?.value as int?;
      return RecurrenceEngine.candidateStarts(rule, originWithClock)
          .map(_civil)
          .where(
            (d) =>
                dueDate == null ||
                d.isBefore(_civil(dueDate)) ||
                (d == _civil(dueDate) &&
                    (dueTime == null || time == null || time <= dueTime)),
          )
          .toList(growable: false);
    }

    var legalStartDates = <DateTime>[];
    if (repeat != null &&
        (start == null || dateContextNeedsSuggestion) &&
        time != null &&
        !dismissed.contains(_F.scheduleDate) &&
        repeat.kind != _K.afterCompletion) {
      legalStartDates = lawfulDatesFrom(today);
      final first = legalStartDates.firstOrNull;
      if (first != null) {
        fields[_F.scheduleDate] = PlanIntakeCandidate(first, _S.suggested);
        final passed = first == today && time <= now.hour * 60 + now.minute;
        errors.add(
          PlanIntakeIssue(
            'confirm_start',
            passed ? '今天的安排时刻已过，请选择今天或下一个有效日期。' : '请选择一个重复起始日期。',
            field: _F.scheduleDate,
          ),
        );
      } else {
        errors.add(
          const PlanIntakeIssue(
            'start_unavailable',
            '当前重复规则与结束条件之间没有可用起始日期。请检查结束条件或手动调整。',
            field: _F.scheduleDate,
          ),
        );
      }
    }
    final date = fields[_F.scheduleDate]?.value as DateTime?;
    if (date != null && repeat != null && !repeat.allows(date)) {
      legalStartDates = lawfulDatesFrom(date);
      errors.add(
        const PlanIntakeIssue(
          'start_mismatch',
          '首次安排不符合重复规则，请选择有效起始日期。',
          field: _F.scheduleDate,
        ),
      );
    }
    if (fields.containsKey(_F.deadlineTime) &&
        !fields.containsKey(_F.deadlineDate)) {
      if (date != null && !dismissed.contains(_F.deadlineDate)) {
        fields[_F.deadlineDate] = PlanIntakeCandidate(
          _civil(date),
          _S.inherited,
        );
      } else {
        errors.add(
          const PlanIntakeIssue(
            'deadline_missing_date',
            '请补充截止日期。',
            field: _F.deadlineDate,
          ),
        );
      }
    }
    final deadline = fields[_F.deadlineDate]?.value as DateTime?;
    final dueTime = fields[_F.deadlineTime]?.value as int?;
    if (date != null &&
        deadline != null &&
        (_civil(deadline).isBefore(_civil(date)) ||
            (_civil(date) == _civil(deadline) &&
                time != null &&
                dueTime != null &&
                dueTime < time))) {
      errors.add(
        const PlanIntakeIssue(
          'deadline_before_schedule',
          '截止不能早于安排。',
          field: _F.deadlineDate,
        ),
      );
    }
    if (until != null && date != null && _civil(until).isBefore(_civil(date))) {
      errors.add(
        const PlanIntakeIssue(
          'end_before_start',
          '重复结束日不能早于首次安排。',
          field: _F.repeatUntil,
        ),
      );
    }
    if ((until != null || fields.containsKey(_F.repeatCount)) &&
        repeat == null) {
      errors.add(
        const PlanIntakeIssue(
          'end_without_repeat',
          '已识别结束条件，请补充重复规则。',
          field: _F.repeat,
        ),
      );
    }
    if (until != null && fields.containsKey(_F.repeatCount)) {
      errors.add(
        const PlanIntakeIssue(
          'two_ends',
          '请只保留重复结束日或次数其中一项。',
          field: _F.repeatUntil,
        ),
      );
    }
    final missing = <_F>{
      if (title.isEmpty) _F.title,
      if (date == null) _F.scheduleDate,
      if (time == null) _F.scheduleTime,
    };
    return PlanIntakeDraft._(
      raw,
      unrecognized,
      title,
      fields,
      errors,
      missing,
      dismissed,
      parsedReminders: parsedReminders,
      dismissedReminders: dismissedReminders,
      legalStartDates: legalStartDates,
    );
  }

  bool _valid(_F key, Object value) => switch (key) {
    _F.title => value is String && value.trim().isNotEmpty,
    _F.scheduleDate || _F.deadlineDate || _F.repeatUntil => value is DateTime,
    _F.scheduleTime ||
    _F.deadlineTime => value is int && value >= 0 && value < 1440,
    _F.repeat =>
      value is PlanIntakeRepeat &&
          value.interval > 0 &&
          value.weekdays.every((w) => w >= 1 && w <= 7),
    _F.repeatCount => value is int && value > 0,
    _F.reminderMinutes => value is int && value >= 0,
    _F.quadrant => value is Quadrant,
  };

  List<PlanIntakeSpan> _remaining() {
    final ordered = [...used]..sort((a, b) => a.start.compareTo(b.start));
    final pieces = <PlanIntakeSpan>[];
    var previous = 0;
    for (final s in ordered) {
      if (s.start > previous) pieces.add(span(previous, s.start));
      if (s.end > previous) previous = s.end;
    }
    if (previous < raw.length) pieces.add(span(previous, raw.length));

    final edges = RegExp(r'[\s，,。；;、]');
    while (pieces.isNotEmpty) {
      final first = pieces.first;
      var start = first.start;
      while (start < first.end && edges.hasMatch(raw[start])) {
        start++;
      }
      if (start != first.end) {
        // Strip conversational framing only after a recognized leading
        // schedule date, and only when followed by 把/将. Preserve task words
        // such as 要求, 要点 and any text without a temporal prefix.
        final beginsWithDate =
            fields[_F.scheduleDate]?.spans.any(
              (date) => date.start == 0 && date.end <= start,
            ) ??
            false;
        if (beginsWithDate) {
          final framing = RegExp(r'^(?:需要|要|得)\s*(?=[把将])')
              .firstMatch(raw.substring(start, first.end));
          start += framing?.end ?? 0;
        }
        pieces[0] = span(start, first.end);
        break;
      }
      pieces.removeAt(0);
    }
    while (pieces.isNotEmpty) {
      final last = pieces.last;
      var end = last.end;
      while (end > last.start && edges.hasMatch(raw[end - 1])) end--;
      if (last.start < end) {
        pieces[pieces.length - 1] = span(last.start, end);
        break;
      }
      pieces.removeLast();
    }
    return pieces;
  }

  void _repeat() {
    void scan(String pattern, PlanIntakeRepeat? Function(RegExpMatch) parse) {
      for (final m in _matches(pattern, raw)) {
        final s = span(m.start, m.end);
        if (blocked(s)) continue;
        reserved.add(s);
        final value = parse(m);
        if (value == null || value.interval <= 0) {
          issue(
            'invalid_repeat',
            '重复规则无效，请手动确认。',
            field: _F.repeat,
            spans: [s],
          );
        } else if (fields.containsKey(_F.repeat) &&
            !dismissed.contains(_F.repeat)) {
          issue(
            'ambiguous_repeat',
            '识别到多个重复规则，请选择一项。',
            field: _F.repeat,
            spans: [...fields[_F.repeat]!.spans, s],
          );
        } else {
          put(_F.repeat, value, s);
          if (value.kind == _K.afterCompletion &&
              !dismissed.contains(_F.repeat)) {
            final tail = RegExp(r'^\s*再([\u4e00-\u9fff]{1,4})\s*[。.]?$')
                .firstMatch(raw.substring(s.end));
            if (tail != null && raw.substring(0, s.start).contains(tail[1]!)) {
              // The trailing verb repeats the primary task, not its title
              // or a new assignment. Leave any distinct action untouched.
              used.add(span(s.end, s.end + tail.end));
            }
          }
        }
      }
    }

    scan(
      '(?:每次)?完成后\\s*(?:每?隔\\s*)?($_n)\\s*天(?:\\s*再安排一次)?',
      (m) => PlanIntakeRepeat(_K.afterCompletion, interval: _num(m[1]) ?? 0),
    );
    scan(
      '每隔\\s*($_n)\\s*天',
      (m) => PlanIntakeRepeat(_K.intervalDays, interval: _num(m[1]) ?? 0),
    );
    scan(
      r'每(?:个)?月\s*(?:最后一[天日]|月末|月底)',
      (_) => const PlanIntakeRepeat(_K.monthlyLastDay),
    );
    scan(
      '每(?:个)?月\\s*(?:第\\s*($_n)|最后一)\\s*(?:个)?\\s*(?:星期|周)\\s*([一二三四五六日天])',
      (m) {
        final ordinal = m[1] == null ? -1 : _num(m[1]) ?? 0;
        return ordinal == -1 || (ordinal > 0 && ordinal <= 5)
            ? PlanIntakeRepeat(
                _K.monthlyNthWeekday,
                weekdays: [_weekday(m[2]!)],
                nth: ordinal,
              )
            : null;
      },
    );
    scan('每年\\s*($_n)\\s*月\\s*($_n)\\s*(?:日|号)', (m) {
      final month = _num(m[1]) ?? 0, day = _num(m[2]) ?? 0;
      return _date(2000, month, day) == null
          ? null
          : PlanIntakeRepeat(_K.yearly, month: month, day: day);
    });
    scan('每(?:个)?月\\s*($_n)\\s*(?:日|号)', (m) {
      final day = _num(m[1]) ?? 0;
      return day < 1 || day > 31
          ? null
          : PlanIntakeRepeat(_K.monthly, day: day);
    });
    scan(
      '(?:每隔\\s*($_n)\\s*(?:周|星期)(?:的)?|隔周)\\s*(?:星期|周)\\s*([一二三四五六日天](?:[、,，和及与 ]*(?:周|星期)?[一二三四五六日天])*)',
      (m) {
        final interval = m[1] == null ? 2 : _num(m[1]) ?? 0;
        final days =
            RegExp(r'[一二三四五六日天]')
                .allMatches(m[2]!)
                .map((n) => _weekday(n[0]!))
                .toSet()
                .toList()
              ..sort();
        return PlanIntakeRepeat(
          _K.weekly,
          interval: interval,
          weekdays: List.unmodifiable(days),
        );
      },
    );
    scan(r'每(?:周|星期)\s*([一二三四五六日天])\s*(?:至|到|[-–～~])\s*(?:周|星期)?([一二三四五六日天])', (
      m,
    ) {
      final start = _weekday(m[1]!);
      final end = _weekday(m[2]!);
      if (start > end) return null;
      return PlanIntakeRepeat(
        _K.weekly,
        weekdays: List.unmodifiable([
          for (var day = start; day <= end; day++) day,
        ]),
      );
    });
    scan(r'每(?:周|星期)\s*([一二三四五六日天](?:[、,，和及与 ]*(?:周|星期)?[一二三四五六日天])*)', (m) {
      final days = RegExp(
        r'[一二三四五六日天]',
      ).allMatches(m[1]!).map((n) => _weekday(n[0]!)).toSet().toList()..sort();
      return PlanIntakeRepeat(_K.weekly, weekdays: List.unmodifiable(days));
    });
    scan(r'(?:每个?)?工作日', (_) => const PlanIntakeRepeat(_K.workdays));
    scan(r'每天|每日', (_) => const PlanIntakeRepeat(_K.daily));
    for (final m in _matches(r'每年|每(?:个)?月|每周|每星期|每隔|(?:每次)?完成后', raw)) {
      final s = span(m.start, m.end);
      if (blocked(s)) continue;
      reserved.add(s);
      issue('incomplete_repeat', '请补充重复规则。', field: _F.repeat, spans: [s]);
    }
  }

  void _ends() {
    for (final m in _matches('(?:一共|总共|共|重复|持续|做满|连续)\\s*($_n)\\s*次', raw)) {
      final s = span(m.start, m.end);
      if (blocked(s)) continue;
      reserved.add(s);
      final count = _num(m[1]) ?? 0;
      if (count > 0) {
        put(_F.repeatCount, count, s);
      } else {
        issue('invalid_count', '重复次数须为正整数。', field: _F.repeatCount, spans: [s]);
      }
    }
    for (final m in _matches(
      r'(?:持续(?:到|至)|重复(?:到|至)|一直到|直到|截至)\s*(?:本月|这个月)?(?:月底|月末)',
      raw,
    )) {
      final s = span(m.start, m.end);
      if (blocked(s)) continue;
      reserved.add(s);
      put(_F.repeatUntil, DateTime(today.year, today.month + 1, 0), s);
    }
  }

  void _reminder() {
    const basis = r'提前|安排前|截止(?:时间)?前';
    final amount = '(?:半|$_n)\\s*(?:分钟|小时|分|天)';
    final term = '(?:$basis)\\s*$amount';
    final describe = RegExp('($basis)?\\s*(半|$_n)\\s*(分钟|小时|分|天)');
    for (final m in _matches(
      '$term(?:\\s*(?:和|及|、|并)\\s*(?:$term|$amount))*\\s*(?:分别)?(?:提醒|通知)(?:我)?(?:开始(?=\\s*[，,。；;]|\$))?',
      raw,
    )) {
      final clause = span(m.start, m.end);
      if (blocked(clause)) continue;
      recognizedReminderClause = true;
      reserved.add(clause);
      final constituents = describe.allMatches(m[0]!).toList();
      var accepted = false;
      String? reminderBasis;
      for (final part in constituents) {
        // A shared anchor applies until an explicit anchor changes it.
        reminderBasis = part[1] ?? reminderBasis;
        final single = constituents.length == 1;
        final a = single
            ? clause
            : span(m.start + part.start, m.start + part.end);
        final quantity = part[2] == '半' ? null : _num(part[2]);
        final factor = switch (part[3]) {
          '小时' => 60,
          '天' => 1440,
          _ => 1,
        };
        final lead = part[2] == '半'
            ? (part[3] == '小时'
                  ? 30
                  : part[3] == '天'
                  ? 720
                  : -1)
            : (quantity ?? -1) * factor;
        if (lead < 0 || lead > PlanReminder.maxLead) {
          issue(
            'invalid_reminder',
            '提醒提前量无效。',
            field: _F.reminderMinutes,
            spans: [a],
          );
          continue;
        }
        final due = reminderBasis?.startsWith('截止') ?? false;
        if (!due &&
            (single || constituents.first == part) &&
            !fields.containsKey(_F.reminderMinutes)) {
          if (!dismissed.contains(_F.reminderMinutes)) {
            put(_F.reminderMinutes, lead, a);
            accepted = true;
          }
        } else {
          final rule = due
              ? PlanReminder.deadline(lead)
              : PlanReminder.scheduled(lead);
          if (!dismissedReminders.contains(rule)) {
            parsedReminders.putIfAbsent(rule, () => []).add(a);
            used.add(a);
            accepted = true;
          }
        }
      }
      if (accepted && constituents.length > 1) {
        // Remove only connective syntax between separate reminder terms.
        for (var i = 1; i < constituents.length; i++) {
          used.add(
            span(
              m.start + constituents[i - 1].end,
              m.start + constituents[i].start,
            ),
          );
        }
        used.add(span(m.start + constituents.last.end, m.end));
      }
    }
  }
}

class _Temporal {
  const _Temporal(this.span, this.value, this.isDate);
  final PlanIntakeSpan span;
  final Object? value;
  final bool isDate;
}

extension _TemporalMethods on _Parse {
  void _temporals() {
    final tokens = <_Temporal>[];
    // Width normalization is one UTF-16 code unit per code unit, so spans
    // continue to address the exact, untouched original input.
    final normalized = String.fromCharCodes(
      raw.codeUnits.map(
        (unit) => unit >= 0xff10 && unit <= 0xff19 ? unit - 0xfee0 : unit,
      ),
    );
    void scan(
      String pattern,
      bool isDate,
      Object? Function(RegExpMatch) parse,
    ) {
      for (final m in _matches(pattern, normalized)) {
        final s = span(m.start, m.end);
        if (blocked(s)) continue;
        reserved.add(s);
        tokens.add(_Temporal(s, parse(m), isDate));
      }
    }

    scan(
      r'(?<![0-9A-Za-z])([0-9]{4})[-/]([0-9]{1,2})[-/]([0-9]{1,2})(?![0-9A-Za-z])',
      true,
      (m) => _date(_num(m[1])!, _num(m[2])!, _num(m[3])!),
    );
    scan(
      '(?:(今年|明年|后年)\\s*|($_n)\\s*年\\s*)?($_n)\\s*月\\s*($_n)\\s*(?:日|号)',
      true,
      (m) => _date(
        _num(m[2]) ??
            today.year +
                switch (m[1]) {
                  '明年' => 1,
                  '后年' => 2,
                  _ => 0,
                },
        _num(m[3]) ?? 0,
        _num(m[4]) ?? 0,
      ),
    );
    scan(
      r'(今年|明年|后年)\s*元旦(?=\s*(?:凌晨|清晨|早上|上午|中午|下午|傍晚|晚上|夜里|[0-9一二两三四五六七八九十]+(?:点|时|[:：])|[，,。；;]|$))',
      true,
      (m) => _date(
        today.year +
            switch (m[1]) {
              '明年' => 1,
              '后年' => 2,
              _ => 0,
            },
        1,
        1,
      ),
    );
    scan(
      r'(?:从\s*)?(大后天|后天|明天|今天|今日|明日|明儿|今[晚早]|明[晚早]|后晚)(?:\s*开始(?=\s*(?:[，,；;]\s*)?每))?',
      true,
      (m) => _days(today, switch (m[1]) {
        '大后天' => 3,
        '后天' || '后晚' => 2,
        '明天' || '明日' || '明儿' || '明晚' || '明早' => 1,
        _ => 0,
      }),
    );
    scan(
      r'从\s*(上|本|这|下)(?:个)?(?:星期|周)\s*开始(?=\s*(?:[，,；;]\s*)?每)',
      true,
      (m) => _days(
        today,
        1 -
            today.weekday +
            switch (m[1]) {
              '下' => 7,
              '上' => -7,
              _ => 0,
            },
      ),
    );
    scan(
      r'(?:从\s*)?(上|本|这|下)?(?:个)?(?:星期|周)([一二三四五六日天])(?:\s*开始(?=\s*(?:[，,；;]\s*)?每))?',
      true,
      (m) {
        final weekday = _weekday(m[2]!);
        return _days(today, switch (m[1]) {
          '上' => weekday - today.weekday - 7,
          '下' => weekday - today.weekday + 7,
          '本' || '这' => weekday - today.weekday,
          _ => (weekday - today.weekday) % 7,
        });
      },
    );
    for (final m in _matches(
      r'(?:上|本|这|下)(?:个)?(?:星期|周)(?=\s*(?:找|选|挑|任意|有空|有时间))',
      raw,
    )) {
      final s = span(m.start, m.end);
      if (!blocked(s)) {
        reserved.add(s);
        issue(
          'incomplete_week',
          '请选定这一周中的具体安排日期。',
          field: _F.scheduleDate,
          spans: [s],
        );
      }
    }
    const q = r'凌晨|清晨|早上|上午|中午|下午|傍晚|晚上|夜里';
    scan(
      '(?<![0-9A-Za-z])(?:($q)\\s*)?([0-9]{1,2})[:：]([0-9]{2})(?![0-9A-Za-z])',
      false,
      (m) =>
          _time(_num(m[2]), _num(m[3]), m[1] ?? _compressedQualifier(m.start)),
    );
    scan(
      '(?<![0-9A-Za-z第])(?:($q)\\s*)?($_n)\\s*(?:点钟|点|时)(?:\\s*(半|一刻|三刻|($_n)\\s*分))?',
      false,
      (m) {
        final qualifier = m[1] ?? _compressedQualifier(m.start);
        return _time(_num(m[2]), switch (m[3]) {
          '半' => 30,
          '一刻' => 15,
          '三刻' => 45,
          _ => _num(m[4]) ?? 0,
        }, qualifier);
      },
    );

    final allRoleMarks =
        _matches(
              r'持续(?:到|至)|重复(?:到|至)|一直到|直到|'
              r'截止(?:时间|日期|时刻)?(?:\s*(?:到|至|是|为|在|于|[:：]))?|'
              r'最迟(?:\s*(?:是|为|[:：]))?|截至|提醒(?:我)?|'
              r'(?:之前|以前|前)(?=\s*(?:(?:必须|务必|需要|要)\s*)?(?:完成|提交|交|做完|写完|弄完|搞定))',
              raw,
            )
            .where(
              (m) => !reserved.any((r) => r.start <= m.start && r.end >= m.end),
            )
            .toList();
    final separators = _matches(r'[，,。；;！？?!\r\n]', raw).toList();
    tokens.sort((a, b) => a.span.start.compareTo(b.span.start));
    final attach = <RegExpMatch, List<_Temporal>>{};
    for (final t in tokens) {
      final s = t.span;
      final localMarks = allRoleMarks
          .where(
            (m) => !separators.any(
              (p) =>
                  (p.start >= s.end && p.end <= m.start) ||
                  (p.start >= m.end && p.end <= s.start),
            ),
          )
          .toList();
      final local = localMarks.where((m) {
        final label = m[0]!;
        // A named deadline with a connector introduces what follows it. It
        // must never claim a legitimate time that appeared to its left.
        if (m.end <= s.start &&
            (label == '之前' || label == '以前' || label == '前')) {
          return false; // A postfix deadline marker cannot own later tokens.
        }
        if (m.start >= s.end && label.startsWith('截止') && label != '截止') {
          return false;
        }
        final left = m.end <= s.start ? m.end : s.end;
        final right = m.end <= s.start ? s.start : m.start;
        if (left > right) return false;
        var gap = raw.substring(left, right);
        for (final other in tokens.reversed) {
          if (other.span.start >= left && other.span.end <= right) {
            gap = gap.replaceRange(
              other.span.start - left,
              other.span.end - left,
              '',
            );
          }
        }
        return RegExp(r'^\s*(?:为|是|在|于|前|之前)?\s*$').hasMatch(gap);
      }).toList();
      if (local.length == 1) {
        attach.putIfAbsent(local.single, () => []).add(t);
      } else if (local.length > 1) {
        issue(
          'ambiguous_role',
          '无法判断时间是安排、截止还是提醒，请手动确认。',
          field: t.isDate ? _F.scheduleDate : _F.scheduleTime,
          spans: [s],
        );
      } else {
        _temporal(t, t.isDate ? _F.scheduleDate : _F.scheduleTime);
      }
    }
    for (final group in attach.entries) {
      final m = group.key, members = group.value;
      final marker = m[0]!;
      final markerSpan = span(m.start, m.end);
      if (marker.startsWith('提醒')) {
        issue(
          'absolute_reminder',
          '提醒时刻不作为安排；请在提醒设置中手动确认。',
          field: _F.reminderMinutes,
          spans: [markerSpan, ...members.map((t) => t.span)],
        );
        continue;
      }
      final isUntil =
          marker.startsWith('持续') ||
          marker.startsWith('重复') ||
          marker.endsWith('直到') ||
          marker == '一直到' ||
          (marker == '截至' && fields.containsKey(_F.repeat));
      if (isUntil && members.any((t) => !t.isDate)) {
        issue(
          'repeat_end_time',
          '重复结束只支持日期；请手动确认。',
          field: _F.repeatUntil,
          spans: [markerSpan, ...members.map((t) => t.span)],
        );
        continue;
      }
      var applied = false;
      for (final t in members) {
        final field = isUntil
            ? _F.repeatUntil
            : t.isDate
            ? _F.deadlineDate
            : _F.deadlineTime;
        _temporal(t, field);
        applied |= t.value != null && !dismissed.contains(field);
      }
      if (applied) {
        used.add(markerSpan);
        final first = members.first.span.start;
        final last = members.last.span.end;
        final hasIndependentClause = separators.any((p) => p.end <= first);
        if (marker.startsWith('最迟') &&
            markerSpan.end <= first &&
            hasIndependentClause) {
          // A bare delivery verb in a separate deadline clause restates the
          // preceding task. A verb with an object is real title text.
          final restatement = RegExp(
            r'^\s*(?:(?:必须|务必|需要|要)\s*)?(?:交|提交|完成|做完|写完|弄完|搞定)(?=\s*(?:[，,。；;！？?!]|$))',
          ).firstMatch(raw.substring(last));
          if (restatement != null) {
            used.add(span(last, last + restatement.end));
          }
        }
        if (marker == '之前' || marker == '以前' || marker == '前') {
          final modal = RegExp(r'^\s*(?:必须|务必|需要|要)\s*')
              .firstMatch(raw.substring(m.end));
          if (modal != null) used.add(span(m.end, m.end + modal.end));
          final filler = RegExp(r'必须\s*在\s*$')
              .firstMatch(raw.substring(0, first));
          if (filler != null) used.add(span(filler.start, first));
          // A separate 'time + before completion' clause is metadata rather
          // than part of an already provided task title.
          if (hasIndependentClause) {
            final tail = RegExp(
              r'^\s*(?:(?:必须|务必|需要|要)\s*)?(?:交|提交|完成|做完|写完|弄完|搞定)(?=\s*(?:[，,。；;]|$))',
            ).firstMatch(raw.substring(m.end));
            if (tail != null) used.add(span(m.end, m.end + tail.end));
          }
          if (members.every((t) => t.isDate)) {
            issue(
              'boundary_inclusive',
              '请确认是当天截止还是应在此前完成。',
              field: _F.deadlineDate,
              spans: [markerSpan],
            );
          }
        }
      }
    }
    for (final m in allRoleMarks) {
      if (attach.containsKey(m)) continue;
      final marker = m[0]!;
      if (marker.startsWith('持续') ||
          marker.startsWith('重复') ||
          marker.endsWith('直到') ||
          marker == '一直到') {
        issue(
          'incomplete_end',
          '请补充重复结束日期。',
          field: _F.repeatUntil,
          spans: [span(m.start, m.end)],
        );
      } else if ((marker.startsWith('截止') ||
              marker.startsWith('最迟') ||
              marker == '截至') &&
          RegExp(r'^\s*(?:[，,。；;]|$)').hasMatch(raw.substring(m.end))) {
        issue(
          'incomplete_deadline',
          '请补充截止日期或时刻。',
          field: _F.deadlineDate,
          spans: [span(m.start, m.end)],
        );
      }
    }
  }

  void _temporal(_Temporal t, _F field) {
    if (t.value is int &&
        (field == _F.scheduleTime || field == _F.deadlineTime)) {
      final approximation = RegExp(r'^\s*(?:左右|上下|前后)')
          .firstMatch(raw.substring(t.span.end));
      final bare = RegExp(r'^([一二两三四五六七八九十]+)点(?:钟|半|一刻|三刻)?$')
          .firstMatch(t.span.text);
      final hour = _num(bare?[1]);
      if (approximation != null ||
          (hour != null &&
              hour <= 12 &&
              _compressedQualifier(t.span.start) == null)) {
        issue(
          approximation != null ? 'approximate_time' : 'ambiguous_half_day',
          approximation != null ? '识别到近似时刻，请确认准确时刻。' : '请确认是上午还是下午。',
          field: field,
          spans: [t.span],
        );
        if (approximation != null && !dismissed.contains(field)) {
          used.add(span(t.span.end, t.span.end + approximation.end));
        }
      }
    }
    if (t.value == null) {
      issue(
        t.isDate ? 'invalid_date' : 'invalid_time',
        t.isDate ? '日期不存在或格式无效，请修改。' : '时刻无效，请手动确认。',
        field: field,
        spans: [t.span],
      );
    } else {
      put(field, t.value!, t.span);
    }
  }

  String? _compressedQualifier(int start) {
    final prefix = raw.substring(0, start).trimRight();
    if (RegExp(r'[今明后]晚$').hasMatch(prefix)) return '晚上';
    if (RegExp(r'[今明]早$').hasMatch(prefix)) return '早上';
    return null;
  }

  int? _time(int? hourValue, int? minute, String? qualifier) {
    if (hourValue == null || minute == null || hourValue > 23 || minute > 59) {
      return null;
    }
    var hour = hourValue;
    if (qualifier == '下午' ||
        qualifier == '傍晚' ||
        qualifier == '晚上' ||
        qualifier == '夜里') {
      if (hour == 0) return null;
      if (hour < 12) hour += 12;
    } else if (qualifier == '上午' || qualifier == '早上' || qualifier == '清晨') {
      if (hour > 12) return null;
    } else if (qualifier == '凌晨') {
      if (hour > 11 && hour != 12) return null;
      if (hour == 12) hour = 0;
    } else if (qualifier == '中午') {
      if (hour == 1 || hour == 2) hour += 12;
      if (hour < 11 || hour > 14) return null;
    }
    return hour * 60 + minute;
  }
}
