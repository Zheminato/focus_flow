import 'package:material_ui/material_ui.dart';

import '../../app/copy/app_copy.dart';
import '../../app/copy/copy_provider.dart';
import '../../app/state/app_state.dart';
import 'feedback.dart';

/// 勾选 / 取消勾选一条计划，并按当前表达风格给出反馈。
///
/// 首页、四象限页共用这一处，避免各写一套提示逻辑。
void togglePlanWithFeedback(
  BuildContext context,
  AppState state,
  String planId,
) {
  final bool? nowDone = state.togglePlan(planId);
  if (nowDone == null) {
    return;
  }
  final AppCopy copy = CopyScope.of(context);
  showAppToast(
    context,
    nowDone ? copy.taskDoneToast : copy.taskUndoneToast,
  );
}
