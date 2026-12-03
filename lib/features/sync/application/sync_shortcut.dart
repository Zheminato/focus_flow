import 'package:material_ui/material_ui.dart';

import '../../../data/sync/sync_store.dart';
import '../../../data/sync/webdav_config.dart';
import '../../../data/sync/webdav_sync_service.dart';

/// 同步快捷入口的状态。
enum SyncShortcutStatus {
  idle,
  running,
  success,
  failed,

  /// 首次同步：远端已经有别的设备的备份，得由用户决定「合并」还是「先上传」。
  /// 这不是失败，快捷入口没有决策位置，只能把用户引到设置页。
  needsDecision,
}

/// 各页面工具栏上的「立即同步」共用一份状态。
///
/// 设计要求是「复用现有同步流程，不重写」：这里只做三件事——
/// 1. 记住是否已经配置过 WebDAV（没配置时按钮直接不出现）；
/// 2. 并发去重：连点几下、或者几个页面同时触发，只跑一次同步；
/// 3. 把加载 / 成功 / 失败的结果留给按钮去做反馈。
///
/// 真正的合并逻辑仍然在 [WebDavSyncService.sync] 里，一行都没改。
class SyncShortcut extends ChangeNotifier {
  SyncShortcut(this._configStore, this._service);

  final WebDavConfigStore _configStore;

  /// 为空表示这次运行没有接同步服务（例如测试或纯本地模式）
  final WebDavSyncService? _service;

  bool _configured = false;
  SyncShortcutStatus _status = SyncShortcutStatus.idle;
  SyncSummary? _lastSummary;
  String? _failure;
  Future<void>? _inFlight;

  /// 是否已经配置好 WebDAV；false 时所有入口都不显示
  bool get configured => _configured;

  bool get running => _status == SyncShortcutStatus.running;

  SyncShortcutStatus get status => _status;

  SyncSummary? get lastSummary => _lastSummary;

  /// 失败原因码（与设置页同一套：auth / notFound / network / invalid / generic）
  String? get failure => _failure;

  /// 读取一次配置。失败当作「没配置」处理：入口消失比弹一堆错误更安静。
  Future<void> load() async {
    bool configured = false;
    try {
      final WebDavConfig config = await _configStore.load();
      configured = config.isConfigured;
    } catch (_) {
      configured = false;
    }
    if (configured == _configured) {
      return;
    }
    _configured = configured;
    notifyListeners();
  }

  /// 立刻同步一次。正在同步时直接复用同一个 Future，不会叠第二次。
  Future<void> run() {
    final Future<void>? inFlight = _inFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final WebDavSyncService? service = _service;
    if (service == null || !_configured) {
      return Future<void>.value();
    }
    final Future<void> task = _run(service);
    _inFlight = task;
    return task;
  }

  Future<void> _run(WebDavSyncService service) async {
    _status = SyncShortcutStatus.running;
    _failure = null;
    notifyListeners();
    try {
      _lastSummary = await service.sync();
      _status = SyncShortcutStatus.success;
    } on FirstSyncRequired {
      // 首次同步要用户拍板合并方式。报「操作失败」会把一个需要选择的状态
      // 说成一个故障，用户只会反复重试。
      _status = SyncShortcutStatus.needsDecision;
    } catch (_) {
      _status = SyncShortcutStatus.failed;
      _failure = service.failure ?? 'generic';
    } finally {
      _inFlight = null;
      notifyListeners();
    }
  }
}

/// 把 [SyncShortcut] 传给整棵树
class SyncScope extends InheritedNotifier<SyncShortcut> {
  const SyncScope({
    super.key,
    required SyncShortcut shortcut,
    required super.child,
  }) : super(notifier: shortcut);

  /// 没有同步能力时返回 null：调用方据此决定不显示同步按钮
  static SyncShortcut? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SyncScope>()?.notifier;
  }
}
