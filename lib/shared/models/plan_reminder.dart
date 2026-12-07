import '../utils/time_compat.dart';

enum PlanReminderBasis { scheduled, deadline, absolute }

/// Relative rules follow the selected anchor. An absolute rule keeps its instant.
class PlanReminder {
  const PlanReminder.scheduled(int minutes)
    : this._(PlanReminderBasis.scheduled, minutes, null);
  const PlanReminder.deadline(int minutes)
    : this._(PlanReminderBasis.deadline, minutes, null);
  const PlanReminder.absolute(DateTime at)
    : this._(PlanReminderBasis.absolute, null, at);
  const PlanReminder._(this.basis, this.minutes, this.at);

  static const maxLead = 525600;
  final PlanReminderBasis basis;
  final int? minutes;
  final DateTime? at;

  bool get isValid =>
      basis == PlanReminderBasis.absolute ||
      (minutes! >= 0 && minutes! <= maxLead);

  Map<String, Object?> toJson() => {
    'basis': basis.name,
    if (minutes != null) 'minutes': minutes,
    if (at != null) 'at': at!.toUtc().toIso8601String(),
  };

  static PlanReminder? fromJson(Object? value) {
    if (value is! Map) return null;
    final minutes = value['minutes'];
    final at = parseCompatDateTime(value['at']);
    final rule = switch (value['basis']) {
      'scheduled' when minutes is int => PlanReminder.scheduled(minutes),
      'deadline' when minutes is int => PlanReminder.deadline(minutes),
      'absolute' when at != null => PlanReminder.absolute(at),
      _ => null,
    };
    return rule != null && rule.isValid ? rule : null;
  }

  @override
  bool operator ==(Object other) =>
      other is PlanReminder &&
      other.basis == basis &&
      other.minutes == minutes &&
      other.at?.microsecondsSinceEpoch == at?.microsecondsSinceEpoch;

  @override
  int get hashCode => Object.hash(basis, minutes, at?.microsecondsSinceEpoch);
}
