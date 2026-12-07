import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/copy/app_copy.dart';
import '../../../../app/r2_preview_profile.dart';
import '../../../../app/copy/copy_provider.dart';
import '../../../../app/state/app_scope.dart';
import '../../../../app/state/app_state.dart';
import '../../../../app/state/appearance_backup.dart';
import '../../../../app/state/manual_backup.dart';
import '../../../../app/state/theme_controller.dart';
import '../../../../app/theme/app_palette.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../data/backup/backup_format.dart';
import '../../../../data/backup/backup_file_writer.dart';
import '../../../../data/sync/webdav_config.dart';
import '../../../../data/sync/webdav_sync_service.dart';
import '../../../../shared/utils/date_labels.dart';
import '../../../../shared/utils/feedback.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/page_header.dart';
import '../webdav_sync_page.dart';

/// 设置页的「数据与同步」区块。
///
/// 一个区块装三件事，按「会不会动到别人」排序：
/// 1. 云端同步（WebDAV）—— 数据会离开本机，但由用户自己配置服务器；
/// 2. 本地备份 —— 导出 / 导入 JSON，文件在用户手里，不经过网络；
/// 3. 删除当前数据 —— 只清本机业务数据，不碰 WebDAV 配置，也不动远端备份。
///
/// 三件事都只碰业务数据，不动外观偏好、不动表结构、不重建数据库。
/// 危险动作（删除、导入）都要二次确认，并且把「删什么 / 换什么」说清楚。
class DataSyncSection extends StatefulWidget {
  const DataSyncSection({
    super.key,
    required this.activeTimerSnapshot,
    this.onTimerRestored,
  });

  /// 导出时把当前活动计时冻成暂停态一起带走（没有就返回 null）
  final Map<String, Object?>? Function() activeTimerSnapshot;

  /// 导入 / 清除之后把计时器切到备份里的状态（null 表示恢复成空闲）
  final void Function(Map<String, Object?>? snapshot)? onTimerRestored;

  @override
  State<DataSyncSection> createState() => _DataSyncSectionState();
}

class _DataSyncSectionState extends State<DataSyncSection> {
  /// 同一时间只允许一个数据操作，避免连点两次导出 / 导入
  bool _busy = false;

  final WebDavConfigStore _configStore = WebDavConfigStore();
  bool _statusLoading = true;
  WebDavConfig? _config;
  DateTime? _lastSync;

  @override
  void initState() {
    super.initState();
    _loadSyncStatus();
  }

  /// 只读配置与上次同步时间，不发网络请求：设置页不应该因为没网而变慢。
  Future<void> _loadSyncStatus() async {
    try {
      final wireVersion =
          context
              .getInheritedWidgetOfExactType<AppScope>()
              ?.notifier
              ?.syncWireVersion ??
          1;
      final WebDavConfig config = await _configStore.load();
      final DateTime? last = config.isConfigured
          ? await WebDavSyncService.readLastSync(
              config,
              wireVersion: wireVersion,
            )
          : null;
      if (!mounted) {
        return;
      }
      setState(() {
        _config = config;
        _lastSync = last;
        _statusLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _statusLoading = false);
      }
    }
  }

  Future<void> _openSync() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const WebDavSyncPage(),
      ),
    );
    // 从同步页回来时状态可能变了，重新读一遍
    if (mounted) {
      await _loadSyncStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppState state = AppScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool enabled = state.canManageData && !_busy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(title: copy.settingsSyncSection),
        const SizedBox(height: 6),
        Text(
          copy.settingsSyncNote,
          style: textTheme.bodySmall?.copyWith(
            color: palette.textTertiary,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: EdgeInsets.zero,
          showShadow: false,
          child: _SyncRow(
            status: _syncStatusText(copy),
            configured: _config?.isConfigured ?? false,
            loading: _statusLoading,
            onTap: _openSync,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          copy.settingsLocalBackupTitle,
          style: textTheme.labelMedium?.copyWith(
            color: palette.textTertiary,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 8),
        AppCard(
          padding: EdgeInsets.zero,
          showShadow: false,
          child: Column(
            children: <Widget>[
              _DataRow(
                icon: Icons.ios_share_rounded,
                title: copy.dataExport,
                subtitle: copy.dataExportSubtitle,
                enabled: enabled,
                onTap: _export,
              ),
              Divider(height: 1, thickness: 1, color: palette.border),
              _DataRow(
                icon: Icons.unarchive_outlined,
                title: copy.dataImport,
                subtitle: copy.dataImportSubtitle,
                enabled: enabled,
                onTap: _import,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: EdgeInsets.zero,
          showShadow: false,
          child: _DataRow(
            icon: Icons.delete_forever_outlined,
            title: copy.dataDelete,
            subtitle: copy.dataDeleteSubtitle,
            enabled: enabled,
            danger: true,
            onTap: _confirmDelete,
          ),
        ),
        if (!state.canManageData) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            copy.dataUnavailable,
            style: textTheme.bodySmall?.copyWith(color: palette.textTertiary),
          ),
        ],
      ],
    );
  }

  /// 云端同步这一行的右侧说明：未配置 → 还没同步过 → 上次同步时间。
  String _syncStatusText(AppCopy copy) {
    if (_statusLoading) {
      return '';
    }
    if (!(_config?.isConfigured ?? false)) {
      return copy.settingsSyncNotConfigured;
    }
    if (_lastSync == null) {
      return copy.syncNever;
    }
    return '${copy.syncLastSync}：${DateLabels.relativeTime(_lastSync!, DateTime.now())}';
  }

  // ---------------------------------------------------------------------------
  // 导出
  // ---------------------------------------------------------------------------

  Future<void> _export() async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    setState(() => _busy = true);
    try {
      final payload = await ManualBackup.prepare(
        state,
        activeTimer: widget.activeTimerSnapshot(),
      );
      final fileName = payload.name;
      final bytes = payload.bytes;
      final Uri? saved = hasWindowsR2
          ? await const BackupFileWriter().exportWindows(fileName, bytes)
          : await FilePicker.saveFile(
              fileName: fileName,
              bytes: bytes,
              mimeType: 'application/json',
              dialogTitle: copy.dataExport,
            );
      if (!mounted) {
        return;
      }
      if (saved == null) {
        showAppToast(context, copy.dataExportCanceled);
        return;
      }
      showAppToast(
        context,
        copy.dataExportSaved(
          hasWindowsR2 && saved.pathSegments.isNotEmpty
              ? saved.pathSegments.last
              : fileName,
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppToast(context, copy.errorBackupExportFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 导入
  // ---------------------------------------------------------------------------

  Future<void> _import() async {
    final AppCopy copy = CopyScope.of(context);
    setState(() => _busy = true);
    try {
      final List<PlatformFile> picked = await FilePicker.pickFiles(
        dialogTitle: copy.dataImport,
        type: FileType.any,
      );
      if (picked.isEmpty || !mounted) {
        return;
      }
      final state = AppScope.of(context);
      final ({BackupDocument document, bool checksumVerified}) checked;
      try {
        checked = await ManualBackup.read(
          picked.first.readAsByteStream(),
          allowR2: state.r2BackupAvailable,
        );
      } on BackupException catch (error) {
        if (mounted) {
          showAppToast(context, _messageFor(copy, error.problem));
        }
        return;
      }
      if (!mounted) {
        return;
      }
      final localCounts = await state.dataCounts();
      if (!mounted) return;
      final bool? confirmed = await _confirmImport(
        checked.document,
        localCounts: localCounts,
        checksumVerified: checked.checksumVerified,
      );
      if (!mounted) {
        return;
      }
      if (confirmed != true) {
        showAppToast(context, copy.dataImportCanceled);
        return;
      }
      await _apply(checked.document);
    } catch (_) {
      if (mounted) {
        showAppToast(context, copy.errorBackupReadFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String _messageFor(AppCopy copy, BackupProblem problem) {
    switch (problem) {
      case BackupProblem.invalid:
        return copy.errorBackupInvalid;
      case BackupProblem.incompatible:
        return copy.errorBackupIncompatible;
      case BackupProblem.corrupt:
        return copy.errorBackupCorrupt;
    }
  }

  Future<bool?> _confirmImport(
    BackupDocument document, {
    required Map<String, int> localCounts,
    required bool checksumVerified,
  }) {
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String time = _formatTime(document.exportedAt);

    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          scrollable: true,
          title: Text(copy.dataImportPreviewTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(copy.dataImportPreviewTime(time)),
              const SizedBox(height: 6),
              Text(
                checksumVerified ? '文件内容校验通过（SHA-256）。' : '旧备份无校验码，已通过结构校验。',
              ),
              Text(
                '将替换本机 ${localCounts['plans'] ?? 0} 条计划、'
                '${localCounts['notes'] ?? 0} 条收集箱记录，'
                '以及本机计时项、计时集与专注历史。',
              ),
              if (document.hasTimer) const Text('备份中的活动计时将以暂停状态恢复。'),
              const SizedBox(height: 6),
              Text(
                copy.dataImportPreviewCounts(
                  tasks: document.tasks.length,
                  plans: document.plans.length,
                  notes: document.notes.length,
                  groups: document.groups.length,
                  sessions: document.sessions.length,
                ),
              ),
              if (AppScope.of(context).r2BackupAvailable)
                Text(
                  document.formatVersion == BackupCodec.r2FormatVersion
                      ? '倒数日：${document.dateEvents.length} 项'
                      : '旧版备份不包含倒数日，现有倒数日将保留。',
                ),
              const SizedBox(height: 12),
              Text(
                copy.dataImportWarning,
                style: TextStyle(color: scheme.error, height: 1.5),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.dataImportConfirm),
            ),
          ],
        );
      },
    );
  }

  Future<void> _apply(BackupDocument document) async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    // 控制器先取出来：后面跨了 await，再从 context 取有失效风险
    final ThemeController theme = ThemeScope.of(context);
    final CopyController copyController = CopyScope.controllerOf(context);
    var committed = false;
    try {
      await state.importBackup(document);
      committed = true;
      // Windows isolated preview refreshes the committed preference cache.
      await AppearanceBackup.finishRestore(document.preferences);
      if (hasWindowsR2) await state.loadFocusGoal();
      if (!mounted) {
        return;
      }
      // 让主题与文案控制器重新读一遍偏好（它们各自的 load 会通知界面重建）
      await theme.load();
      await copyController.load();
      if (!mounted) {
        return;
      }
      // 活动计时按备份里的暂停态恢复，不自动接着跑
      widget.onTimerRestored?.call(document.timer);
      showAppToast(context, copy.dataImportDone);
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          committed || error is BackupRestoreCommittedException
              ? copy.backupCommittedRefreshFailed
              : copy.errorBackupImportFailed,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 删除当前数据
  // ---------------------------------------------------------------------------

  Future<void> _confirmDelete() async {
    final AppState state = AppScope.of(context);
    final AppCopy copy = CopyScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(copy.dataDeleteTitle),
          content: Text(copy.dataDeleteBody),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(copy.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              child: Text(copy.dataDeleteConfirm),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await state.deleteAllData();
      if (!mounted) {
        return;
      }
      // 活动计时是「当前数据」的一部分，界面上也要立刻归零
      widget.onTimerRestored?.call(null);
      showAppToast(context, copy.dataDeletedToast);
    } catch (_) {
      if (mounted) {
        showAppToast(context, copy.errorDataDeleteFailed);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  static String _formatTime(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }
}

/// 云端同步入口：图标 + 标题 + 状态，右侧箭头。
class _SyncRow extends StatelessWidget {
  const _SyncRow({
    required this.status,
    required this.configured,
    required this.loading,
    required this.onTap,
  });

  final String status;
  final bool configured;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppCopy copy = CopyScope.of(context);
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(
          children: <Widget>[
            _IconBadge(
              icon: Icons.cloud_sync_outlined,
              color: configured ? scheme.primary : palette.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    copy.syncConfigTitle,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    loading ? copy.settingsSyncNote : status,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: palette.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// 一行数据操作：图标 + 标题 + 说明，右侧箭头；危险操作整行用错误色。
class _DataRow extends StatelessWidget {
  const _DataRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final Color foreground = danger ? scheme.error : palette.textPrimary;
    final Color iconColor = enabled
        ? (danger ? scheme.error : palette.textSecondary)
        : palette.textTertiary;

    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Row(
          children: <Widget>[
            _IconBadge(icon: icon, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: enabled ? foreground : palette.textTertiary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            if (enabled)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: palette.textTertiary,
              ),
          ],
        ),
      ),
    );
  }
}

/// 统一的淡色圆角图标底座，让每一行的视觉起点对齐。
class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = AppPalette.of(context);
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: palette.cardSubtle,
        borderRadius: BorderRadius.circular(AppDimens.smallRadius - 6),
      ),
      child: Icon(icon, size: 17, color: color),
    );
  }
}
