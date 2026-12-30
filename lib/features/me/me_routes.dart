/// 「我的」分支的路由（architecture §4.7）。历史、下载与各设置页都在这个分支内。
abstract final class MeRoutes {
  static const root = '/me';

  static const history = '/me/history';
  static const historyPattern = 'history';

  static const downloads = '/me/downloads';
  static const downloadsPattern = 'downloads';

  /// 「外观」设置（主题模式与强调色，architecture §4.8）。
  static const appearance = '/me/appearance';
  static const appearancePattern = 'appearance';

  /// 「语言」设置（architecture §4.9）。
  static const language = '/me/language';
  static const languagePattern = 'language';

  /// 「视频」设置（后台播放与锁屏控制）。
  static const video = '/me/video';
  static const videoPattern = 'video';

  /// 「WebDAV 同步」页（M6）。
  static const sync = '/me/sync';
  static const syncPattern = 'sync';

  /// 「关于」页。
  static const about = '/me/about';
  static const aboutPattern = 'about';

  /// 应用内「第三方许可证」列表与单个包的全文。
  static const licenses = '/me/about/licenses';
  static const licensesPattern = 'licenses';
  static const licensePattern = ':package';
  static String license(String package) =>
      '$licenses/${Uri.encodeComponent(package)}';
}
