import 'package:material_ui/material_ui.dart';

/// 艾森豪威尔四象限。
///
/// 枚举的顺序同时决定了四宫格的展示顺序，
/// 与 [AppPalette.quadrantAccent]/[AppPalette.quadrantSurface] 的下标一一对应。
enum Quadrant {
  /// 重要且紧急：立刻处理
  urgentImportant(
    label: '重要且紧急',
    shortLabel: '重要紧急',
    hint: '马上做',
    icon: Icons.priority_high_rounded,
  ),

  /// 重要但不紧急：安排时间做
  importantNotUrgent(
    label: '重要但不紧急',
    shortLabel: '重要不紧急',
    hint: '计划做',
    icon: Icons.event_available_rounded,
  ),

  /// 紧急但不重要：尽快处理或委托
  urgentNotImportant(
    label: '紧急但不重要',
    shortLabel: '紧急不重要',
    hint: '尽快处理',
    icon: Icons.bolt_rounded,
  ),

  /// 不重要也不紧急：有空再说
  notUrgentNotImportant(
    label: '不重要且不紧急',
    shortLabel: '都不紧急',
    hint: '有空再做',
    icon: Icons.self_improvement_rounded,
  ),

  /// Not part of the four colored groups; can be filtered independently.
  unclassified(
    label: '未分类',
    shortLabel: '未分类',
    hint: '尚未选择象限',
    icon: Icons.remove_circle_outline_rounded,
  );

  const Quadrant({
    required this.label,
    required this.shortLabel,
    required this.hint,
    required this.icon,
  });

  /// 完整名称，用于四象限卡片标题
  final String label;

  /// 短名称，用于窄幅标签
  final String shortLabel;

  /// 处理建议
  final String hint;

  /// 象限图标
  final IconData icon;

  static const classified = [
    urgentImportant,
    importantNotUrgent,
    urgentNotImportant,
    notUrgentNotImportant,
  ];

  /// 该象限在色板中的下标；4 表示未分类的中性色。
  int get paletteIndex => index;
}
