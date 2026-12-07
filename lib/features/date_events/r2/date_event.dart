enum R2DateEventKind { countdown, anniversary, birthday }

enum R2DateEventUnit { days, weeks }

/// A local civil date, independent of timezones and day length.
class R2CivilDate implements Comparable<R2CivilDate> {
  factory R2CivilDate(int year, int month, int day) {
    if (year < 1 || year > 9999) throw ArgumentError.value(year, 'year');
    final normalized = DateTime.utc(year, month, day);
    if (normalized.year != year ||
        normalized.month != month ||
        normalized.day != day) {
      throw ArgumentError('Invalid civil date.');
    }
    return R2CivilDate._(year, month, day);
  }
  const R2CivilDate._(this.year, this.month, this.day);

  factory R2CivilDate.fromLocal(DateTime time) {
    final local = time.toLocal();
    return R2CivilDate(local.year, local.month, local.day);
  }

  factory R2CivilDate.parse(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw const FormatException('Expected YYYY-MM-DD.');
    }
    final parts = value.split('-').map(int.parse).toList();
    return R2CivilDate(parts[0], parts[1], parts[2]);
  }

  final int year;
  final int month;
  final int day;
  DateTime get _utc => DateTime.utc(year, month, day);
  int daysFrom(R2CivilDate other) => _utc.difference(other._utc).inDays;

  @override
  int compareTo(R2CivilDate other) => daysFrom(other);

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is R2CivilDate && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(year, month, day);
}

class R2DateEvent {
  R2DateEvent({
    required this.id,
    required String title,
    required this.originalDay,
    required this.kind,
    this.annual = false,
    this.archived = false,
    this.pinned = false,
    this.position = 0,
    this.unit = R2DateEventUnit.days,
    this.note = '',
    this.colorArgb,
    this.reminderMinutesOfDay,
    this.reminderLeadDays = 0,
  }) : title = title.trim() {
    if (id.trim() != id || id.isEmpty) throw ArgumentError.value(id, 'id');
    if (this.title.isEmpty) throw ArgumentError.value(title, 'title');
    if (position < 0) throw ArgumentError.value(position, 'position');
    final reminder = reminderMinutesOfDay;
    if (reminder != null && (reminder < 0 || reminder > 1439)) {
      throw ArgumentError.value(reminder, 'reminderMinutesOfDay');
    }
    if (reminderLeadDays < 0 || reminderLeadDays > 366) {
      throw ArgumentError.value(reminderLeadDays, 'reminderLeadDays');
    }
    if (colorArgb != null && (colorArgb! < 0 || colorArgb! > 0xffffffff)) {
      throw ArgumentError.value(colorArgb, 'colorArgb');
    }
  }

  final String id;
  final String title;
  final R2CivilDate originalDay;
  final R2DateEventKind kind;
  final bool annual;
  final bool archived;
  final bool pinned;
  final int position;
  final R2DateEventUnit unit;
  final String note;
  final int? colorArgb;
  final int? reminderMinutesOfDay;
  final int reminderLeadDays;

  R2DateEvent withPlacement({bool? archived, int? position}) => R2DateEvent(
    id: id,
    title: title,
    originalDay: originalDay,
    kind: kind,
    annual: annual,
    archived: archived ?? this.archived,
    pinned: pinned,
    position: position ?? this.position,
    unit: unit,
    note: note,
    colorArgb: colorArgb,
    reminderMinutesOfDay: reminderMinutesOfDay,
    reminderLeadDays: reminderLeadDays,
  );
}

class R2DateEventValue {
  const R2DateEventValue({
    required this.day,
    required this.signedDaysUntil,
    required this.unit,
  });

  final R2CivilDate day;

  /// Positive = upcoming, 0 = today, negative = elapsed.
  final int signedDaysUntil;
  final R2DateEventUnit unit;
  bool get isToday => signedDaysUntil == 0;
  int get absoluteDays => signedDaysUntil.abs();
  int get weeks => absoluteDays ~/ 7;
  int get remainingDays => absoluteDays % 7;
}

/// Annual recurrence never predates the original civil date. A February 29
/// birthday or anniversary observes February 28 in non-leap years.
R2DateEventValue evaluateR2DateEvent(R2DateEvent event, R2CivilDate today) {
  final origin = event.originalDay;
  var effective = origin;
  if (event.annual && today.compareTo(origin) >= 0) {
    R2CivilDate inYear(int year) {
      final leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
      return R2CivilDate(
        year,
        origin.month,
        origin.month == 2 && origin.day == 29 && !leap ? 28 : origin.day,
      );
    }

    effective = inYear(today.year);
    if (effective.compareTo(today) < 0) effective = inYear(today.year + 1);
  }
  return R2DateEventValue(
    day: effective,
    signedDaysUntil: effective.daysFrom(today),
    unit: event.unit,
  );
}
