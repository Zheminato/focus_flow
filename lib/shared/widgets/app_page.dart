import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';

/// 统一的页面滚动容器。
///
/// 负责安全区与左右留白。底部为悬浮导航栏预留的空间由 MainShell 统一处理
/// （内容区整体内缩），页面自己不需要再关心。
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.children,
    this.padding = AppDimens.pageInsets,
    this.scrollController,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final EdgeInsets basePadding = padding.resolve(Directionality.of(context));
    // 额外加上系统手势条高度，保证内容不会被系统手势条遮挡
    final double bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: ListView(
        controller: scrollController,
        padding: basePadding.copyWith(bottom: basePadding.bottom + bottomInset),
        children: children,
      ),
    );
  }
}
