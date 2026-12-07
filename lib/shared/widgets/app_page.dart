import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_theme.dart';

/// 统一的页面滚动容器。
///
/// 负责安全区、左右留白，以及底部为悬浮导航栏预留的空间。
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
    final desktop = Theme.of(context).platform == TargetPlatform.windows;
    const desktopDefault = EdgeInsets.fromLTRB(
      R2DesktopMetrics.pagePadding,
      16,
      R2DesktopMetrics.pagePadding,
      R2DesktopMetrics.pagePadding,
    );
    final EdgeInsets basePadding =
        (desktop && padding == AppDimens.pageInsets ? desktopDefault : padding)
            .resolve(Directionality.of(context));
    // 额外加上系统手势条高度，保证内容不会被悬浮导航栏遮挡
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
