import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/download/providers.dart';
import '../../shared/sync/providers.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/video/video_settings.dart';
import '../../shared/webview/open_in_browser.dart';
import '../downloads/downloads_view.dart' show formatBytes, listenDownloadUsage;
import '../settings/about/about_page.dart';
import 'me_routes.dart';

/// 「我的」与它下面的设置页（docs/design/ios.md §13）。
///
/// 还没有 SwiftUI 版的下级页（历史、下载、同步、许可证）打开 Flutter 页面。
class NativeMePage extends NativePage {
  List<String> _path = const [];
  VideoSettings? _video;
  bool _savingVideo = false;
  bool _videoFailed = false;
  String? _copied;

  void _onPath(WidgetRef ref, List<String> path) {
    if (path.contains(MeRoutes.video) && !_path.contains(MeRoutes.video)) {
      _loadVideo(ref);
    }
    update(() => _path = path);
  }

  Future<void> _loadVideo(WidgetRef ref) async {
    final settings = await ref.read(videoSettingsStoreProvider).load();
    if (ref.context.mounted) update(() => _video = settings);
  }

  Future<void> _setBackground(WidgetRef ref, bool enabled) async {
    final settings = VideoSettings(backgroundPlayback: enabled);
    update(() {
      _savingVideo = true;
      _videoFailed = false;
    });
    var saved = false;
    try {
      await ref.read(videoSettingsStoreProvider).save(settings);
      saved = true;
    } on Object {
      // 下面显示「没有保存」，开关回到原来的位置。
    }
    if (!ref.context.mounted) return;
    update(() {
      _savingVideo = false;
      _videoFailed = !saved;
      if (saved) _video = settings;
    });
  }

  Future<void> _openLink(WidgetRef ref, String url) async {
    var copied = false;
    try {
      await ref.read(openInBrowserProvider)(Uri.parse(url));
    } on Object {
      // 没有可用的浏览器时改为复制地址。
      await Clipboard.setData(ClipboardData(text: url));
      copied = true;
    }
    if (ref.context.mounted) update(() => _copied = copied ? url : null);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) =>
      BloomNativeNavigationStack(
        path: _path,
        onPathChanged: (path) => _onPath(ref, path),
        root: _root(context, ref).navigationTitle(context.l10n.me),
        destinations: {
          MeRoutes.appearance: _appearance(
            context,
            ref,
          ).navigationTitle(context.l10n.appearance, largeTitle: false),
          MeRoutes.language: _language(
            context,
            ref,
          ).navigationTitle(context.l10n.language, largeTitle: false),
          MeRoutes.video: _videoPage(
            context,
            ref,
          ).navigationTitle(context.l10n.video, largeTitle: false),
          MeRoutes.about: _about(
            context,
            ref,
          ).navigationTitle(context.l10n.about, largeTitle: false),
        },
      );

  BloomNativeNode _root(BuildContext context, WidgetRef ref) {
    // 本页一直保留，下载增删后要重新统计。
    listenDownloadUsage(ref);
    final bytes = ref.watch(downloadTotalBytesProvider).value;
    final (theme, language) = ref.watch(
      appearanceSettingsProvider.select(
        (prefs) => (prefs.themeMode, prefs.language),
      ),
    );
    final sync = ref.watch(syncStatusProvider).value;
    BloomNativeNode link(
      IconData icon,
      String title,
      String route, [
      String? value,
    ]) => nativeLinkRow(
      route: route,
      label: nativeRowLabel(context, icon: icon, title: title, value: value),
    );
    BloomNativeNode push(
      IconData icon,
      String title,
      String route, [
      String? value,
    ]) => nativeActionRow(
      title: title,
      label: nativeRowLabel(
        context,
        icon: icon,
        title: title,
        value: value,
        chevron: true,
      ),
      onTap: () => context.push(route),
    );
    return BloomNativeList(
      children: [
        BloomNativeSection(
          children: [
            push(Icons.history_rounded, context.l10n.history, MeRoutes.history),
            push(
              Icons.download_rounded,
              context.l10n.downloads,
              MeRoutes.downloads,
              bytes == null || bytes == 0 ? null : formatBytes(bytes),
            ),
          ],
        ),
        BloomNativeSection(
          children: [
            link(
              Icons.contrast_rounded,
              context.l10n.appearance,
              MeRoutes.appearance,
              switch (theme) {
                ThemeMode.system => context.l10n.automatic,
                ThemeMode.light => context.l10n.lightTheme,
                ThemeMode.dark => context.l10n.darkTheme,
              },
            ),
            link(
              Icons.language_rounded,
              context.l10n.language,
              MeRoutes.language,
              language.label(context.l10n),
            ),
            link(
              Icons.smart_display_outlined,
              context.l10n.video,
              MeRoutes.video,
            ),
            push(
              Icons.sync_rounded,
              context.l10n.webdavSync,
              MeRoutes.sync,
              sync == null
                  ? null
                  : sync.configured && sync.enabled
                  ? context.l10n.on
                  : context.l10n.off,
            ),
            link(
              Icons.info_outline_rounded,
              context.l10n.aboutTsumugi,
              MeRoutes.about,
            ),
          ],
        ),
      ],
    );
  }

  BloomNativeNode _appearance(BuildContext context, WidgetRef ref) =>
      BloomNativeList(
        children: [
          nativeChoices(
            context,
            options: [
              (ThemeMode.system, context.l10n.automatic),
              (ThemeMode.light, context.l10n.lightTheme),
              (ThemeMode.dark, context.l10n.darkTheme),
            ],
            selected: ref.watch(
              appearanceSettingsProvider.select((prefs) => prefs.themeMode),
            ),
            onSelected: ref
                .read(appearanceSettingsProvider.notifier)
                .setThemeMode,
            footer: context.l10n.themeAutomaticNote,
          ),
        ],
      );

  BloomNativeNode _language(BuildContext context, WidgetRef ref) =>
      BloomNativeList(
        children: [
          nativeChoices(
            context,
            options: [
              for (final language in AppLanguage.values)
                (language, language.label(context.l10n)),
            ],
            selected: ref.watch(
              appearanceSettingsProvider.select((prefs) => prefs.language),
            ),
            onSelected: ref
                .read(appearanceSettingsProvider.notifier)
                .setLanguage,
          ),
        ],
      );

  BloomNativeNode _videoPage(BuildContext context, WidgetRef ref) =>
      BloomNativeList(
        children: [
          BloomNativeSection(
            footer: [
              if (_videoFailed) context.l10n.saveFailedRetry,
              context.l10n.backgroundPlaybackNoteIos,
            ].join('\n'),
            children: [
              BloomNativeToggle(
                label: context.l10n.backgroundPlayback,
                value: _video?.backgroundPlayback ?? false,
                onChanged: _video == null || _savingVideo
                    ? null
                    : (value) => _setBackground(ref, value),
              ),
            ],
          ),
        ],
      );

  BloomNativeNode _about(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    BloomNativeNode link(String title, String url) => nativeActionRow(
      title: title,
      label: nativeRowLabel(
        context,
        title: title,
        subtitle: _copied == url ? context.l10n.browserFailedCopied : null,
      ),
      onTap: () => _openLink(ref, url),
    );
    return BloomNativeList(
      children: [
        BloomNativeSection(
          children: [
            nativeRowLabel(
              context,
              title: 'Tsumugi',
              value: context.l10n.versionLabel(version ?? '…'),
            ),
          ],
        ),
        BloomNativeSection(
          footer: context.l10n.licenseShort,
          children: [
            link(context.l10n.sourceRepository, sourceRepositoryUrl),
            link(context.l10n.nativeSources, releasesUrl),
            nativeActionRow(
              title: context.l10n.thirdPartyLicenses,
              label: nativeRowLabel(
                context,
                title: context.l10n.thirdPartyLicenses,
                chevron: true,
              ),
              onTap: () => context.push(MeRoutes.licenses),
            ),
          ],
        ),
      ],
    );
  }
}
