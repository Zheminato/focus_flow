import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';
import 'date_event.dart';
import 'date_event_repository.dart';

const _colors = <int>[0xff365681, 0xff407260, 0xff865462, 0xff785d31];
final _random = Random.secure();

String _label(R2DateEventKind kind) => switch (kind) {
  R2DateEventKind.countdown => '倒数',
  R2DateEventKind.anniversary => '纪念',
  R2DateEventKind.birthday => '生日',
};

enum _PageAction { categories, manual, nearest, archived }

enum _CardAction { edit, pin, earlier, later, archive, delete }

class R2DateEventsPage extends StatefulWidget {
  const R2DateEventsPage({
    super.key,
    required this.repository,
    this.clock,
    this.targetRequests,
  });
  final R2DateEventRepository repository;
  final DateTime Function()? clock;

  /// Parent selects this page before issuing a fresh, unique request.
  final ValueListenable<({String id, int request})?>? targetRequests;

  @override
  State<R2DateEventsPage> createState() => _R2DateEventsPageState();
}

class _R2DateEventsPageState extends State<R2DateEventsPage> {
  List<R2DateEvent> _events = [];
  R2DateEventKind? _kind;
  bool _categories = false;
  bool _archived = false;
  bool _nearest = false;
  bool _busy = true;
  bool _error = false;
  Timer? _midnight;
  bool _editorOpen = false;
  int _loadGeneration = 0;
  ({String id, int request})? _lastTarget;

  DateTime get _now => (widget.clock ?? DateTime.now)().toLocal();
  R2DateEventRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    widget.targetRequests?.addListener(_scheduleTarget);
    _repo.revision.addListener(_repositoryChanged);
    _load();
    _scheduleMidnight();
  }

  @override
  void didUpdateWidget(covariant R2DateEventsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.revision.removeListener(_repositoryChanged);
      _repo.revision.addListener(_repositoryChanged);
      _repositoryChanged();
    }
    if (oldWidget.targetRequests != widget.targetRequests) {
      oldWidget.targetRequests?.removeListener(_scheduleTarget);
      widget.targetRequests?.addListener(_scheduleTarget);
      _lastTarget = null;
      _scheduleTarget();
    }
  }

  void _scheduleTarget() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _busy || _error || _editorOpen) return;
      final request = widget.targetRequests?.value;
      if (request == null || request == _lastTarget) return;
      _lastTarget = request;
      final event = _events
          .where((event) => event.id == request.id)
          .firstOrNull;
      if (event == null) return;
      setState(() {
        _kind = null;
        _archived = event.archived;
      });
      unawaited(_edit(event.kind, event));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    widget.targetRequests?.removeListener(_scheduleTarget);
    _repo.revision.removeListener(_repositoryChanged);
    _midnight?.cancel();
    super.dispose();
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = _now;
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleMidnight();
    });
  }

  void _repositoryChanged() => unawaited(_load());

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    try {
      final events = await _repo.list(archived: null);
      if (mounted && generation == _loadGeneration)
        setState(() {
          _events = events;
          _error = false;
          _busy = false;
        });
      _scheduleTarget();
    } catch (_) {
      if (mounted && generation == _loadGeneration)
        setState(() {
          _error = true;
          _busy = false;
        });
    }
  }

  Future<void> _write(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('未保存，请刷新后重试。')));
    }
  }

  Future<void> _edit(R2DateEventKind kind, [R2DateEvent? original]) async {
    if (_editorOpen || _busy) return;
    final scope = await _showEditor(kind, original);
    if (!mounted || scope == null) return;
    await _write(() async {
      if (original == null) {
        await _repo.create(scope);
      } else if (!await _repo.update(scope)) {
        throw StateError('Event no longer exists.');
      }
    });
  }

  Future<R2DateEvent?> _showEditor(
    R2DateEventKind kind,
    R2DateEvent? original,
  ) async {
    _editorOpen = true;
    try {
      return await showDialog<R2DateEvent>(
        context: context,
        builder: (_) => _DateEditor(
          kind: kind,
          original: original,
          today: R2CivilDate.fromLocal(_now),
          nextPosition: _events.fold(
            0,
            (maxPosition, e) => max(maxPosition, e.position + 1),
          ),
        ),
      );
    } finally {
      _editorOpen = false;
      if (mounted) _scheduleTarget();
    }
  }

  void _onPageAction(_PageAction action) => setState(() {
    switch (action) {
      case _PageAction.categories:
        _categories = !_categories;
        if (!_categories) _kind = null;
      case _PageAction.manual:
        _nearest = false;
      case _PageAction.nearest:
        _nearest = true;
      case _PageAction.archived:
        _archived = !_archived;
    }
  });

  Future<void> _onCardAction(R2DateEvent event, _CardAction action) async {
    switch (action) {
      case _CardAction.edit:
        return _edit(event.kind, event);
      case _CardAction.archive:
        return _write(() async {
          final found = event.archived
              ? await _repo.restore(event.id)
              : await _repo.archive(event.id);
          if (!found) throw StateError('Event no longer exists.');
        });
      case _CardAction.delete:
        return _confirmDelete(event);
      case _CardAction.pin:
        return _write(() async {
          final changed = R2DateEvent(
            id: event.id,
            title: event.title,
            originalDay: event.originalDay,
            kind: event.kind,
            annual: event.annual,
            archived: event.archived,
            pinned: !event.pinned,
            position: event.position,
            unit: event.unit,
            note: event.note,
            colorArgb: event.colorArgb,
            reminderMinutesOfDay: event.reminderMinutesOfDay,
            reminderLeadDays: event.reminderLeadDays,
          );
          if (!await _repo.update(changed))
            throw StateError('Event no longer exists.');
        });
      case _CardAction.earlier:
      case _CardAction.later:
        return _write(() async {
          final scope = _events
              .where((e) => e.archived == event.archived)
              .toList();
          final peers = scope
              .where(
                (e) =>
                    e.pinned == event.pinned &&
                    (_kind == null || e.kind == _kind),
              )
              .toList();
          final index = peers.indexWhere((e) => e.id == event.id);
          final destination = index + (action == _CardAction.earlier ? -1 : 1);
          if (index < 0 || destination < 0 || destination >= peers.length)
            return;
          final a = scope.indexWhere((e) => e.id == event.id);
          final b = scope.indexWhere((e) => e.id == peers[destination].id);
          final ids = scope.map((e) => e.id).toList();
          final first = ids[a];
          ids[a] = ids[b];
          ids[b] = first;
          await _repo.reorder(ids, archived: event.archived);
        });
    }
  }

  Future<void> _confirmDelete(R2DateEvent event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('永久删除倒数日？'),
        content: Text('「${event.title}」和相关提醒将被删除，无法撤销。想保留记录可选择归档。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('r2-date-delete-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Theme.of(dialog).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('永久删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _write(() async {
      if (!await _repo.delete(event.id, expected: event)) {
        throw StateError('Event changed during confirmation.');
      }
    });
  }

  List<PopupMenuEntry<_CardAction>> _actions(R2DateEvent event) => [
    const PopupMenuItem(value: _CardAction.edit, child: Text('编辑')),
    if (!event.archived)
      PopupMenuItem(
        value: _CardAction.pin,
        child: Text(event.pinned ? '取消置顶' : '置顶'),
      ),
    if (!_nearest) ...[
      const PopupMenuItem(value: _CardAction.earlier, child: Text('向前移动')),
      const PopupMenuItem(value: _CardAction.later, child: Text('向后移动')),
    ],
    PopupMenuItem(
      value: _CardAction.archive,
      child: Text(event.archived ? '恢复' : '归档'),
    ),
    const PopupMenuDivider(),
    const PopupMenuItem(value: _CardAction.delete, child: Text('删除')),
  ];

  Future<void> _contextMenu(R2DateEvent event, Offset point) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final local = overlay.globalToLocal(point);
    final selected = await showMenu<_CardAction>(
      context: context,
      position: RelativeRect.fromSize(local & Size.zero, overlay.size),
      items: _actions(event),
    );
    if (mounted && selected != null) await _onCardAction(event, selected);
  }

  Widget _card(R2DateEvent event, R2CivilDate today, double width) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = evaluateR2DateEvent(event, today);
    final accent = event.colorArgb == null
        ? scheme.primary
        : Color(event.colorArgb!);
    final number = value.isToday
        ? '今天'
        : switch (value.unit) {
            R2DateEventUnit.days => '${value.absoluteDays} 天',
            R2DateEventUnit.weeks =>
              '${value.weeks} 周 ${value.remainingDays} 天',
          };
    return SizedBox(
      key: ValueKey('r2-date-card-${event.id}'),
      width: width,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _edit(event.kind, event),
          onSecondaryTapUp: (details) =>
              _contextMenu(event, details.globalPosition),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (event.pinned) ...[
                      Icon(Icons.push_pin_outlined, size: 16, color: accent),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        event.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    PopupMenuButton<_CardAction>(
                      key: ValueKey('r2-date-actions-${event.id}'),
                      tooltip: '倒数日操作',
                      onSelected: (action) => _onCardAction(event, action),
                      itemBuilder: (_) => _actions(event),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  value.isToday
                      ? _label(event.kind)
                      : '${_label(event.kind)} · ${value.signedDaysUntil > 0 ? '还有' : '已经'}',
                  style: theme.textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  number,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(value.day.toString(), style: theme.textTheme.bodySmall),
                if (event.note.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      event.note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = R2CivilDate.fromLocal(_now);
    final visible = _events
        .where(
          (e) => e.archived == _archived && (_kind == null || _kind == e.kind),
        )
        .toList();
    if (_nearest)
      visible.sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        final byDate = evaluateR2DateEvent(
          a,
          today,
        ).absoluteDays.compareTo(evaluateR2DateEvent(b, today).absoluteDays);
        return byDate == 0 ? a.position.compareTo(b.position) : byDate;
      });
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _archived ? '倒数日 · 已归档' : '倒数日',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              PopupMenuButton<R2DateEventKind>(
                key: const ValueKey('r2-date-add'),
                tooltip: '新建倒数日',
                icon: const Icon(Icons.add),
                enabled: !_busy && !_archived,
                onSelected: _edit,
                itemBuilder: (_) => [
                  for (final kind in R2DateEventKind.values)
                    PopupMenuItem(value: kind, child: Text(_label(kind))),
                ],
              ),
              PopupMenuButton<_PageAction>(
                key: const ValueKey('r2-date-menu'),
                tooltip: '倒数日选项',
                onSelected: _onPageAction,
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: _PageAction.categories,
                    checked: _categories,
                    child: const Text('显示分类'),
                  ),
                  CheckedPopupMenuItem(
                    value: _PageAction.manual,
                    checked: !_nearest,
                    child: const Text('手动排序'),
                  ),
                  CheckedPopupMenuItem(
                    value: _PageAction.nearest,
                    checked: _nearest,
                    child: const Text('按日期远近'),
                  ),
                  PopupMenuItem(
                    value: _PageAction.archived,
                    child: Text(_archived ? '返回倒数日' : '查看归档'),
                  ),
                ],
              ),
            ],
          ),
          if (_categories)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in <R2DateEventKind?>[
                    null,
                    ...R2DateEventKind.values,
                  ])
                    ChoiceChip(
                      label: Text(kind == null ? '全部' : _label(kind)),
                      selected: _kind == kind,
                      onSelected: (_) => setState(() => _kind = kind),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Expanded(
            child: _error
                ? Center(
                    child: TextButton(
                      onPressed: _load,
                      child: const Text('读取失败，重试'),
                    ),
                  )
                : visible.isEmpty
                ? _busy
                      ? const Center(child: Text('正在读取…'))
                      : EmptyState(
                          icon: _archived
                              ? Icons.inventory_2_outlined
                              : Icons.event_available_outlined,
                          title: _kind != null
                              ? '此分类暂无项目'
                              : _archived
                              ? '暂无归档'
                              : '暂无倒数日',
                          message: _kind != null
                              ? '查看全部分类，找回其他项目。'
                              : _archived
                              ? '归档的倒数日会保留在这里，也可以恢复。'
                              : '用右上角的加号添加考试、纪念日或生日。',
                          action: _kind != null
                              ? TextButton(
                                  onPressed: () => setState(() => _kind = null),
                                  child: const Text('查看全部分类'),
                                )
                              : _archived
                              ? TextButton(
                                  onPressed: () =>
                                      _onPageAction(_PageAction.archived),
                                  child: const Text('返回倒数日'),
                                )
                              : null,
                        )
                : LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final event in visible)
                            _card(event, today, min(256, constraints.maxWidth)),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DateEditor extends StatefulWidget {
  const _DateEditor({
    required this.kind,
    required this.original,
    required this.today,
    required this.nextPosition,
  });
  final R2DateEventKind kind;
  final R2DateEvent? original;
  final R2CivilDate today;
  final int nextPosition;

  @override
  State<_DateEditor> createState() => _DateEditorState();
}

class _DateEditorState extends State<_DateEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.original?.title);
  late final _date = TextEditingController(
    text: (widget.original?.originalDay ?? widget.today).toString(),
  );
  late final _note = TextEditingController(text: widget.original?.note);
  late bool _annual =
      widget.original?.annual ?? widget.kind == R2DateEventKind.birthday;
  late R2DateEventUnit _unit = widget.original?.unit ?? R2DateEventUnit.days;
  late int? _color = widget.original?.colorArgb;
  late int? _reminder = widget.original?.reminderMinutesOfDay;
  late int _lastReminderTime = _reminder ?? 540;
  late final _lead = TextEditingController(
    text: '${widget.original?.reminderLeadDays ?? 0}',
  );

  int? get _validLead {
    final value = int.tryParse(_lead.text.trim());
    return value != null && value >= 0 && value <= 366 ? value : null;
  }

  bool get _canSave =>
      _title.text.trim().isNotEmpty &&
      _parsed(_date.text) != null &&
      (_reminder == null || _validLead != null);

  @override
  void dispose() {
    _title.dispose();
    _date.dispose();
    _note.dispose();
    _lead.dispose();
    super.dispose();
  }

  R2CivilDate? _parsed(String? input) {
    try {
      return R2CivilDate.parse(input?.trim() ?? '');
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  InputDecoration _input(String label, {String? hint, Widget? suffix}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
      );

  Future<void> _pickDate() async {
    final today = DateTime(
      widget.today.year,
      widget.today.month,
      widget.today.day,
    );
    final parsed = _parsed(_date.text);
    final initial = parsed == null
        ? today
        : DateTime(parsed.year, parsed.month, parsed.day);
    final first = DateTime(min(1900, initial.year));
    final last = DateTime(max(2100, initial.year), 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (!mounted || picked == null) return;
    setState(() => _date.text = R2CivilDate.fromLocal(picked).toString());
    _form.currentState?.validate();
  }

  void _save() {
    if (!_canSave || _form.currentState?.validate() != true) return;
    final original = widget.original;
    final id =
        original?.id ??
        'r2-date-${List.generate(16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    Navigator.of(context).pop(
      R2DateEvent(
        id: id,
        title: _title.text,
        originalDay: _parsed(_date.text)!,
        kind: widget.kind,
        annual: _annual,
        archived: original?.archived ?? false,
        pinned: original?.pinned ?? false,
        position: original?.position ?? widget.nextPosition,
        note: _note.text,
        unit: _unit,
        colorArgb: _color,
        reminderMinutesOfDay: _reminder,
        reminderLeadDays: _reminder == null ? 0 : _validLead!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      '${widget.original == null ? '新建' : '编辑'}${_label(widget.kind)}',
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                key: const ValueKey('r2-date-title'),
                controller: _title,
                autofocus: true,
                decoration: _input('名称', hint: '输入一个好辨认的名称'),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (_) => setState(() {}),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? '请输入名称' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const ValueKey('r2-date-day'),
                controller: _date,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (_) => setState(() {}),
                decoration: _input(
                  '日期',
                  hint: 'YYYY-MM-DD',
                  suffix: IconButton(
                    key: const ValueKey('r2-date-calendar'),
                    tooltip: '打开日历',
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    onPressed: _pickDate,
                  ),
                ),
                validator: (text) =>
                    _parsed(text) == null ? '请输入有效日期，例如 2026-12-03' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const ValueKey('r2-date-note'),
                controller: _note,
                decoration: _input('备注（可选）'),
                minLines: 2,
                maxLines: 4,
              ),
              SwitchListTile(
                key: const ValueKey('r2-date-annual'),
                contentPadding: EdgeInsets.zero,
                title: const Text('每年重复'),
                value: _annual,
                onChanged: (v) => setState(() => _annual = v),
              ),
              DropdownButtonFormField<R2DateEventUnit>(
                key: const ValueKey('r2-date-unit'),
                initialValue: _unit,
                decoration: _input('显示单位'),
                onChanged: (value) {
                  if (value != null) setState(() => _unit = value);
                },
                items: const [
                  DropdownMenuItem(
                    value: R2DateEventUnit.days,
                    child: Text('按天显示'),
                  ),
                  DropdownMenuItem(
                    value: R2DateEventUnit.weeks,
                    child: Text('按周显示'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('卡片颜色', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('默认'),
                    selected: _color == null,
                    onSelected: (_) => setState(() => _color = null),
                  ),
                  for (var i = 0; i < _colors.length; i++)
                    _ColorSwatch(
                      color: Color(_colors[i]),
                      label: const ['蓝色', '绿色', '玫瑰色', '琥珀色'][i],
                      selected: _color == _colors[i],
                      onSelected: () => setState(() => _color = _colors[i]),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('到期提醒'),
                subtitle: Text(
                  Theme.of(context).platform == TargetPlatform.windows
                      ? '需保持 FocusFlow 运行并允许 Windows 通知'
                      : '需允许系统通知',
                ),
                value: _reminder != null,
                onChanged: (enabled) => setState(
                  () => _reminder = enabled ? _lastReminderTime : null,
                ),
              ),
              if (_reminder case final minute?) ...[
                TextFormField(
                  key: const ValueKey('date-event-reminder-lead-days'),
                  controller: _lead,
                  keyboardType: TextInputType.number,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: _input('提前天数')
                      .copyWith(helperText: '0 为当天；最多可提前 366 天。'),
                  validator: (_) =>
                      _validLead == null ? '请输入 0–366 的整数。' : null,
                  onChanged: (_) => setState(() {}),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(
                    TimeOfDay(
                      hour: minute ~/ 60,
                      minute: minute % 60,
                    ).format(context),
                  ),
                  onPressed: () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: minute ~/ 60,
                        minute: minute % 60,
                      ),
                    );
                    if (mounted && time != null) {
                      setState(() {
                        _lastReminderTime = time.hour * 60 + time.minute;
                        _reminder = _lastReminderTime;
                      });
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(
        key: const ValueKey('r2-date-save'),
        onPressed: _canSave ? _save : null,
        child: const Text('保存'),
      ),
    ],
  );
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: IconButton(
      tooltip: label,
      onPressed: onSelected,
      icon: Container(
        width: 25,
        height: 25,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: selected
            ? const Icon(Icons.check_rounded, size: 17, color: Colors.white)
            : null,
      ),
    ),
  );
}
