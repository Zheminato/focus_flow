import 'package:material_ui/material_ui.dart';

/// 统一的操作反馈（SnackBar）。
///
/// 全应用共用一处，保证提示的位置、时长、动效一致。
void showAppToast(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final bool hasAction = actionLabel != null;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // Flutter 3.27 起，带 action 的 SnackBar 默认 persist: true，
        // 也就是「等用户处理，永不超时」。撤销条会一直挂在底部挡内容，
        // 真机上点了几次页面它还赖着不走，所以这里显式关掉。
        persist: false,
        // 带撤销的多留两秒，不然手还没伸过去就没了。
        duration: Duration(seconds: hasAction ? 4 : 2),
        action: actionLabel == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}
