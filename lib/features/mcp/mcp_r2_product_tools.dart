part of 'focus_flow_mcp_tools.dart';

String _r2RequestKey(_Args a) {
  final key = a.text('requestId', 40);
  if (!RegExp(r'^[A-Za-z0-9-]{1,40}$').hasMatch(key)) {
    throw const FormatException('Invalid requestId.');
  }
  return key;
}

const _r2Request = {'type': 'string', 'pattern': r'^[A-Za-z0-9-]{1,40}$'};

Object _draftValue(Object value) => switch (value) {
  Quadrant value => value.name,
  DateTime value => PlanEntry.dayKey(value),
  PlanIntakeRepeat value => {
    'kind': value.kind.name,
    'interval': value.interval,
    'weekdays': value.weekdays,
    'month': value.month,
    'day': value.day,
    'nth': value.nth,
  },
  _ => value,
};

Map<String, Object?> _draftJson(PlanIntakeDraft draft) => {
  'rawText': draft.rawText,
  'unrecognizedText': draft.unrecognizedText,
  'title': draft.title,
  'canSubmit': draft.canSubmit,
  'missing': draft.missing.map((field) => field.name).toList(),
  'fields': {
    for (final candidate in draft.fields.entries)
      candidate.key.name: {
        'value': _draftValue(candidate.value.value),
        'source': candidate.value.source.name,
        'spans': [
          for (final span in candidate.value.spans)
            {'start': span.start, 'end': span.end, 'text': span.text},
        ],
      },
  },
  'issues': [
    for (final issue in draft.issues)
      {
        'code': issue.code,
        'message': issue.message,
        'blocking': issue.blocking,
        'field': issue.field?.name,
      },
  ],
  'additionalReminders': [
    for (final reminder in draft.additionalReminders) reminder.toJson(),
  ],
};

class _R2Preview {
  _R2Preview(this.draft, this.created, this.revision);
  final PlanIntakeDraft draft;
  final Duration created;
  final int revision;
  Future<Map<String, Object?>>? pending;
  Map<String, Object?>? committed;
}

/// Bounded bridge-local previews. The parser and commit are exactly the same
/// ones that back desktop intake. No untrusted fields bypass validation.
List<FocusFlowMcpTool> _r2IntakeTools({
  required AppState app,
  required DateTime Function() clock,
  required Future<Map<String, Object?>> Function(String) verifyPlan,
}) {
  final previews = <String, _R2Preview>{};
  final lifetime = Stopwatch()..start();
  var revision = 0;
  void prune() {
    final cutoff = lifetime.elapsed - const Duration(minutes: 15);
    previews.removeWhere(
      (_, entry) => entry.created < cutoff && entry.pending == null,
    );
  }

  return [
    _tool(
      'preview_plan_intake',
      'Preview local Chinese task intake with the desktop parser. No records are created.',
      {
        'requestId': _r2Request,
        'text': _str(1000),
        'contextDate': _localDate,
        'contextTime': _int(0, 1439),
        'title': _str(200),
        'quadrant': _quadrants,
        'scheduleDate': _localDate,
        'scheduleTime': _int(0, 1439),
        'deadlineDate': _localDate,
        'deadlineTime': _int(0, 1439),
        'repeatUntil': _localDate,
        'repeatCount': _int(1, 10000),
      },
      ['requestId', 'text'],
      (p) {
        prune();
        final request = _r2RequestKey(p);
        final entry = previews[request];
        if (entry?.pending != null ||
            entry?.committed != null ||
            app.planById('plan_mcp_intake_$request') != null) {
          throw const FormatException('Request has already been committed.');
        }
        if (p.values.containsKey('contextTime') &&
            !p.values.containsKey('contextDate')) {
          throw const FormatException('Context time needs a visible date.');
        }
        final context = <PlanIntakeField, Object>{
          if (p.values.containsKey('contextDate'))
            PlanIntakeField.scheduleDate: p.localDate('contextDate'),
          if (p.values.containsKey('contextTime'))
            PlanIntakeField.scheduleTime: p.integer('contextTime', 0, 1439),
        };
        final manual = <PlanIntakeField, Object>{
          if (p.priority() case final quadrant?)
            PlanIntakeField.quadrant: quadrant,
          if (p.values.containsKey('title'))
            PlanIntakeField.title: p.text('title', 200),
          for (final field in [
            PlanIntakeField.scheduleDate,
            PlanIntakeField.deadlineDate,
            PlanIntakeField.repeatUntil,
          ])
            if (p.values.containsKey(field.name))
              field: p.localDate(field.name),
          for (final field in [
            PlanIntakeField.scheduleTime,
            PlanIntakeField.deadlineTime,
          ])
            if (p.values.containsKey(field.name))
              field: p.integer(field.name, 0, 1439),
          if (p.values.containsKey('repeatCount'))
            PlanIntakeField.repeatCount: p.integer('repeatCount', 1, 10000),
        };
        if (previews.length >= 128 && entry == null) {
          final firstInactive = previews.entries
              .where((pair) => pair.value.pending == null)
              .firstOrNull;
          if (firstInactive == null) {
            throw const FormatException('Too many local previews are in use.');
          }
          previews.remove(firstInactive.key);
        }
        final draft = const NaturalPlanParser().parse(
          p.optionalText('text', 1000)!,
          now: clock(),
          context: context,
          manual: manual,
        );
        final id = ++revision;
        previews[request] = _R2Preview(draft, lifetime.elapsed, id);
        return {'requestId': request, 'revision': id, ..._draftJson(draft)};
      },
      readOnly: true,
    ),
    _tool(
      'commit_plan_intake',
      'Save an explicitly accepted unambiguous preview through the R2 desktop commit. '
          'Missing or unsafe previews are never written.',
      {
        'requestId': _r2Request,
        'accept': _bool,
        'revision': _int(1, 0x7fffffff),
      },
      ['requestId', 'accept', 'revision'],
      (p) async {
        prune();
        final request = _r2RequestKey(p);
        if (p.optionalBool('accept') != true) {
          return {'requestId': request, 'saved': false, 'approved': false};
        }
        final entry = previews[request];
        if (entry == null) {
          throw const FormatException('Preview is missing or has expired.');
        }
        if (entry.revision != p.integer('revision', 1, 0x7fffffff)) {
          throw const FormatException(
            'This preview was replaced; preview again.',
          );
        }
        if (!entry.draft.canSubmit) {
          throw const FormatException(
            'Resolve the preview issues before saving.',
          );
        }
        if (entry.committed case final result?) return result;
        if (entry.pending case final task?) return task;

        Future<Map<String, Object?>> write() async {
          final saved = await commitR2PlanDraft(
            app,
            entry.draft,
            id: 'plan_mcp_intake_$request',
          );
          if (saved == null) {
            throw const FormatException('Could not save the plan safely.');
          }
          return {
            'requestId': request,
            'saved': true,
            'entry': await verifyPlan(saved.id),
          };
        }

        final task = write();
        entry.pending = task;
        try {
          final result = await task;
          return entry.committed = result;
        } finally {
          entry.pending = null;
        }
      },
      idempotent: true,
    ),
  ];
}

Map<String, Object?> _r2DateEventJson(R2DateEvent event, DateTime now) {
  final calculated = evaluateR2DateEvent(event, R2CivilDate.fromLocal(now));
  return {
    'id': event.id,
    'title': event.title,
    'day': event.originalDay.toString(),
    'kind': event.kind.name,
    'annual': event.annual,
    'archived': event.archived,
    'pinned': event.pinned,
    'position': event.position,
    'unit': event.unit.name,
    'note': event.note,
    'colorArgb': event.colorArgb,
    'reminderMinutesOfDay': event.reminderMinutesOfDay,
    'reminderLeadDays': event.reminderLeadDays,
    'displayDay': calculated.day.toString(),
    'signedDaysUntil': calculated.signedDaysUntil,
  };
}

List<FocusFlowMcpTool> _r2DateEventTools({
  required R2DateEventRepository repo,
  required DateTime Function() clock,
  required Future<bool> Function(String, String) confirm,
}) {
  final kinds = R2DateEventKind.values.map((kind) => kind.name);
  final units = R2DateEventUnit.values.map((unit) => unit.name);
  final eventFields = <String, Object?>{
    'title': _str(200),
    'day': _localDate,
    'kind': _enum(kinds),
    'annual': _bool,
    'pinned': _bool,
    'unit': _enum(units),
    'note': _str(1000),
    'colorArgb': _int(0, 0xffffffff),
    'clearColor': _bool,
    'reminderMinutesOfDay': _int(0, 1439),
    'reminderLeadDays': _int(0, 366),
    'clearReminder': _bool,
  };

  R2DateEvent fromArgs(
    _Args a,
    String id,
    int position, [
    R2DateEvent? before,
  ]) {
    final has = a.values.containsKey;
    final kind = has('kind')
        ? R2DateEventKind.values.byName(a.choice('kind', kinds))
        : before!.kind;
    final clearColor = a.optionalBool('clearColor') ?? false;
    final clearReminder = a.optionalBool('clearReminder') ?? false;
    if (clearColor && has('colorArgb') ||
        clearReminder && has('reminderMinutesOfDay')) {
      throw const FormatException('Cannot set and clear a field together.');
    }
    final reminderTime = clearReminder
        ? null
        : has('reminderMinutesOfDay')
        ? a.integer('reminderMinutesOfDay', 0, 1439)
        : before?.reminderMinutesOfDay;
    if (has('reminderLeadDays') && (clearReminder || reminderTime == null)) {
      throw const FormatException(
        'Choose a reminder time before setting its advance days.',
      );
    }
    return R2DateEvent(
      id: id,
      position: position,
      archived: before?.archived ?? false,
      title: has('title') ? a.text('title') : before!.title,
      originalDay: has('day')
          ? R2CivilDate.parse(a.text('day', 10))
          : before!.originalDay,
      kind: kind,
      annual:
          a.optionalBool('annual') ??
          before?.annual ??
          (kind != R2DateEventKind.countdown),
      pinned: a.optionalBool('pinned') ?? before?.pinned ?? false,
      unit: has('unit')
          ? R2DateEventUnit.values.byName(a.choice('unit', units))
          : before?.unit ?? R2DateEventUnit.days,
      note: a.optionalText('note', 1000) ?? before?.note ?? '',
      colorArgb: clearColor
          ? null
          : has('colorArgb')
          ? a.integer('colorArgb', 0, 0xffffffff)
          : before?.colorArgb,
      reminderMinutesOfDay: reminderTime,
      reminderLeadDays: clearReminder
          ? 0
          : has('reminderLeadDays')
          ? a.integer('reminderLeadDays', 0, 366)
          : before?.reminderLeadDays ?? 0,
    );
  }

  Future<R2DateEvent> requireId(String id) async =>
      await repo.get(id) ??
      (throw const FormatException('Date event not found.'));
  Map<String, Object?> result(R2DateEvent item) =>
      _r2DateEventJson(item, clock());
  Map<String, Object?> creationFields(R2DateEvent item) => result(item)
    ..remove('position')
    ..remove('archived')
    ..remove('displayDay')
    ..remove('signedDaysUntil');

  return [
    _tool(
      'list_date_events',
      'Read R2 date events using the desktop archive scope.',
      {
        'archived': _bool,
        'includeBoth': _bool,
        'kind': _enum(kinds),
        'limit': _int(1, 100),
      },
      [],
      (p) async {
        final both = p.optionalBool('includeBoth') ?? false;
        final archived = p.optionalBool('archived');
        final kind = p.values.containsKey('kind')
            ? R2DateEventKind.values.byName(p.choice('kind', kinds))
            : null;
        if (both && archived != null) {
          throw const FormatException('Choose one archive scope.');
        }
        final items = await repo.list(
          archived: both ? null : archived ?? false,
          kind: kind,
        );
        return {
          'events': items
              .take(p.integer('limit', 1, 100, defaultValue: 40))
              .map(result)
              .toList(),
        };
      },
      readOnly: true,
    ),
    _tool(
      'create_date_event',
      'Create an isolated R2 date event.',
      {'requestId': _r2Request, ...eventFields},
      ['requestId', 'title', 'day', 'kind'],
      (p) async {
        final id = 'date_mcp_${_r2RequestKey(p)}';
        final schedule = await repo.list(archived: false);
        final nextPosition = schedule.fold<int>(
          0,
          (index, item) => index > item.position ? index : item.position + 1,
        );
        final item = fromArgs(p, id, nextPosition);
        final existing = await repo.get(id);
        if (existing != null) {
          if (jsonEncode(creationFields(existing)) !=
              jsonEncode(creationFields(item))) {
            throw const FormatException(
              'Request differs from the existing date event.',
            );
          }
          return {'event': result(existing), 'replayed': true};
        }
        await repo.create(item);
        return {'event': result(await requireId(id))};
      },
      idempotent: true,
    ),
    _tool(
      'update_date_event',
      'Update a date event using the desktop repository.',
      {'id': _str(), ...eventFields},
      ['id'],
      (p) async {
        final id = p.text('id');
        final before = await requireId(id);
        final item = fromArgs(p, id, before.position, before);
        if (!await repo.update(item, expected: before)) {
          throw const FormatException('Could not update the date event.');
        }
        return {'event': result(await requireId(id))};
      },
      idempotent: true,
    ),
    _tool(
      'set_date_event_archive',
      'Archive or restore an R2 date event.',
      {'id': _str(), 'archived': _bool},
      ['id', 'archived'],
      (p) async {
        final id = p.text('id');
        final archived = p.optionalBool('archived')!;
        final before = await requireId(id);
        if (before.archived != archived) {
          final written = archived
              ? await repo.archive(id)
              : await repo.restore(id);
          if (!written)
            throw const FormatException('Date event could not be changed.');
        }
        return {'event': result(await requireId(id))};
      },
      idempotent: true,
    ),
    _tool(
      'reorder_date_events',
      'Replace the full display order in one archive scope without changing pins.',
      {
        'archived': _bool,
        'ids': {'type': 'array', 'items': _str(), 'maxItems': 1000},
      },
      ['ids'],
      (p) async {
        final ids = p.values['ids'];
        if (ids is! List ||
            ids.length > 1000 ||
            ids.any((id) => id is! String || id.isEmpty || id.length > 200)) {
          throw const FormatException('Invalid ordered date-event IDs.');
        }
        final archived = p.optionalBool('archived') ?? false;
        await repo.reorder(ids.cast<String>(), archived: archived);
        return {
          'events': (await repo.list(archived: archived)).map(result).toList(),
        };
      },
      idempotent: true,
    ),
    _tool(
      'delete_date_event',
      'Permanently delete a date event after local confirmation.',
      {'id': _str()},
      ['id'],
      (p) async {
        final id = p.text('id');
        final old = await requireId(id);
        if (!await confirm('删除倒数日', '确认永久删除「${old.title}」？')) {
          return {'approved': false, 'deleted': false};
        }
        final current = await requireId(id);
        if (jsonEncode(result(old)) != jsonEncode(result(current))) {
          throw const FormatException('Date event changed while confirming.');
        }
        final deleted = await repo.delete(id, expected: old);
        if (!deleted || await repo.get(id) != null) {
          throw const FormatException(
            'Date event deletion could not be verified.',
          );
        }
        return {'approved': true, 'deleted': true};
      },
      destructive: true,
    ),
  ];
}

List<FocusFlowMcpTool> _r2ReminderTools({
  required AppState app,
  required DateTime Function() clock,
  required Future<Map<String, Object?>> Function(String) verifyPlan,
}) {
  const scopes = ['one', 'series'];
  const basis = ['scheduled', 'deadline', 'absolute'];
  final identity = <String, Object?>{'id': _str(), 'scope': _enum(scopes)};
  final ruleFields = <String, Object?>{
    'basis': _enum(basis),
    'minutes': _int(0, PlanReminder.maxLead),
    'at': _time,
  };
  PlanEntry getPlan(_Args input) {
    final id = input.text('id');
    final scope = input.choice('scope', scopes);
    final series = app.planSeriesById(id);
    if (scope == 'one' && series?.id == id) {
      throw const FormatException(
        'Select an occurrence or use the series scope.',
      );
    }
    final result = scope == 'series' ? series : app.planById(id);
    return result ?? (throw const FormatException('Plan not found.'));
  }

  return [
    _tool(
      'list_plan_reminders',
      'Read the desktop reminder rules of an exact plan or repeated series.',
      identity,
      ['id', 'scope'],
      (p) {
        final plan = getPlan(p);
        return {
          'id': plan.id,
          'rules': plan.effectiveReminderRules
              .map((rule) => rule.toJson())
              .toList(),
        };
      },
      readOnly: true,
    ),
    _tool(
      'replace_plan_reminders',
      'Replace or clear local reminder rules through the desktop editor command.',
      {
        ...identity,
        'rules': {
          'type': 'array',
          'maxItems': 20,
          'items': _schema(ruleFields, ['basis']),
        },
        'acknowledgePast': _bool,
      },
      ['id', 'scope', 'rules'],
      (p) async {
        final plan = getPlan(p);
        final input = p.values['rules'];
        if (input is! List || input.length > 20) {
          throw const FormatException('Use at most 20 reminder rules.');
        }
        final rules = <PlanReminder>{};
        for (final raw in input) {
          if (raw is! Map || raw.keys.any((key) => key is! String)) {
            throw const FormatException('Invalid reminder rule.');
          }
          final item = _Args(raw.cast<String, Object?>(), ruleFields, [
            'basis',
          ]);
          final source = item.choice('basis', basis);
          final absolute = source == 'absolute';
          if (absolute != item.values.containsKey('at') ||
              absolute == item.values.containsKey('minutes')) {
            throw const FormatException(
              'Specify only the matching reminder value.',
            );
          }
          if (absolute) {
            rules.add(PlanReminder.absolute(item.date('at')));
          } else {
            final minutes = item.integer('minutes', 0, PlanReminder.maxLead);
            if (source == 'deadline') {
              if (plan.effectiveDeadline == null) {
                throw const FormatException(
                  'Set a deadline before its reminder.',
                );
              }
              rules.add(PlanReminder.deadline(minutes));
            } else {
              rules.add(PlanReminder.scheduled(minutes));
            }
          }
        }
        final now = clock();
        final past = rules
            .where((rule) {
              final when = switch (rule.basis) {
                PlanReminderBasis.scheduled => plan.at.subtract(
                  Duration(minutes: rule.minutes!),
                ),
                PlanReminderBasis.deadline => plan.effectiveDeadline!.subtract(
                  Duration(minutes: rule.minutes!),
                ),
                PlanReminderBasis.absolute => rule.at!,
              };
              return !when.isAfter(now);
            })
            .map((rule) => rule.toJson())
            .toList();
        if (past.isNotEmpty && p.optionalBool('acknowledgePast') != true) {
          return {
            'saved': false,
            'requiresPastAcknowledgment': true,
            'pastRules': past,
          };
        }
        final saved = await app.savePlanEditCommitted(
          expectedPlan: plan,
          editSeries: p.choice('scope', scopes) == 'series',
          title: plan.title,
          at: plan.at,
          note: plan.note,
          schedule: plan.schedule,
          deadline: plan.deadline,
          deadlineHasTime: plan.deadlineHasTime,
          reminderRules: rules.toList(),
        );
        if (!saved) {
          throw const FormatException(
            'The plan changed or reminders were invalid.',
          );
        }
        return {'saved': true, 'entry': await verifyPlan(plan.id)};
      },
      idempotent: true,
    ),
  ];
}

List<FocusFlowMcpTool> _r2SeriesTools({
  required AppState app,
  required Future<Map<String, Object?>> Function(String) verifyPlan,
  required Future<bool> Function(String, String) confirm,
}) {
  const scopes = ['whole', 'following'];
  final frequencies = RecurrenceFrequency.values
      .where((kind) => kind != RecurrenceFrequency.afterCompletion)
      .map((kind) => kind.name);
  final patterns = MonthlyPattern.values.map((kind) => kind.name);
  final recurrenceFields = <String, Object?>{
    'frequency': _enum(frequencies),
    'interval': _int(1, 366),
    'weekdays': {'type': 'array', 'items': _int(1, 7), 'maxItems': 7},
    'pattern': _enum(patterns),
    'day': _int(1, 31),
    'nth': _int(-1, 5),
    'weekday': _int(1, 7),
    'month': _int(1, 12),
    'until': _localDate,
    'count': _int(1, 10000),
  };
  return [
    _tool(
      'stop_plan_series',
      'Stop a fixed series on or after a local date, keeping recorded history. '
          'Requires local confirmation.',
      {'id': _str(), 'effectiveFrom': _localDate},
      ['id'],
      (p) async {
        final id = p.text('id');
        final series = app.planSeriesById(id);
        if (series == null || series.seriesArchived) {
          throw const FormatException('Active fixed series not found.');
        }
        final day = p.values.containsKey('effectiveFrom')
            ? p.localDate('effectiveFrom')
            : app.today;
        final dateLabel = day.toIso8601String().split('T').first;
        if (!await confirm(
          '确认停止重复系列',
          '从 $dateLabel 起停止重复并保留已记录历史？\n${series.title}',
        )) {
          return {'id': series.id, 'stopped': false, 'approved': false};
        }
        if (app.planSeriesById(id) != series ||
            !await app.stopPlanSeries(id, effectiveFrom: day)) {
          throw const FormatException('Series changed or could not be saved.');
        }
        final saved = app.planSeriesById(id)?.seriesStopsOn;
        if (saved == null || saved.isAfter(day)) {
          throw const FormatException('Series stop was not verified.');
        }
        return {'id': series.id, 'stopped': true, 'approved': true};
      },
      destructive: true,
    ),
    _tool(
      'revise_completion_series',
      'Edit a completion-based series from its exact pending tail occurrence. '
          'Counts are remaining occurrences including that tail. History and '
          'protected occurrence data are kept. Requires local confirmation.',
      {
        'id': _str(),
        'at': _time,
        'title': _str(200),
        'note': _str(1000),
        'deadline': _planFields['deadline'],
        'quadrant': _quadrants,
        'interval': _int(1, 366),
        'until': _localDate,
        'count': _int(1, 10000),
      },
      ['id', 'at', 'title', 'note', 'deadline', 'interval'],
      (p) async {
        final id = p.text('id');
        final occurrence = app.planById(id);
        final draft = occurrence == null
            ? null
            : app.completionSeriesDraft(occurrence);
        final root = app.planSeriesById(id);
        if (occurrence == null || draft == null || root == null) {
          throw const FormatException(
            'Select the exact pending tail of an active completion series.',
          );
        }
        final has = p.values.containsKey;
        final rule = RecurrenceRule(
          frequency: RecurrenceFrequency.afterCompletion,
          interval: p.integer('interval', 1, 366),
          until: has('until') ? p.localDate('until') : null,
          count: has('count') ? p.integer('count', 1, 10000) : null,
        );
        final at = p.date('at');
        if (RecurrenceEngine.validate(rule, at) case final issue?) {
          return {'saved': false, 'issue': issue.name};
        }
        final due = p.optionalDeadline('deadline');
        if (due != null && due.effective.isBefore(at)) {
          throw const FormatException(
            'The deadline cannot precede scheduling.',
          );
        }
        if (due == null &&
            draft.effectiveReminderRules.any(
              (rule) => rule.basis == PlanReminderBasis.deadline,
            )) {
          throw const FormatException(
            'Remove the deadline-based reminder before clearing its deadline.',
          );
        }
        final title = p.text('title');
        final note = p.optionalText('note', 1000)!;
        final quadrant = p.priority();
        if (!await confirm(
          '确认修改完成后重复系列',
          '从第 ${occurrence.chainOrdinal} 次起修改“${root.title}”的安排及重复规则，'
              '保留已有历史和受保护的本次记录？\n'
              '新名称：$title\n安排：$at'
              '${quadrant == null ? '' : '\n象限：${quadrant.label}'}'
              '\n完成后间隔：${rule.interval} 天'
              '${rule.count == null ? '' : '，剩余 ${rule.count} 次'}'
              '${rule.until == null ? '' : '，截至 ${PlanEntry.dayKey(rule.until!)}'}',
        )) {
          return {'id': id, 'saved': false, 'approved': false};
        }
        final saved = await app.saveCompletionSeriesRevision(
          expectedSeries: root,
          expectedOccurrence: occurrence,
          rule: rule,
          at: at,
          title: title,
          note: note,
          quadrant: quadrant,
          deadline: due?.at,
          deadlineHasTime: due?.hasTime ?? false,
        );
        if (!saved) {
          throw const FormatException(
            'The occurrence or series changed, or the revision was invalid.',
          );
        }
        return {
          'saved': true,
          'approved': true,
          'series': await verifyPlan(root.id),
          'entry': await verifyPlan(id),
        };
      },
      destructive: true,
    ),
    _tool(
      'revise_fixed_series',
      'Edit a fixed series or a following segment using the same atomic '
          'desktop recurrence command while retaining occurrence identities.',
      {
        'id': _str(),
        'scope': _enum(scopes),
        'effectiveFrom': _localDate,
        'at': _time,
        'title': _str(200),
        'note': _str(1000),
        'deadline': _planFields['deadline'],
        'quadrant': _quadrants,
        'recurrence': _schema(recurrenceFields, ['frequency']),
      },
      ['id', 'scope', 'at', 'title', 'note', 'deadline', 'recurrence'],
      (p) async {
        final id = p.text('id');
        final root = app.planSeriesById(id);
        if (root == null) throw const FormatException('Series not found.');
        final following = p.choice('scope', scopes) == 'following';
        if (following != p.values.containsKey('effectiveFrom')) {
          throw const FormatException(
            'Choose the effective day only for following scope.',
          );
        }
        final from = following ? p.localDate('effectiveFrom') : root.day;
        final input = p.values['recurrence'];
        if (input is! Map || input.keys.any((key) => key is! String)) {
          throw const FormatException('Invalid fixed recurrence.');
        }
        final schema = _Args(input.cast<String, Object?>(), recurrenceFields, [
          'frequency',
        ]);
        final weekdays = schema.values['weekdays'] ?? const [];
        if (weekdays is! List ||
            weekdays.length > 7 ||
            weekdays.any((day) => day is! int || day < 1 || day > 7)) {
          throw const FormatException('Use weekdays 1 through 7.');
        }
        final has = schema.values.containsKey;
        final frequency = RecurrenceFrequency.values.byName(
          schema.choice('frequency', frequencies),
        );
        final rule = RecurrenceRule(
          frequency: frequency,
          interval: schema.integer('interval', 1, 366, defaultValue: 1),
          weekdays: weekdays.cast<int>().toSet(),
          monthlyPattern: has('pattern')
              ? MonthlyPattern.values.byName(schema.choice('pattern', patterns))
              : MonthlyPattern.day,
          dayOfMonth: has('day') ? schema.integer('day', 1, 31) : null,
          nth: has('nth') ? schema.integer('nth', -1, 5) : null,
          weekday: has('weekday') ? schema.integer('weekday', 1, 7) : null,
          monthOfYear: has('month') ? schema.integer('month', 1, 12) : null,
          until: has('until') ? schema.localDate('until') : null,
          count: has('count') ? schema.integer('count', 1, 10000) : null,
        );
        final start = p.date('at');
        if (RecurrenceEngine.validate(rule, start) case final issue?) {
          return {'saved': false, 'issue': issue.name};
        }
        final due = p.optionalDeadline('deadline');
        final saved = await app.saveFixedSeriesRevision(
          expectedSeries: root,
          effectiveFrom: from,
          rule: rule,
          at: start,
          title: p.text('title'),
          note: p.optionalText('note', 1000)!,
          quadrant: p.priority(),
          deadline: due?.at,
          deadlineHasTime: due?.hasTime ?? false,
        );
        if (!saved) {
          throw const FormatException(
            'The series changed, or its revision was invalid.',
          );
        }
        return {'saved': true, 'entry': await verifyPlan(root.id)};
      },
    ),
  ];
}

FocusFlowMcpTool _r2StartPlanFocusTool({
  required AppState app,
  required TimerController timer,
  required Future<bool> Function(String, String) confirm,
  required Map<String, Object?> Function() timerState,
}) => _tool(
  'start_plan_focus',
  'Start focus for an exact pending plan or occurrence; switching an active '
      'timer requires confirmation in FocusFlow.',
  {'id': _str(), 'timerConfig': _timerConfig},
  ['id'],
  (p) async {
    final id = p.text('id');
    PlanEntry requirePending() {
      final plan = app.planById(id);
      if (plan == null ||
          plan.status != PlanStatus.pending ||
          app.planSeriesById(id)?.id == id) {
        throw const FormatException('Select an exact pending plan occurrence.');
      }
      return plan;
    }

    requirePending();
    final fallback = TaskTimerConfig(mode: TimerMode.countdown);
    final config = p.timerConfig(fallback) ?? fallback;
    if (timer.isLocked) {
      final snapshot = timer.state;
      if (snapshot.planLink?.planId == id) {
        return {'started': false, 'alreadyActive': true, 'timer': timerState()};
      }
      if (!await confirm('已有计时正在进行', '先结算当前有效专注，再启动选中的计划？')) {
        return {'started': false, 'approved': false, 'timer': timerState()};
      }
      final current = timer.state;
      if (snapshot.sessionStartedAt != current.sessionStartedAt ||
          snapshot.status != current.status ||
          snapshot.startedAt != current.startedAt ||
          snapshot.planLink?.planId != current.planLink?.planId) {
        throw const FormatException(
          'The active timer changed while confirming.',
        );
      }
      requirePending();
      timer.stopGroup();
      timer.finish();
    }
    final plan = requirePending();
    if (!timer.startForPlan(
      PlanFocusLink(planId: plan.id, titleSnapshot: plan.title),
      config,
    ))
      throw const FormatException('Could not start the planned focus safely.');
    return {'started': true, 'timer': timerState()};
  },
  destructive: true,
);

FocusFlowMcpTool _r2CompletionLifecycleTool({
  required AppState app,
  required TimerController timer,
  required DateTime Function() clock,
}) {
  final actions = CompletionAction.values.map((action) => action.name);
  return _tool(
    'change_completion_repeat_occurrence',
    'Apply a desktop completion-based recurrence transition. Explicitly choose '
        'what happens after abandonment or a restoration history conflict.',
    {
      'id': _str(),
      'action': _enum(actions),
      'nextOnAbandon': _localDate,
      'stopOnAbandon': _bool,
      'restoreIndependent': _bool,
    },
    ['id', 'action'],
    (p) async {
      final id = p.text('id');
      if (PlanEntry.parseChainOccurrenceId(id) == null) {
        throw const FormatException('Select a completion-based occurrence.');
      }
      final action = CompletionAction.values.byName(
        p.choice('action', actions),
      );
      final stop = p.optionalBool('stopOnAbandon');
      final hasNext = p.values.containsKey('nextOnAbandon');
      final independent = p.optionalBool('restoreIndependent');
      if (action != CompletionAction.abandon && (stop != null || hasNext) ||
          stop == true && hasNext ||
          action != CompletionAction.restore && independent != null) {
        throw const FormatException(
          'Supply only choices that match the transition.',
        );
      }
      if (timer.isLocked &&
          timer.state.planLink?.planId == id &&
          action != CompletionAction.restore) {
        return {'saved': false, 'requiresDesktopTimerDecision': true};
      }
      final effect = await app.changeCompletionOccurrence(
        id,
        action,
        now: clock(),
        nextDay: hasNext ? p.localDate('nextOnAbandon') : null,
        stopOnAbandon: stop ?? false,
        restoreIndependent: independent ?? false,
      );
      return {
        'saved':
            effect != CompletionEffect.invalid &&
            effect != CompletionEffect.requiresAbandonChoice &&
            effect != CompletionEffect.historyConflict,
        'id': id,
        'effect': effect.name,
      };
    },
  );
}
