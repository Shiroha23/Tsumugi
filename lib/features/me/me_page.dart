import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/download/providers.dart';
import '../../shared/sync/providers.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_icons.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/platform_style.dart';
import '../downloads/downloads_view.dart' show formatBytes, listenDownloadUsage;
import '../settings/fluent_settings_page.dart';
import '../settings/material_settings_page.dart';
import 'me_routes.dart';

/// 「我的」：记录（历史、下载）与设置（architecture §4.7）。原设置页并入这里。
class MePage extends StatelessWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (fluent) {
      return FluentSettingsPage(
        children: [
          AppListTile(
            setting: true,
            leading: const Icon(Icons.palette_outlined),
            title: const Text('外观'),
            subtitle: const Text('主题与颜色'),
            onTap: () => context.push(MeRoutes.appearance),
          ),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.sync),
            title: const Text('WebDAV 同步'),
            subtitle: const Text('在多台设备间同步收藏、进度与源'),
            onTap: () => context.push(MeRoutes.sync),
          ),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.info_outline),
            title: const Text('关于 Tsumugi'),
            subtitle: const Text('版本、许可证与源码'),
            onTap: () => context.push(MeRoutes.about),
          ),
        ],
      );
    }
    return AppPlatformStyle.of(context) == AppPlatformStyle.material
        ? const _MaterialMePage()
        : const _CupertinoMePage();
  }
}

/// iOS「我的」（ios.md §5.11）：两组带彩色图标块的行。
class _CupertinoMePage extends ConsumerWidget {
  const _CupertinoMePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 外壳一直保留本页，下载增删后要重新统计。
    listenDownloadUsage(ref);
    final bytes = ref.watch(downloadTotalBytesProvider).value;
    final theme = ref.watch(
      appearanceSettingsProvider.select((prefs) => prefs.themeMode),
    );
    final sync = ref.watch(syncStatusProvider).value;
    final sidebar = CupertinoPadScope.of(context)?.sidebar ?? false;
    Widget row(
      IconData icon,
      Color color,
      String title,
      String route, [
      String? value,
    ]) => CupertinoGroupRow(
      leading: CupertinoIconTile(icon: icon, color: color),
      title: Text(title),
      value: value,
      disclosure: true,
      onTap: () => context.push(route),
    );
    return CupertinoGroupedPage(
      // 有侧边栏时，历史与下载在侧边栏里（ios.md §3.3）。
      title: sidebar ? '设置' : '我的',
      root: true,
      children: [
        if (!sidebar)
          CupertinoGroup(
            children: [
              row(
                Icons.history_rounded,
                AppleColors.indigo,
                '历史',
                MeRoutes.history,
              ),
              row(
                Icons.download_rounded,
                AppleColors.green,
                '下载',
                MeRoutes.downloads,
                bytes == null || bytes == 0 ? null : formatBytes(bytes),
              ),
            ],
          ),
        CupertinoGroup(
          children: [
            row(
              Icons.contrast_rounded,
              AppleColors.blue,
              '外观',
              MeRoutes.appearance,
              switch (theme) {
                ThemeMode.system => '自动',
                ThemeMode.light => '浅色',
                ThemeMode.dark => '深色',
              },
            ),
            row(
              Icons.play_arrow_rounded,
              AppleColors.orange,
              '视频',
              MeRoutes.video,
            ),
            row(
              Icons.sync_rounded,
              AppleColors.mint,
              'WebDAV 同步',
              MeRoutes.sync,
              sync == null
                  ? null
                  : sync.configured && sync.enabled
                  ? '开'
                  : '关',
            ),
            row(
              Icons.info_outline_rounded,
              CupertinoColors.systemGrey,
              '关于 Tsumugi',
              MeRoutes.about,
            ),
          ],
        ),
      ],
    );
  }
}

/// 安卓「我的」（android.md §5.8、画板 A1-11）。
class _MaterialMePage extends ConsumerWidget {
  const _MaterialMePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 外壳一直保留本页，下载增删后要重新统计。
    listenDownloadUsage(ref);
    final downloads = ref.watch(downloadItemsProvider);
    final bytes = ref.watch(downloadTotalBytesProvider).value;
    Widget row(IconData icon, String title, String subtitle, String route) =>
        AppListTile(
          leading: Icon(AppIcons.of(context, icon)),
          title: Text(title),
          subtitle: Text(subtitle),
          onTap: () => context.push(route),
        );
    return MaterialSettingsPage(
      title: '我的',
      largeTitle: true,
      children: [
        const AppGroupTitle('记录', padding: EdgeInsets.fromLTRB(4, 4, 4, 8)),
        AppSettingsGroup(
          children: [
            row(Icons.history, '历史', '最近阅读与观看的进度', MeRoutes.history),
            row(Icons.download_outlined, '下载', switch (downloads) {
              AsyncValue(value: final items?) when items.isEmpty => '还没有下载',
              AsyncValue(value: final items?) => [
                '已下载 ${items.length} 部',
                if (bytes != null) '占用 ${formatBytes(bytes)}',
              ].join(' · '),
              AsyncError() => '无法统计占用',
              _ => '正在统计…',
            }, MeRoutes.downloads),
          ],
        ),
        AppSettingsGroup(
          title: '设置',
          children: [
            row(Icons.contrast, '外观', '主题与颜色', MeRoutes.appearance),
            row(
              Icons.smart_display_outlined,
              '视频',
              '后台播放与锁屏控制',
              MeRoutes.video,
            ),
            row(Icons.sync, 'WebDAV 同步', '在多台设备间同步收藏、进度与源', MeRoutes.sync),
            row(Icons.info_outline, '关于 Tsumugi', '版本、许可证与源码', MeRoutes.about),
          ],
        ),
      ],
    );
  }
}
