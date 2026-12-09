abstract final class SourceHomeRoutes {
  static const pattern = '/source/:sourceId';

  static String path(String sourceId) =>
      '/source/${Uri.encodeComponent(sourceId)}';
}
