import 'dart:convert';

import '../../../../shared/models/plan_entry.dart';

typedef SeriesWindow = ({PlanEntry template, DateTime? from, DateTime? until});

abstract final class SeriesRevisions {
  static List<({DateTime from, PlanEntry template})> _entries(PlanEntry root) {
    final raw = root.seriesRevisions;
    if (raw == null) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List)
      throw const FormatException('Invalid series versions');
    final result = <({DateTime from, PlanEntry template})>[];
    for (final item in decoded) {
      if (item is! Map) throw const FormatException('Invalid series version');
      final from = item['from'] is String
          ? PlanEntry.parseDayKey(item['from'] as String)
          : null;
      final template = PlanEntry.fromJson(item['template']);
      if (from == null ||
          template == null ||
          template.id != root.id ||
          template.schedule != PlanSchedule.daily ||
          template.isOccurrence ||
          template.seriesRevisions != null ||
          template.day.isBefore(from) ||
          from.isBefore(root.day) ||
          (result.isNotEmpty && !from.isAfter(result.last.from))) {
        throw const FormatException('Invalid series version');
      }
      result.add((from: from, template: template));
    }
    return result;
  }

  static String append(PlanEntry root, DateTime from, PlanEntry updated) =>
      jsonEncode([
        for (final entry in _entries(root))
          if (entry.from.isBefore(from))
            {
              'from': PlanEntry.dayKey(entry.from),
              'template': entry.template.toJson(),
            },
        {
          'from': PlanEntry.dayKey(from),
          'template': updated.copyWith(seriesRevisions: null).toJson(),
        },
      ]);

  static String mapTemplates(
    PlanEntry root,
    PlanEntry Function(PlanEntry) transform,
  ) => jsonEncode([
    for (final entry in _entries(root))
      {
        'from': PlanEntry.dayKey(entry.from),
        'template': transform(entry.template).toJson(),
      },
  ]);
  static Iterable<SeriesWindow> windows(PlanEntry root) sync* {
    final entries = _entries(root);
    yield (
      template: root,
      from: null,
      until: entries.isEmpty ? null : entries.first.from,
    );
    for (var i = 0; i < entries.length; i++) {
      yield (
        template: entries[i].template,
        from: entries[i].from,
        until: i + 1 < entries.length ? entries[i + 1].from : null,
      );
    }
  }
}

/// Completion-based series versions use immutable sequence numbers, because
/// several occurrences can share one original civil date.
abstract final class ChainRevisions {
  static List<({int ordinal, PlanEntry template})> _entries(PlanEntry root) {
    final raw = root.seriesRevisions;
    if (raw == null) return [];
    final value = jsonDecode(raw);
    if (value is! List) throw const FormatException('Invalid chain versions');
    final result = <({int ordinal, PlanEntry template})>[];
    for (final entry in value) {
      if (entry is! Map) throw const FormatException('Invalid chain version');
      final ordinal = entry['ordinal'];
      final template = PlanEntry.fromJson(entry['template']);
      if (ordinal is! int || ordinal < 1 || template == null ||
          template.id != root.id || template.isOccurrence ||
          template.schedule != PlanSchedule.daily ||
          template.seriesRevisions != null ||
          (result.isNotEmpty && result.last.ordinal >= ordinal)) {
        throw const FormatException('Invalid chain revision key');
      }
      result.add((ordinal: ordinal, template: template));
    }
    return result;
  }

  static PlanEntry atOrdinal(PlanEntry root, int ordinal) {
    var version = root;
    for (final entry in _entries(root)) {
      if (entry.ordinal > ordinal) break;
      version = entry.template;
    }
    return version;
  }

  static String append(PlanEntry root, int ordinal, PlanEntry template) =>
      jsonEncode([
        for (final entry in _entries(root))
          if (entry.ordinal < ordinal)
            {'ordinal': entry.ordinal, 'template': entry.template.toJson()},
        {'ordinal': ordinal, 'template': template.toJson()},
      ]);

  static String mapTemplates(PlanEntry root,
    PlanEntry Function(PlanEntry) transform) => jsonEncode([
    for (final entry in _entries(root))
      {'ordinal': entry.ordinal, 'template': transform(entry.template).toJson()},
  ]);
}