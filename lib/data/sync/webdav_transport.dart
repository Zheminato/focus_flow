/// WebDAV 传输层的最小接口。同步服务只依赖它，便于用 Mock 验证断网、
/// 认证失败、中断恢复等情况，也不会把网络细节带进 Repository。
abstract class WebDavTransport {
  Future<void> testConnection();

  Future<void> ensureDirectory(String path);

  /// 列出直接子项；目录以 slash=true 标识。
  Future<List<WebDavEntry>> list(String path);

  Future<String> get(String path);

  Future<void> put(String path, String content);

  Future<void> delete(String path);

  Future<void> dispose();
}

class WebDavEntry {
  const WebDavEntry({
    required this.name,
    required this.path,
    required this.directory,
    this.size = 0,
    this.modifiedAt,
  });

  final String name;
  final String path;
  final bool directory;
  final int size;
  final DateTime? modifiedAt;
}
