import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_motion.dart';
import '../../app/theme/app_palette.dart';

/// 应用内的轻量提示：计时结束 / 计划提醒。
///
/// 为什么需要它：应用在前台时，通知栏提示容易被忽略，
/// 而这两类事件恰恰最不能错过。于是前台走应用内提示，
/// 后台走主动震动 + 通知栏基本通知——**同一事件只会出现一处**，不重复打扰。
class InAppNotice {
  const InAppNotice({
    required this.title,
    required this.body,
    required this.kind,
    this.planId,
    required this.createdAt,
  });

  final String title;
  final String body;
  final NoticeKind kind;

  /// 计划提醒带上计划 id，点击可以跳到计划页
  final String? planId;

  final DateTime createdAt;
}

enum NoticeKind {
  /// 计时结束（倒计时 / 番茄钟阶段）
  timerEnd,

  /// 计划提醒
  planReminder,
}

/// 提示的单一入口：原生事件、Dart 自身的事件都往这里投。
class NoticeCenter extends ChangeNotifier {
  InAppNotice? _current;

  InAppNotice? get current => _current;

  void show(InAppNotice notice) {
    _current = notice;
    notifyListeners();
  }

  void dismiss() {
    if (_current == null) {
      return;
    }
    _current = null;
    notifyListeners();
  }
}

/// 把提示画在页面顶部，几秒后自动收起。
class InAppNoticeHost extends StatelessWidget {
  const InAppNoticeHost({
    super.key,
    required this.center,
    required this.child,
    this.onTap,
    this.duration = const Duration(seconds: 5),
  });

  final NoticeCenter center;
  final Widget child;
  final void Function(InAppNotice notice)? onTap;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: _BannerSlot(
              center: center,
              duration: duration,
              onTap: onTap,
            ),
          ),
        ),
      ],
    );
  }
}

class _BannerSlot extends StatefulWidget {
  const _BannerSlot({
    required this.center,
    required this.duration,
    this.onTap,
  });

  final NoticeCenter center;
  final Duration duration;
  final void Function(InAppNotice notice)? onTap;

  @override
  State<_BannerSlot> createState() => _BannerSlotState();
}

class _BannerSlotState extends State<_BannerSlot> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.center.addListener(_onChanged);
    if (widget.center.current != null) {
      _restartTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.center.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    if (widget.center.current == null) {
      return;
    }
    _timer = Timer(widget.duration, () {
      if (mounted) {
        widget.center.dismiss();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final InAppNotice? notice = widget.center.current;
    return AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.base),
      transitionBuilder: (Widget child, Animation<double> animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.25),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: notice == null
          ? const SizedBox.shrink(key: ValueKey<String>('empty'))
          : Padding(
              key: ValueKey<String>('${notice.createdAt.microsecondsSinceEpoch}'),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: _BannerCard(
                notice: notice,
                onTap: () {
                  widget.onTap?.call(notice);
                  widget.center.dismiss();
                },
                onClose: widget.center.dismiss,
              ),
            ),
    );
  }
}

class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.notice,
    required this.onTap,
    required this.onClose,
  });

  final InAppNotice notice;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool timer = notice.kind == NoticeKind.timerEnd;

    return Material(
      color: scheme.surface,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  timer ? Icons.timer_outlined : Icons.event_available_outlined,
                  size: 18,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      notice.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      notice.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                tooltip: '关闭',
                icon: Icon(Icons.close_rounded, color: palette.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
