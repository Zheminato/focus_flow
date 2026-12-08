import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../../app/branding/app_branding.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../update/windows_update_service.dart';

class WindowsUpdateCard extends StatefulWidget {
  const WindowsUpdateCard({
    super.key,
    this.service = const WindowsUpdateService(),
    this.detectPackage = WindowsPackageKind.detect,
  });

  final WindowsUpdateService service;
  final Future<WindowsPackageKind> Function() detectPackage;

  @override
  State<WindowsUpdateCard> createState() => _WindowsUpdateCardState();
}

class _WindowsUpdateCardState extends State<WindowsUpdateCard> {
  bool _busy = false;
  String? _status;
  WindowsPackageKind? _kind;
  WindowsUpdate? _update;
  File? _downloaded;

  Future<void> _run(Future<void> Function() action, String status) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = status;
    });
    try {
      await action();
    } on WindowsUpdateException catch (error) {
      if (mounted) setState(() => _status = error.message);
    } on ProcessException {
      if (mounted) setState(() => _status = '无法打开文件，请手动打开显示的文件路径。');
    } on FileSystemException {
      if (mounted) setState(() => _status = '无法访问本地更新文件，请检查权限或重新下载。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() => _run(() async {
    setState(() {
      _update = null;
      _downloaded = null;
    });
    final kind = await widget.detectPackage();
    final update = await widget.service.check(AppBranding.version, kind);
    if (!mounted) return;
    setState(() {
      _kind = kind;
      _update = update;
      _status = update == null
          ? '当前已是最新 Windows 正式版。'
          : '发现 Windows 正式版 v${update.version}。';
    });
  }, '正在检查 Windows 更新…');

  Future<void> _download() => _run(() async {
    final file = await widget.service.download(_update!);
    if (!mounted) return;
    setState(() {
      _downloaded = file;
      _status = _kind == WindowsPackageKind.portable
          ? '下载完成，SHA-256 已校验。请解压到新目录试用，不要覆盖原便携版。需要迁移数据时，请先备份再导入。'
          : '下载完成，SHA-256 已校验。安装包不会自动运行。';
    });
  }, '正在下载并校验…');

  Future<void> _install() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('运行 FocusFlow 安装程序？'),
        content: const Text(
          '请先保存当前工作。安装程序可能会关闭 FocusFlow；'
          '请在安装向导中保留现有安装路径。此操作不会自动迁移个人数据。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('运行安装程序'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final file = _downloaded!;
      await verifyWindowsUpdateFile(file, _update!);
      await Process.start(
        file.path,
        const [],
        workingDirectory: file.parent.path,
        mode: ProcessStartMode.detached,
      );
      if (mounted) setState(() => _status = '安装程序已打开，请按向导完成更新。');
    }, '正在重新校验安装包…');
  }

  Future<void> _showFolder() => _run(() async {
    final folder = _downloaded!.parent.path;
    final root = Platform.environment['SystemRoot'];
    if (root == null || !File(root).isAbsolute) {
      throw const WindowsUpdateException('无法打开下载目录，请手动打开显示的文件路径。');
    }
    await Process.start(
      File.fromUri(Directory(root).uri.resolve('explorer.exe')).path,
      [folder],
      mode: ProcessStartMode.detached,
    );
    if (mounted) setState(() => _status = '已打开下载目录。请解压到新目录，不要覆盖原便携版。');
  }, '正在打开下载目录…');

  Future<void> _showReleases() => _run(() async {
    const releaseList =
        'https://github.com/Zheminato/focus_flow/releases?q=windows-v';
    final root = Platform.environment['SystemRoot'];
    if (root == null || !File(root).isAbsolute) {
      throw const WindowsUpdateException(
        '无法打开浏览器。请在 GitHub 的 FocusFlow 发行页查找 windows-v 标签。',
      );
    }
    try {
      await Process.start(
        File.fromUri(Directory(root).uri.resolve('explorer.exe')).path,
        [releaseList],
        mode: ProcessStartMode.detached,
      );
    } on ProcessException {
      throw const WindowsUpdateException(
        '无法打开浏览器。请在 GitHub 的 FocusFlow 发行页查找 windows-v 标签。',
      );
    }
    if (mounted) {
      setState(
        () => _status =
            '请在官方发行页选择 windows-v 标签下的安装包或便携包，并对照随附的 SHA256SUMS.txt 校验。',
      );
    }
  }, '正在打开官方 GitHub 发行页…');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      showShadow: false,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Windows 软件更新', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(
            _status ?? '检查 FocusFlow 官方 GitHub 发布的 Windows 稳定版。',
            style: theme.textTheme.bodySmall,
          ),
          if (_busy) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (_downloaded case final file?) ...[
            const SizedBox(height: 8),
            SelectableText(file.path, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _busy ? null : _check,
                child: const Text('检查更新'),
              ),
              TextButton(
                onPressed: _busy ? null : _showReleases,
                child: const Text('打开 GitHub Windows 发行页'),
              ),
              if (_update != null && _downloaded == null)
                FilledButton(
                  onPressed: _busy ? null : _download,
                  child: const Text('下载并校验'),
                ),
              if (_downloaded != null && _kind == WindowsPackageKind.setup)
                FilledButton(
                  onPressed: _busy ? null : _install,
                  child: const Text('安装更新'),
                ),
              if (_downloaded != null && _kind == WindowsPackageKind.portable)
                FilledButton(
                  onPressed: _busy ? null : _showFolder,
                  child: const Text('打开下载目录'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
