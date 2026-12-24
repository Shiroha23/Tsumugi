import '../me/me_routes.dart';
import 'downloads_view.dart';

export 'downloads_view.dart' show DownloadItemPage;

/// 下载章节页路由（各段 URL 编码）。
abstract final class DownloadRoutes {
  static const itemChildPattern = ':sourceId/:itemId';
  static const itemPattern = '/downloads/$itemChildPattern';

  /// [inShell]：章节页在导航外壳内（Windows 与安卓）。
  static String item(String sourceId, String itemId, {bool inShell = false}) =>
      '${inShell ? MeRoutes.downloads : '/downloads'}/'
      '${Uri.encodeComponent(sourceId)}/${Uri.encodeComponent(itemId)}';
}

/// 由路由参数构造下载条目页。
DownloadItemPage downloadItemPage(Map<String, String> params) =>
    DownloadItemPage(sourceId: params['sourceId']!, itemId: params['itemId']!);
