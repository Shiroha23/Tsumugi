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
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/cupertino_large_title.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/platform_style.dart';
import '../downloads/downloads_view.dart' show formatBytes, listenDownloadUsage;
import '../settings/fluent_settings_page.dart';
import '../settings/language_page.dart';
import '../settings/material_settings_page.dart';
import 'me_routes.dart';
import '../../l10n/l10n.dart';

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
            title: Text(context.l10n.appearance),
            subtitle: Text(context.l10n.appearanceHint),
            onTap: () => context.push(MeRoutes.appearance),
          ),
          const FluentLanguageRow(),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.sync),
            title: Text(context.l10n.webdavSync),
            subtitle: Text(context.l10n.webdavSyncHint),
            onTap: () => context.push(MeRoutes.sync),
          ),
          AppListTile(
            setting: true,
            leading: const Icon(Icons.info_outline),
            title: Text(context.l10n.aboutTsumugi),
            subtitle: Text(context.l10n.aboutHint),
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
    final (theme, language) = ref.watch(
      appearanceSettingsProvider.select(
        (prefs) => (prefs.themeMode, prefs.language),
      ),
    );
    final sync = ref.watch(syncStatusProvider).value;
    final pad = CupertinoPadScope.of(context);
    final sidebar = pad?.sidebar ?? false;
    Widget row(
      IconData icon,
      Color color,
      String title,
      String route, [
      String? value,
    ]) => CupertinoGroupRow(
      leading: CupertinoIconTile(icon: icon, color: color),
      title: SettingsRowTitle(title),
      value: value,
      disclosure: true,
      onTap: () => context.push(route),
    );
    return CupertinoGroupedPage(
      // 有侧边栏时，历史与下载在侧边栏里（ios.md §3.3）。
      title: sidebar ? context.l10n.settings : context.l10n.me,
      root: true,
      // 大标题下方已有 8，第一组紧跟其后，与系统「设置」首页一样（ios.md §5.11）。
      top: pad == null && CupertinoLargeTitlePage.fits(context) ? 0 : 16,
      children: [
        if (!sidebar)
          CupertinoGroup(
            children: [
              row(
                Icons.history_rounded,
                AppleColors.indigo,
                context.l10n.history,
                MeRoutes.history,
              ),
              row(
                Icons.download_rounded,
                AppleColors.green,
                context.l10n.downloads,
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
              context.l10n.appearance,
              MeRoutes.appearance,
              switch (theme) {
                ThemeMode.system => context.l10n.automatic,
                ThemeMode.light => context.l10n.lightTheme,
                ThemeMode.dark => context.l10n.darkTheme,
              },
            ),
            row(
              Icons.language_rounded,
              AppleColors.blue,
              context.l10n.language,
              MeRoutes.language,
              language.label(context.l10n),
            ),
            row(
              Icons.smart_display_outlined,
              AppleColors.orange,
              context.l10n.video,
              MeRoutes.video,
            ),
            row(
              Icons.sync_rounded,
              AppleColors.mint,
              context.l10n.webdavSync,
              MeRoutes.sync,
              sync == null
                  ? null
                  : sync.configured && sync.enabled
                  ? context.l10n.on
                  : context.l10n.off,
            ),
            row(
              Icons.info_outline_rounded,
              CupertinoColors.systemGrey,
              context.l10n.aboutTsumugi,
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
    final language = ref.watch(
      appearanceSettingsProvider.select((prefs) => prefs.language),
    );
    Widget row(IconData icon, String title, String subtitle, String route) =>
        AppListTile(
          leading: Icon(AppIcons.of(context, icon)),
          title: Text(title),
          subtitle: Text(subtitle),
          onTap: () => context.push(route),
        );
    return MaterialSettingsPage(
      title: context.l10n.me,
      largeTitle: true,
      children: [
        AppGroupTitle(
          context.l10n.records,
          padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
        ),
        AppSettingsGroup(
          children: [
            row(
              Icons.history,
              context.l10n.history,
              context.l10n.historyHint,
              MeRoutes.history,
            ),
            row(
              Icons.download_outlined,
              context.l10n.downloads,
              switch (downloads) {
                AsyncValue(value: final items?) when items.isEmpty =>
                  context.l10n.noDownloads,
                AsyncValue(value: final items?) => [
                  context.l10n.downloadedWorks(items.length),
                  if (bytes != null) context.l10n.usesSize(formatBytes(bytes)),
                ].join(' · '),
                AsyncError() => context.l10n.usageUnavailable,
                _ => context.l10n.usageCalculating,
              },
              MeRoutes.downloads,
            ),
          ],
        ),
        AppSettingsGroup(
          title: context.l10n.settings,
          children: [
            row(
              Icons.contrast,
              context.l10n.appearance,
              context.l10n.appearanceHint,
              MeRoutes.appearance,
            ),
            row(
              Icons.language,
              context.l10n.language,
              language.label(context.l10n),
              MeRoutes.language,
            ),
            row(
              Icons.smart_display_outlined,
              context.l10n.video,
              context.l10n.videoSettingsHint,
              MeRoutes.video,
            ),
            row(
              Icons.sync,
              context.l10n.webdavSync,
              context.l10n.webdavSyncHint,
              MeRoutes.sync,
            ),
            row(
              Icons.info_outline,
              context.l10n.aboutTsumugi,
              context.l10n.aboutHint,
              MeRoutes.about,
            ),
          ],
        ),
      ],
    );
  }
}
