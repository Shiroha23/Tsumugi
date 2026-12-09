typedef SourceAppRouteScope = ({Object? session, bool hasRoot});

abstract final class SourceHomeRoutes {
  static const name = 'source-home';
  static const pattern = '/source/:sourceId';
  static const pagePattern = 'page/:pageId';

  static String path(
    String sourceId, {
    String? tab,
    Map<String, String> params = const {},
    String? search,
  }) {
    final query = {
      'tab': ?tab,
      'search': ?search,
      if (tab != null)
        for (final entry in params.entries) 'param.${entry.key}': entry.value,
    };
    return '/source/${Uri.encodeComponent(sourceId)}'
        '${query.isEmpty ? '' : Uri(queryParameters: query)}';
  }

  static String page(
    String sourceId,
    String pageId, {
    Map<String, String> params = const {},
  }) {
    final query = params.isEmpty ? '' : Uri(queryParameters: params).toString();
    return '${path(sourceId)}/page/${Uri.encodeComponent(pageId)}$query';
  }
}
