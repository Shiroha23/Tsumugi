abstract final class SourceHomeRoutes {
  static const name = 'source-home';
  static const pattern = '/source/:sourceId';
  static const pagePattern = 'page/:pageId';

  static String path(String sourceId) =>
      '/source/${Uri.encodeComponent(sourceId)}';

  static String page(
    String sourceId,
    String pageId, {
    Map<String, String> params = const {},
  }) {
    final query = params.isEmpty ? '' : Uri(queryParameters: params).toString();
    return '${path(sourceId)}/page/${Uri.encodeComponent(pageId)}$query';
  }
}
