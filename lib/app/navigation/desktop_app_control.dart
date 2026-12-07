import 'package:material_ui/material_ui.dart';

import '../../features/mcp/focus_flow_mcp_tools.dart';
import '../../features/plans/presentation/widgets/desktop_plan_calendar.dart';
import '../copy/app_copy_style.dart';
import '../copy/copy_provider.dart';
import '../state/theme_controller.dart';
import '../theme/theme_preset.dart';

class DesktopAppControl {
  DesktopAppControl(this.theme, this.copy);
  final ThemeController theme;
  final CopyController copy;
  Future<bool> Function(String title, String message)? showConsent;
  Object? Function(String page)? navigate;
  Object? Function(DesktopCalendarRequest request)? showCalendar;
  Future<bool> Function(bool visible)? setMini;

  Future<bool> confirm(String title, String message) async =>
      await showConsent?.call(title, message) ?? false;

  static String _choice(Object? value, List<String> valid) {
    if (value is! String || !valid.contains(value)) {
      throw const FormatException('Choose a supported value.');
    }
    return value;
  }

  static Map<String, Object?> _schema(
    Map<String, Object?> properties, [
    List<String> requiredKeys = const [],
  ]) => {
    'type': 'object',
    'properties': properties,
    'required': requiredKeys,
    'additionalProperties': false,
  };
  static Map<String, Object?> _options(List<String> values) => {
    'type': 'string',
    'enum': values,
  };

  static const _pages = [
    'home',
    'plans',
    'quadrants',
    'inbox',
    'tasks',
    'settings',
    'statistics',
    'focusHistory',
    'timerGroups',
    'syncSettings',
    'about',
    'back',
  ];
  Map<String, Object?> _appearance() => {
    'mode': theme.mode.name,
    'preset': theme.preset.name,
    'customColor': theme.useCustom
        ? theme.customColor
              ?.toARGB32()
              .toRadixString(16)
              .padLeft(8, '0')
              .substring(2)
        : null,
    'copyStyle': copy.style.name,
  };
  static final _views = [
    ...DesktopCalendarView.values.map((v) => v.name),
    'day',
  ];
  static final _modes = ThemeMode.values.map((v) => v.name).toList();
  static final _presets = ThemePreset.values.map((v) => v.name).toList();
  static final _styles = AppCopyStyle.values.map((v) => v.name).toList();

  List<FocusFlowMcpTool> get tools => [
    FocusFlowMcpTool(
      name: 'open_page',
      description: 'Open a FocusFlow page, or go back from a page opened by MCP. Leaves other dialogs and editors intact.',
      inputSchema: _schema({'page': _options(_pages)}, ['page']),
      call: (a) {
        final action = navigate;
        if (action == null) throw StateError('FocusFlow window not ready.');
        return action(_choice(a['page'], _pages));
      },
    ),
    FocusFlowMcpTool(
      name: 'show_calendar',
      description: 'Display a Windows calendar view on the specified local date. Legacy day opens agenda.',
      inputSchema: _schema(
        {
          'view': _options(_views),
          'date': {
            'type': 'string',
            'description': 'Local calendar date YYYY-MM-DD',
          },
        },
        ['view', 'date'],
      ),
      idempotent: true,
      call: (a) {
        final action = showCalendar;
        if (action == null) throw StateError('FocusFlow window not ready.');
        final raw = a['date'];
        if (raw is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
          throw const FormatException('Use a local YYYY-MM-DD date.');
        }
        final date = DateTime.tryParse(raw);
        if (date == null ||
            date.year < 1900 ||
            date.year > 2200 ||
            !date.toIso8601String().startsWith(raw + 'T')) {
          throw const FormatException('Invalid calendar date (1900–2200).');
        }
        final name = _choice(a['view'], _views);
        final view = name == 'day'
            ? DesktopCalendarView.agenda
            : DesktopCalendarView.values.byName(name);
        return action((view: view, date: date));
      },
    ),
    FocusFlowMcpTool(
      name: 'set_mini_timer_window',
      description: 'Show or hide the built-in mini timer without stopping the timer or closing the main window.',
      inputSchema: _schema(
        {
          'visible': {'type': 'boolean'},
        },
        ['visible'],
      ),
      idempotent: true,
      call: (a) async {
        final action = setMini;
        final visible = a['visible'];
        if (visible is! bool)
          throw const FormatException('visible must be boolean.');
        if (action == null || !await action(visible))
          throw StateError('Mini timer window unavailable.');
        return {'visible': visible};
      },
    ),
    FocusFlowMcpTool(
      name: 'get_appearance',
      description:
          'Read appearance and wording style, without accessing sync settings.',
      inputSchema: _schema({}),
      readOnly: true,
      call: (_) => _appearance(),
    ),
    FocusFlowMcpTool(
      name: 'set_appearance',
      description: 'Set theme mode, a palette preset or custom color, and/or app wording style.',
      inputSchema: _schema({
        'mode': _options(_modes),
        'preset': _options(_presets),
        'copyStyle': _options(_styles),
        'customColor': {
          'type': 'string',
          'description': 'Six-digit RGB hex, without #',
        },
      }),
      idempotent: true,
      call: (a) async {
        if (a.isEmpty ||
            (a.containsKey('preset') && a.containsKey('customColor'))) {
          throw const FormatException(
            'Provide appearance settings, with at most one color source.',
          );
        }
        final mode = !a.containsKey('mode')
            ? null
            : ThemeMode.values.byName(_choice(a['mode'], _modes));
        final preset = !a.containsKey('preset')
            ? null
            : ThemePreset.values.byName(_choice(a['preset'], _presets));
        final style = !a.containsKey('copyStyle')
            ? null
            : AppCopyStyle.values.byName(_choice(a['copyStyle'], _styles));
        final rgb = a['customColor'];
        if (a.containsKey('customColor') &&
            (rgb is! String || !RegExp(r'^[A-Fa-f0-9]{6}$').hasMatch(rgb))) {
          throw const FormatException('Provide six RGB hex digits.');
        }
        if (mode != null) theme.setMode(mode);
        if (preset != null) theme.setPreset(preset);
        if (rgb is String)
          theme.setCustomColor(Color(0xFF000000 | int.parse(rgb, radix: 16)));
        if (style != null && !await copy.setStyle(style))
          throw StateError('Style could not be saved.');
        return _appearance();
      },
    ),
  ];
}
