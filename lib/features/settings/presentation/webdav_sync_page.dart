import 'package:material_ui/material_ui.dart';

import '../../../app/copy/app_copy.dart';
import '../../../app/copy/copy_provider.dart';
import '../../../app/state/app_scope.dart';
import '../../../app/state/app_state.dart';
import '../../../app/state/appearance_backup.dart';
import '../../../app/state/theme_controller.dart';
import '../../../app/theme/app_palette.dart';
import '../../../app/theme/app_theme.dart';
import '../../../data/backup/backup_format.dart';
import '../../../data/sync/http_webdav_transport.dart';
import '../../../data/sync/sync_change_log.dart';
import '../../../data/sync/sync_store.dart';
import '../../../data/sync/webdav_config.dart';
import '../../../data/sync/webdav_sync_service.dart';
import '../../../data/sync/webdav_transport.dart';
import '../../../shared/utils/date_labels.dart';
import '../../../shared/utils/feedback.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/round_back_button.dart';
import 'sync_conflicts_page.dart';
import 'webdav_help_sheet.dart';

/// WebDAV 同步页。
///
/// 页面按「现在什么状态 → 怎么连 → 怎么同步 → 远端有什么」从上往下排，
/// 用户第一次进来从第一张卡往下填就能配完，不需要先理解同步模型。
///
/// 这里只负责界面与交互：真正的同步合并在 [WebDavSyncService] 里，
/// 页面不碰 SQLite，也不自己维护第二份计时或版本逻辑。
class WebDavSyncPage extends StatefulWidget {
  const WebDavSyncPage({super.key});

  @override
  State<WebDavSyncPage> createState() => _WebDavSyncPageState();
}

class _WebDavSyncPageState extends State<WebDavSyncPage> {
  final _formKey = GlobalKey<FormState>();
  late final WebDavConfigStore _configStore;
  late final WebDavSyncService _service;
  final _server = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _directory = TextEditingController();
  final _deviceName = TextEditingController();
  final _passwordFocus = FocusNode();

  WebDavConfig? _config;
  bool _allowHttp = false;
  bool _autoSync = false;
  bool _syncAppearance = false;
  bool _loading = true;
  bool _busy = false;
  bool _remoteLoading = false;
  bool _passwordSaved = false;
  List<WebDavEntry> _remote = <WebDavEntry>[];

  bool _initialized = false;

  /// `AppScope.of(context)` 不能在 `initState` 里调用（此时还没完成挂载，
  /// 读 InheritedWidget 会直接抛断言），所以初始化挪到依赖解析之后做一次。
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) {
      return;
    }
    _initialized = true;
    _configStore = WebDavConfigStore();
    _service = WebDavSyncService(
      state: AppScope.of(context),
      configStore: _configStore,
      transportFactory: createHttpWebDavTransport,
      captureAppearance: AppearanceBackup.capture,
      applyAppearance: (Map<String, Object?> preferences) =>
          AppearanceBackup.apply(preferences),
    );
    _load();
  }

  Future<void> _load() async {
    final WebDavConfig config = await _configStore.load();
    final String? savedPassword = await _configStore.password();
    await _service.initialize();
    if (!mounted) {
      return;
    }
    _server.text = config.serverUrl;
    _username.text = config.username;
    _directory.text = config.directory;
    _deviceName.text = config.deviceName;
    _allowHttp = config.allowInsecureHttp;
    _autoSync = config.autoSync;
    _syncAppearance = config.syncAppearance;
    // 不回显密码：只在用户重新输入时更新安全存储。
    _password.text = savedPassword ?? '';
    _passwordSaved = (savedPassword ?? '').isNotEmpty;
    setState(() {
      _config = config;
      _loading = false;
    });
    if (config.isConfigured) {
      await _refreshRemote();
    }
  }

  WebDavConfig _editedConfig() {
    final WebDavConfig base = _config!;
    return base.copyWith(
      serverUrl: _server.text.trim(),
      username: _username.text.trim(),
      directory: _directory.text.trim().isEmpty
          ? 'FocusFlow'
          : _directory.text.trim(),
      deviceName: _deviceName.text.trim().isEmpty
          ? '我的设备'
          : _deviceName.text.trim(),
      allowInsecureHttp: _allowHttp,
      autoSync: _autoSync,
      syncAppearance: _syncAppearance,
    );
  }

  Future<void> _save({bool test = false}) async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _busy = true);
    final WebDavConfig config = _editedConfig();
    final bool passwordSaved =
        _password.text.isEmpty ||
        await _configStore.savePassword(_password.text);
    if (!passwordSaved) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, CopyScope.of(context).errorStorageUnavailable);
      }
      return;
    }
    await _configStore.save(config);
    SyncChangeLog.deviceId = config.deviceId;
    if (!mounted) {
      return;
    }
    _passwordSaved = _passwordSaved || _password.text.isNotEmpty;
    setState(() => _config = config);
    try {
      if (test) {
        await _service.testConnection();
      }
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      // 保存和测试是两件事：只保存时不能说「连接成功」。
      showAppToast(
        context,
        test
            ? CopyScope.of(context).syncTestSuccess
            : CopyScope.of(context).syncSaved,
      );
      if (config.isConfigured) {
        await _refreshRemote();
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, _errorText(error));
    }
  }

  String _failureText(String code) {
    final AppCopy copy = CopyScope.of(context);
    return switch (code) {
      'auth' => copy.syncErrorAuth,
      'notFound' => copy.syncErrorNotFound,
      'network' => copy.syncErrorNetwork,
      'invalid' => copy.syncErrorInvalid,
      'notConfigured' => copy.settingsSyncNotConfigured,
      _ => copy.syncErrorGeneric,
    };
  }

  String _errorText(Object error) {
    final AppCopy copy = CopyScope.of(context);
    final String text = error.toString().toLowerCase();
    if (text.contains('401') || text.contains('unauthor')) {
      return copy.syncErrorAuth;
    }
    if (text.contains('404') || text.contains('notfound')) {
      return copy.syncErrorNotFound;
    }
    if (text.contains('socket') || text.contains('connection')) {
      return copy.syncErrorNetwork;
    }
    if (text.contains('formatexception') || text.contains('backupexception')) {
      return copy.syncErrorInvalid;
    }
    return copy.syncErrorGeneric;
  }

  Future<void> _refreshRemote() async {
    if (_config?.isConfigured != true) {
      return;
    }
    setState(() => _remoteLoading = true);
    try {
      final List<WebDavEntry> items = await _service.remoteBackups();
      if (!mounted) {
        return;
      }
      setState(() {
        _remote = items;
        _remoteLoading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _remoteLoading = false);
      showAppToast(context, _errorText(error));
    }
  }

  Future<void> _sync({bool allowFirstMerge = false}) async {
    setState(() => _busy = true);
    try {
      final SyncSummary summary = await _service.sync(
        allowFirstMerge: allowFirstMerge,
      );
      if (!mounted) {
        return;
      }
      final CopyController copyController = CopyScope.controllerOf(context);
      final ThemeController themeController = ThemeScope.of(context);
      await copyController.load();
      await themeController.load();
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(
        context,
        CopyScope.of(context).syncSummary(
          summary.added,
          summary.updated,
          summary.deleted,
          summary.conflicts,
        ),
      );
      await _refreshRemote();
    } on FirstSyncRequired catch (request) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      final bool? choice = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) {
          final AppCopy copy = CopyScope.of(context);
          return AlertDialog(
            title: Text(copy.firstSyncRemoteTitle),
            content: Text(
              '${copy.firstSyncRemoteBody}\n\n${copy.remoteDevice}：${request.remoteDevices.join('、')}',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(copy.firstSyncUploadFirst),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(copy.firstSyncMerge),
              ),
            ],
          );
        },
      );
      if (choice == true) {
        await _sync(allowFirstMerge: true);
      }
      if (choice == false) {
        await _uploadFirst();
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, _errorText(error));
    }
  }

  Future<void> _uploadFirst() async {
    setState(() => _busy = true);
    try {
      await _service.uploadCurrentData();
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, CopyScope.of(context).syncStatusSuccess);
      await _refreshRemote();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, _errorText(error));
    }
  }

  Future<void> _uploadBackup() async {
    setState(() => _busy = true);
    try {
      await _service.uploadRemoteBackup(
        preferences: _syncAppearance
            ? await AppearanceBackup.captureManualBackup(
                liveFocusGoalMinutes: AppScope.of(context).focusGoalMinutes,
              )
            : const <String, Object?>{},
      );
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, CopyScope.of(context).syncStatusSuccess);
      await _refreshRemote();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, _errorText(error));
    }
  }

  Future<void> _restore(WebDavEntry entry) async {
    final AppCopy copy = CopyScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(copy.remoteRestore),
        content: Text('${_entryLabel(entry)}\n\n${copy.dataImportWarning}'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.remoteRestore),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final AppState state = AppScope.of(context);
    final CopyController copyController = CopyScope.controllerOf(context);
    final ThemeController themeController = ThemeScope.of(context);
    var committed = false;
    setState(() => _busy = true);
    try {
      final BackupDocument document = await _service.downloadRemoteBackup(
        entry,
      );
      await state.importBackup(document);
      committed = true;
      await AppearanceBackup.finishRestore(document.preferences);
      await state.loadFocusGoal();
      await copyController.load();
      await themeController.load();
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, copy.dataImportDone);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(
        context,
        committed || error is BackupRestoreCommittedException
            ? copy.backupCommittedRefreshFailed
            : _errorText(error),
      );
    }
  }

  Future<void> _deleteRemote(WebDavEntry entry) async {
    final AppCopy copy = CopyScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        content: Text('${_entryLabel(entry)}\n\n${copy.remoteDeleteConfirm}'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.remoteDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _service.deleteRemoteBackup(entry);
      await _refreshRemote();
      if (mounted) {
        setState(() => _busy = false);
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      showAppToast(context, _errorText(error));
    }
  }

  Future<void> _reset() async {
    final AppCopy copy = CopyScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(copy.syncResetConfig),
        content: Text(copy.syncResetConfirm),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.syncResetConfig),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    await _service.resetConfig();
    // 地址、账号、密码一起清掉，只保留设备 ID 与设备名称：
    // 设备 ID 是远端目录名，换掉会让这台设备之前的快照变成「别人」的。
    final WebDavConfig cleared = await _configStore.clearCredentials();
    if (!mounted) {
      return;
    }
    _server.text = '';
    _username.text = '';
    _password.text = '';
    _directory.text = cleared.directory;
    _passwordSaved = false;
    setState(() {
      _config = cleared;
      _remote = <WebDavEntry>[];
      _allowHttp = cleared.allowInsecureHttp;
      _autoSync = cleared.autoSync;
      _syncAppearance = cleared.syncAppearance;
      _busy = false;
    });
  }

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _directory.dispose();
    _deviceName.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final bool configured = _config?.isConfigured ?? false;

    return Scaffold(
      body: AppPage(
        children: <Widget>[
          const Align(
            alignment: Alignment.centerLeft,
            child: RoundBackButton(),
          ),
          const SizedBox(height: 16),
          PageHeader(
            title: copy.syncConfigTitle,
            subtitle: copy.settingsSyncNote,
            trailing: IconButton(
              tooltip: copy.syncHelpTooltip,
              onPressed: () => showWebDavHelp(context),
              icon: const Icon(Icons.help_outline_rounded),
            ),
          ),
          const SizedBox(height: 18),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...<Widget>[
            _statusCard(copy, configured: configured),
            const SizedBox(height: 14),
            _configCard(copy),
            const SizedBox(height: 14),
            _optionsCard(copy, configured: configured),
            const SizedBox(height: 14),
            _remoteCard(copy, configured: configured),
            const SizedBox(height: 22),
            Center(
              child: TextButton(
                onPressed: _busy ? null : _reset,
                style: TextButton.styleFrom(
                  foregroundColor: AppPalette.of(context).textTertiary,
                ),
                child: Text(copy.syncResetConfig),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 状态卡
  // ---------------------------------------------------------------------------

  Widget _statusCard(AppCopy copy, {required bool configured}) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final SyncRunState run = _service.runState;
    final bool failed = run == SyncRunState.failed;

    final (String label, Color color) = !configured
        ? (copy.settingsSyncNotConfigured, palette.textTertiary)
        : (_service.isRunning
              ? (copy.syncStatusRunning, scheme.primary)
              : failed
              ? (copy.syncStatusFailed, scheme.error)
              : _service.lastSync == null
              ? (copy.syncStatusIdle, palette.textTertiary)
              : (copy.syncStatusSuccess, scheme.primary));

    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  // 卡片标题用设备名：页面标题已经是「WebDAV 同步」，
                  // 这里再写一遍同样的字只会让人一眼扫过去什么都没多知道。
                  _statusDeviceName(copy),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // 没配置时没有服务器可写，硬填一句「未配置」会和右上角徽章、
          // 下面的「最近同步」重复三遍，这里干脆不显示这一行。
          if (configured) ...<Widget>[
            Text(
              _serverSummary(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            _lastSyncLine(copy),
            style: textTheme.bodySmall?.copyWith(color: palette.textTertiary),
          ),
          if (failed && _service.failure != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '${copy.syncFailure}：${_failureText(_service.failure!)}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.error,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              FilledButton(
                onPressed: !configured || _busy ? null : _sync,
                child: Text(copy.syncNow),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SyncConflictsPage(),
                  ),
                ),
                child: Text(copy.conflictsTitle),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusDeviceName(AppCopy copy) {
    final String name = (_config?.deviceName ?? _deviceName.text).trim();
    return name.isEmpty ? copy.syncConfigTitle : name;
  }

  String _serverSummary() {
    final String raw = _config?.serverUrl ?? '';
    final Uri? uri = Uri.tryParse(raw);
    final String host = uri?.host ?? raw;
    final String directory = _config?.directory ?? '';
    return directory.isEmpty ? host : '$host · $directory';
  }

  String _lastSyncLine(AppCopy copy) {
    final DateTime? last = _service.lastSync;
    if (last == null) {
      return '${copy.syncLastSync}：${copy.syncNever}';
    }
    return '${copy.syncLastSync}：${DateLabels.relativeTime(last, DateTime.now())}';
  }

  // ---------------------------------------------------------------------------
  // 连接配置
  // ---------------------------------------------------------------------------

  Widget _configCard(AppCopy copy) {
    final AppPalette palette = AppPalette.of(context);
    return _card(
      title: copy.syncConnectionTitle,
      trailing: TextButton(
        onPressed: () => showWebDavHelp(context),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 28),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        child: Text(copy.webdavHelp.entryLabel),
      ),
      children: <Widget>[
        Form(
          key: _formKey,
          child: Column(
            children: <Widget>[
              _field(
                _server,
                copy.syncServerLabel,
                hint: 'https://example.com/dav',
                keyboard: TextInputType.url,
                validator: (String? value) =>
                    value == null || value.trim().isEmpty
                    ? copy.syncErrorNetwork
                    : null,
              ),
              _field(_username, copy.syncUsernameLabel),
              _field(
                _password,
                copy.syncPasswordLabel,
                obscure: true,
                hint: _passwordSaved ? '已保存，需要更换时重新输入' : null,
              ),
              const SizedBox(height: 4),
              Text(
                copy.syncPasswordHint,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: palette.textTertiary,
                ),
              ),
              const SizedBox(height: 16),
              _field(_directory, copy.syncDirectoryLabel, hint: 'FocusFlow'),
              _field(_deviceName, copy.syncDeviceNameLabel, hint: '我的设备'),
            ],
          ),
        ),
        const SizedBox(height: 2),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(copy.syncAllowHttp),
          subtitle: _allowHttp
              ? Text(
                  copy.syncAllowHttpWarning,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                )
              : null,
          value: _allowHttp,
          onChanged: (bool value) => setState(() => _allowHttp = value),
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            OutlinedButton(
              onPressed: _busy ? null : () => _save(test: true),
              child: Text(copy.syncTest),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _busy ? null : () => _save(),
              child: Text(copy.syncSave),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 同步方式
  // ---------------------------------------------------------------------------

  Widget _optionsCard(AppCopy copy, {required bool configured}) {
    final AppPalette palette = AppPalette.of(context);
    final TextStyle hintStyle = TextStyle(
      fontSize: 11.5,
      height: 1.5,
      color: palette.textTertiary,
    );

    return _card(
      title: copy.syncOptionsTitle,
      children: <Widget>[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(copy.syncAutoSync),
          subtitle: Text(copy.syncAutoSyncNote, style: hintStyle),
          value: _autoSync,
          onChanged: !configured
              ? null
              : (bool value) {
                  setState(() => _autoSync = value);
                  _save();
                },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(copy.syncAppearance),
          value: _syncAppearance,
          onChanged: !configured
              ? null
              : (bool value) {
                  setState(() => _syncAppearance = value);
                  _save();
                },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 远端备份
  // ---------------------------------------------------------------------------

  Widget _remoteCard(AppCopy copy, {required bool configured}) {
    final AppPalette palette = AppPalette.of(context);
    return _card(
      title: copy.remoteTitle,
      children: <Widget>[
        Row(
          children: <Widget>[
            FilledButton.tonal(
              onPressed: !configured || _busy ? null : _uploadBackup,
              child: Text(copy.remoteUpload),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: !configured || _busy || _remoteLoading
                  ? null
                  : _refreshRemote,
              child: Text(copy.remoteRefresh),
            ),
            const Spacer(),
            if (_remoteLoading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!configured)
          Text(
            copy.settingsSyncNotConfigured,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: palette.textTertiary,
            ),
          )
        else if (_remote.isEmpty)
          Text(
            copy.remoteEmpty,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: palette.textTertiary,
            ),
          )
        else
          for (final WebDavEntry entry in _remote)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _RemoteTile(
                entry: entry,
                busy: _busy,
                onRestore: () => _restore(entry),
                onDelete: () => _deleteRemote(entry),
              ),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 通用零件
  // ---------------------------------------------------------------------------

  Widget _card({
    required String title,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      showShadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
    String? hint,
    TextInputType? keyboard,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, hintText: hint),
      validator: validator,
    ),
  );

  /// 远端文件名太长，列表里只显示人能读的那部分。
  String _entryLabel(WebDavEntry entry) {
    final RegExpMatch? match = RegExp(
      r'^FocusFlow_Backup_(\d{4}-\d{2}-\d{2})_(\d{2})(\d{2})(\d{2})_(.+)\.focusflow\.json$',
    ).firstMatch(entry.name);
    if (match == null) {
      return entry.name;
    }
    final String device = match.group(5) ?? '';
    return '${match.group(1)} ${match.group(2)}:${match.group(3)} · $device';
  }
}

/// 远端备份列表里的单条记录。
class _RemoteTile extends StatelessWidget {
  const _RemoteTile({
    required this.entry,
    required this.busy,
    required this.onRestore,
    required this.onDelete,
  });

  final WebDavEntry entry;
  final bool busy;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String size = '${(entry.size / 1024).toStringAsFixed(1)} KiB';
    // WebDAV 的 getlastmodified 是 GMT，必须换成设备本地时区再显示，
    // 否则晚上八点上传的备份会写成「今天 10:01」。
    final String time = entry.modifiedAt == null
        ? ''
        : DateLabels.relativeTime(entry.modifiedAt!.toLocal(), DateTime.now());

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        borderRadius: BorderRadius.circular(AppDimens.smallRadius - 4),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.description_outlined,
            size: 17,
            color: palette.textTertiary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _title(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  time.isEmpty
                      ? '$size · ${copy.remoteDevice}'
                      : '$size · $time',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: palette.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            enabled: !busy,
            tooltip: '',
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: palette.textTertiary,
            ),
            onSelected: (String value) =>
                value == 'restore' ? onRestore() : onDelete(),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'restore',
                child: Text(copy.remoteRestore),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Text(copy.remoteDelete),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _title() {
    final RegExpMatch? match = RegExp(
      r'^FocusFlow_Backup_(\d{4}-\d{2}-\d{2})_(\d{2})(\d{2})(\d{2})_(.+)\.focusflow\.json$',
    ).firstMatch(entry.name);
    if (match == null) {
      return entry.name;
    }
    return '${match.group(1)} ${match.group(2)}:${match.group(3)}';
  }
}
