/// 全局搜索：根导航器上的页面，从各处搜索入口进入（architecture §4.7）。
abstract final class SearchRoutes {
  static const path = '/search';

  /// iPhone 标签栏里的「搜索」；其余入口都用 [path]。
  static const tab = '/search-tab';

  /// 带关键词的地址；[query] 为空时只打开搜索页。
  static String location([String? query]) {
    final q = query?.trim() ?? '';
    return q.isEmpty
        ? path
        : Uri(path: path, queryParameters: {'q': q}).toString();
  }
}
