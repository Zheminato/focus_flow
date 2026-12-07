import 'package:material_ui/material_ui.dart';

import '../../app/copy/app_copy.dart';
import '../../app/copy/copy_provider.dart';
import '../../app/theme/app_motion.dart';
import '../../app/theme/app_palette.dart';
import '../models/tag.dart';

/// 列表页顶部的搜索 / 标签筛选 / 排序 / 归档工具条。
///
/// 计划和计时项各有一套标签，但「怎么筛、怎么排」是同一件事，
/// 所以这里做成只认数据、不认实体的通用件：
/// 谁用谁把自己的标签、当前条件、回调递进来即可。
///
/// 筛选（标签 / 未打标签）与排序互相独立：换排序不影响筛选结果，
/// 换筛选也不重置排序。
class ListToolbar extends StatelessWidget {
  const ListToolbar({
    super.key,
    this.searchController,
    this.searchHint = '',
    required this.tags,
    required this.selectedTagIds,
    required this.untaggedOnly,
    required this.archivedView,
    required this.archivedCount,
    required this.ascending,
    required this.sortOptions,
    required this.selectedSort,
    this.onSearch,
    required this.onToggleTag,
    required this.onUntagged,
    required this.onClearTags,
    required this.onAscending,
    required this.onSort,
    required this.onArchived,
    this.onManageTags,
    this.archivedTooltip,
    this.onSearchTap,
  });

  /// 搜索框的控制器。传 null 表示这个页面的搜索框放在了别处
  /// （例如挪到页头、同步按钮左边），此时排序 / 归档图标并入标签行。
  final TextEditingController? searchController;

  /// 搜索框的占位文字：计划页搜计划，计时页搜计时项。
  /// 两个页面共用这个工具条，但「在搜什么」必须各说各的。
  final String searchHint;

  /// 当前这一套标签（计划标签或计时标签）
  final List<Tag> tags;

  final Set<String> selectedTagIds;
  final bool untaggedOnly;

  /// 当前是否在看归档列表
  final bool archivedView;

  /// 已归档条数：0 且不在归档视图时，归档入口不显示
  final int archivedCount;

  final bool ascending;

  /// 排序选项：下标 + 显示名
  final List<String> sortOptions;
  final int selectedSort;

  final ValueChanged<String>? onSearch;
  final ValueChanged<String> onToggleTag;
  final VoidCallback onUntagged;
  final VoidCallback onClearTags;
  final VoidCallback onAscending;
  final ValueChanged<int> onSort;
  final VoidCallback onArchived;

  /// 为空时不显示「标签管理」入口
  final VoidCallback? onManageTags;

  /// 归档按钮的提示语：计划页说「已归档的计划」，计时页说「已归档的计时项」
  final String? archivedTooltip;

  /// 搜索按钮：标签行右侧的一个小圆钮，点开才展开成整条搜索栏。
  ///
  /// 搜索不常用，常驻一行会把列表整体往下推，所以只在标签边上留个入口。
  final VoidCallback? onSearchTap;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);

    final List<Widget> actions = <Widget>[
      if (onSearchTap != null)
        IconButton(
          tooltip: MaterialLocalizations.of(context).searchFieldLabel,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.search_rounded,
            size: 19,
            color: palette.textSecondary,
          ),
          onPressed: onSearchTap,
        ),
      PopupMenuButton<int>(
        tooltip: copy.tasksSortTitle,
        icon: Icon(Icons.sort_rounded, size: 18, color: palette.textSecondary),
        onSelected: onSort,
        itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
          for (int i = 0; i < sortOptions.length; i++)
            PopupMenuItem<int>(
              value: i,
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(sortOptions[i])),
                  if (selectedSort == i)
                    Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                ],
              ),
            ),
        ],
      ),
      IconButton(
        tooltip: ascending ? copy.tasksSortAscending : copy.tasksSortDescending,
        visualDensity: VisualDensity.compact,
        icon: Icon(
          ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
          size: 18,
          color: palette.textSecondary,
        ),
        onPressed: onAscending,
      ),
      if (archivedCount > 0 || archivedView)
        IconButton(
          tooltip: archivedTooltip ?? copy.tasksArchivedTitle,
          visualDensity: VisualDensity.compact,
          icon: Badge(
            isLabelVisible: archivedCount > 0,
            label: Text('$archivedCount'),
            child: Icon(
              archivedView
                  ? Icons.inventory_2_rounded
                  : Icons.inventory_2_outlined,
              size: 18,
              color: archivedView
                  ? Theme.of(context).colorScheme.primary
                  : palette.textSecondary,
            ),
          ),
          onPressed: onArchived,
        ),
    ];

    final List<Widget> chips = <Widget>[
      _FilterChip(
        label: copy.tasksFilterAll,
        selected: selectedTagIds.isEmpty && !untaggedOnly,
        onTap: onClearTags,
      ),
      _FilterChip(
        label: copy.tasksFilterUntagged,
        selected: untaggedOnly,
        onTap: onUntagged,
      ),
      for (final Tag tag in tags)
        _FilterChip(
          label: tag.name,
          color: tag.displayColor,
          selected: selectedTagIds.contains(tag.id),
          onTap: () => onToggleTag(tag.id),
        ),
      if (onManageTags != null)
        _FilterChip(
          label: copy.tagManageTitle,
          icon: Icons.sell_outlined,
          onTap: onManageTags!,
        ),
    ];

    // 搜索框在页头的页面（搜索框传 null）：排序 / 归档并到标签行右侧，
    // 整块工具条只剩一行。搜索框留在本页的，图标跟着搜索走一行。
    final bool ownSearch = searchController != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (ownSearch) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: searchController,
                  textInputAction: TextInputAction.search,
                  onChanged: onSearch,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: searchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: searchController!.text.isEmpty
                        ? null
                        : IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '',
                            icon: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: palette.textTertiary,
                            ),
                            onPressed: () {
                              searchController!.clear();
                              onSearch?.call('');
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ...actions,
            ],
          ),
          const SizedBox(height: 10),
          _FilterRow(chips: chips),
        ] else
          Row(
            children: <Widget>[
              Expanded(child: _FilterRow(chips: chips)),
              ...actions,
            ],
          ),
      ],
    );
  }
}

/// 标签筛选那一行。
///
/// 手机上标签一多就排不下，横向滑是最省地方的解法；平板上横向滑反而让
/// 一大半筛选条件藏在屏幕外，所以宽屏改成铺开成多行，全部一眼可见。
class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.chips});

  final List<Widget> chips;

  /// 到这个宽度就不再横滑
  static const double _wrapBreakpoint = 600;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth >= _wrapBreakpoint) {
          return Wrap(spacing: 6, runSpacing: 6, children: chips);
        }
        return SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chips.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(width: 6),
            itemBuilder: (BuildContext context, int index) => chips[index],
          ),
        );
      },
    );
  }
}

/// 筛选行里的小胶囊：有颜色时左侧带一个色点
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.color,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color accent = color ?? scheme.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.quick),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.16) : palette.cardSubtle,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.55)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 12, color: palette.textSecondary),
              const SizedBox(width: 4),
            ] else if (color != null) ...<Widget>[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? accent : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
