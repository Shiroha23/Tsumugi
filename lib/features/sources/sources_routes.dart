/// 「源」分支的路由（architecture §4.7）。
abstract final class SourcesRoutes {
  /// 源启动台（原发现页）。
  static const launcher = '/sources';

  /// 源管理（原「源」页）：导入、规则仓库、启用、排序、更新。
  static const manage = '/sources/manage';
  static const managePattern = 'manage';

  /// Windows 规则仓库列表与仓库详情。
  static const repositoriesPattern = 'repositories';
  static const repositories = '$manage/$repositoriesPattern';
  static const repositoryBrowsePattern = 'browse';
  static const repositoryBrowse = '$repositories/$repositoryBrowsePattern';

  static String repository(String url) =>
      Uri(path: repositoryBrowse, queryParameters: {'url': url}).toString();
}
