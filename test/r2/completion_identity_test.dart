import 'package:flutter_test/flutter_test.dart';
import 'package:focus_flow/shared/models/plan_entry.dart';

void main() {
  test('completion identities survive moves and two starts on one date', () {
    const series = '学业/2026';
    final day = DateTime(2026, 12, 12);
    PlanEntry row(int ordinal) => PlanEntry(
      id: PlanEntry.chainOccurrenceId(series, ordinal),
      title: 'Study',
      at: day,
      createdAt: day,
      schedule: PlanSchedule.daily,
      seriesId: series,
      occurrenceDay: day,
      chainOrdinal: ordinal,
    );
    final first = row(1);
    final second = row(2);
    expect(first.id, isNot(second.id));
    final shifted = first.copyWith(at: DateTime(2026, 12, 15, 9));
    final parsed = PlanEntry.fromJson(shifted.toJson())!;
    expect(parsed.isOccurrence, isTrue);
    expect(parsed.chainOrdinal, 1);
    expect(parsed.seriesId, series);
    expect(parsed.occurrenceDay, day);
    expect(parsed.id, first.id);
    expect(
      PlanEntry.fromJson({...shifted.toJson(), 'r2ChainOrdinal': 2}),
      isNull,
    );
    expect(
      PlanEntry.fromJson({...shifted.toJson()}..remove('occurrenceDay')),
      isNull,
    );
    expect(PlanEntry.parseChainOccurrenceId('@ffchain/example/01'), isNull);
  });
}
