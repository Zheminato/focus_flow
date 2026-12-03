import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../data/sync/sync_store.dart';
import '../../../../shared/utils/feedback.dart';
import '../../application/sync_shortcut.dart';

/// 各页面工具栏上的同步按钮。
///
/// 三条规则来自设计：
/// - 没配置 WebDAV 时整颗按钮不出现（而不是灰掉，灰按钮只会让人反复点）；
/// - 配置了就一直显示，离线也显示——那时点下去得到的是一条失败提示，
///   比「按钮凭空消失」更容易理解；
/// - 点一下就跑一次同步，结果用轻提示反馈，不弹框、不阻塞当前页面。
class SyncQuickButton extends StatelessWidget {
  const SyncQuickButton({super.key});

  @override
  Widget build(BuildContext context) {
    final SyncShortcut? shortcut = SyncScope.maybeOf(context);
    if (shortcut == null || !shortcut.configured) {
      return const SizedBox.shrink();
    }
    final AppPalette palette = AppPalette.of(context);

    return ListenableBuilder(
      listenable: shortcut,
      builder: (BuildContext context, Widget? child) {
        if (shortcut.running) {
          return const SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              ),
            ),
          );
        }
        return IconButton(
          tooltip: CopyScope.of(context).syncNow,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.sync_rounded,
            size: 19,
            color: palette.textSecondary,
          ),
          onPressed: () => _run(context, shortcut),
        );
      },
    );
  }

  Future<void> _run(BuildContext context, SyncShortcut shortcut) async {
    final AppCopy copy = CopyScope.of(context);
    await shortcut.run();
    if (!context.mounted) {
      return;
    }
    if (shortcut.status == SyncShortcutStatus.needsDecision) {
      showAppToast(context, copy.syncFirstSyncHint);
      return;
    }
    if (shortcut.status == SyncShortcutStatus.failed) {
      showAppToast(context, _failureText(copy, shortcut.failure));
      return;
    }
    final SyncSummary? summary = shortcut.lastSummary;
    if (summary == null) {
      showAppToast(context, copy.syncStatusSuccess);
      return;
    }
    showAppToast(
      context,
      copy.syncSummary(
        summary.added,
        summary.updated,
        summary.deleted,
        summary.conflicts,
      ),
    );
  }

  static String _failureText(AppCopy copy, String? code) {
    return switch (code) {
      'auth' => copy.syncErrorAuth,
      'notFound' => copy.syncErrorNotFound,
      'network' => copy.syncErrorNetwork,
      'invalid' => copy.syncErrorInvalid,
      _ => copy.syncErrorGeneric,
    };
  }
}

/// 页面头部右上角的「同步 + 其它动作」容器：同步按钮没配置时会自动缩掉，
/// 不会在标题右边留一块空白。
class PageActions extends StatelessWidget {
  const PageActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[const SyncQuickButton(), ...children],
    );
  }
}
