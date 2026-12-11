/// 「源」分支的路由（architecture §4.7）。
abstract final class SourcesRoutes {
  /// 源启动台（原发现页）。
  static const launcher = '/sources';

  /// 源管理（原「源」页）：导入、规则仓库、启用、排序、更新。
  static const manage = '/sources/manage';
  static const managePattern = 'manage';
}
