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

  /// 「播放」设置（视频后台播放与锁屏控制，仅 Android / iOS）。
  static const video = '/me/video';
  static const videoPattern = 'video';

  /// 「WebDAV 同步」页（M6）。
  static const sync = '/me/sync';
  static const syncPattern = 'sync';

  /// 「关于」页。
  static const about = '/me/about';
  static const aboutPattern = 'about';
}
