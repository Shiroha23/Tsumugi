import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/appearance/appearance_preferences.dart';
import '../../shared/download/providers.dart';
import '../../shared/sync/providers.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/native/native_bar.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/video/video_settings.dart';
import '../../shared/webview/open_in_browser.dart';
import '../downloads/downloads_view.dart'
    show
        NativeDownloads,
        formatBytes,
        listenDownloadUsage,
        nativeDownloadBar,
        nativeDownloadItem;
import '../library/history_page.dart' show nativeHistory, nativeHistoryBar;
import '../settings/about/about_page.dart';
import '../settings/about/native_license_pages.dart';
import '../settings/sync/native_sync.dart';
import 'me_routes.dart';

/// 「我的」与它下面的设置页（docs/design/ios.md §13）。
class NativeMePage extends NativeStackPage {
  static const _downloadItem = '${MeRoutes.downloads}/item';
  static const _license = '${MeRoutes.licenses}/package';

  late final _downloads = NativeDownloads(
    onOpen: (item) {
      _item = item;
      push(_downloadItem);
    },
  )..onChanged = _changed;
  late final _licenses = NativeLicensesPage(
    onOpen: (package) {
      _package = package;
      push(_license);
    },
  )..onChanged = _changed;
  late final _sync = NativeSyncPage()..onChanged = _changed;

  /// 正在看的作品与许可证。
  DownloadItem? _item;
  String _package = '';

  VideoSettings? _video;
  bool _savingVideo = false;
  bool _videoFailed = false;
  String? _copied;

  void _changed() => onChanged();

  @override
  void go(List<String> value) {
    // 离开下载页就结束编辑。
    if (!value.contains(MeRoutes.downloads)) _downloads.stopEditing();
    super.go(value);
  }

  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) =>
      switch (path.lastOrNull) {
        MeRoutes.history => nativeHistoryBar(context, ref),
        MeRoutes.downloads => _downloads.bar(context, ref),
        _downloadItem => nativeDownloadBar(
          context,
          ref,
          _item!,
          onDeleted: () => go(const [MeRoutes.downloads]),
        ),
        _ => const [],
      };

  @override
  String? barTitle(BuildContext context) =>
      rootBarTitle(context, context.l10n.me);

  @override
  NativeListSearch? search(BuildContext context, WidgetRef ref) =>
      path.lastOrNull == MeRoutes.licenses
      ? _licenses.search(context, ref)
      : null;

  @override
  void dispose() {
    _licenses.dispose();
    super.dispose();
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
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return stack(
      // 有侧边栏时，历史与下载在侧边栏里（ios.md §3.3）。
      root: titled(
        context,
        _sidebar(context) ? l10n.settings : l10n.me,
        barRow: true,
        fixed: _root(context, ref),
      ),
      onPath: (path) {
        if (path.contains(MeRoutes.video)) _loadVideo(ref).ignore();
      },
      // 键固定不变：系统在键变化时会退回第一页。
      destinations: {
        MeRoutes.history: (l10n.history, () => nativeHistory(context, ref)),
        MeRoutes.downloads: (
          _downloads.title(context, ref),
          () => _downloads.build(context, ref),
        ),
        _downloadItem: (
          NativeBarActions.fitTitle(context, _item?.item.title ?? '', 1),
          () => nativeDownloadItem(context, ref, _item!),
        ),
        MeRoutes.appearance: (l10n.appearance, () => _appearance(context, ref)),
        MeRoutes.language: (l10n.language, () => _language(context, ref)),
        MeRoutes.video: (l10n.video, () => _videoPage(context, ref)),
        MeRoutes.sync: (l10n.webdavSync, () => _sync.build(context, ref)),
        MeRoutes.about: (l10n.about, () => _about(context, ref)),
        MeRoutes.licenses: (
          l10n.thirdPartyLicenses,
          () => _licenses.build(context, ref),
        ),
        _license: (_package, () => nativeLicense(context, ref, _package)),
      },
    );
  }

  bool _sidebar(BuildContext context) =>
      CupertinoPadScope.of(context)?.sidebar ?? false;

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
      Color color,
      String title,
      String route, [
      String? value,
    ]) => nativeLinkRow(
      route: route,
      label: nativeRowLabel(
        context,
        icon: icon,
        iconColor: color,
        title: title,
        value: value,
      ),
    );
    return nativeListPage(context, [
      if (!_sidebar(context))
        BloomNativeSection(
          margins: nativeTitleInPage(context)
              ? const BloomNativeSectionMargins(top: 11)
              : null,
          children: [
            link(
              Icons.history_rounded,
              AppleColors.indigo,
              context.l10n.history,
              MeRoutes.history,
            ),
            link(
              Icons.download_rounded,
              AppleColors.green,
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
            AppleColors.blue,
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
            AppleColors.blue,
            context.l10n.language,
            MeRoutes.language,
            language.label(context.l10n),
          ),
          link(
            Icons.smart_display_outlined,
            AppleColors.orange,
            context.l10n.video,
            MeRoutes.video,
          ),
          link(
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
          link(
            Icons.info_outline_rounded,
            CupertinoColors.systemGrey,
            context.l10n.aboutTsumugi,
            MeRoutes.about,
          ),
        ],
      ),
    ]);
  }

  BloomNativeNode _appearance(BuildContext context, WidgetRef ref) =>
      nativeListPage(context, [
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
      ]);

  BloomNativeNode _language(BuildContext context, WidgetRef ref) =>
      nativeListPage(context, [
        nativeChoices(
          context,
          options: [
            for (final language in AppLanguage.values)
              (language, language.label(context.l10n)),
          ],
          selected: ref.watch(
            appearanceSettingsProvider.select((prefs) => prefs.language),
          ),
          onSelected: ref.read(appearanceSettingsProvider.notifier).setLanguage,
        ),
      ]);

  BloomNativeNode _videoPage(BuildContext context, WidgetRef ref) =>
      nativeListPage(context, [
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
      ]);

  BloomNativeNode _about(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value;
    BloomNativeNode link(String title, String url) => nativeActionRow(
      title: title,
      label: nativeRowLabel(
        context,
        title: title,
        subtitle: _copied == url ? context.l10n.browserFailedCopied : null,
        external: true,
      ),
      onTap: () => _openLink(ref, url),
    );
    return nativeListPage(
      context,
      [
        BloomNativeSection(
          // 标志下方与原来的版面同样留 36。
          margins: const BloomNativeSectionMargins(top: 30),
          footer: context.l10n.licenseShort,
          children: [
            link(context.l10n.sourceRepository, sourceRepositoryUrl),
            link(context.l10n.nativeSources, releasesUrl),
            nativeLinkRow(
              route: MeRoutes.licenses,
              label: nativeRowLabel(
                context,
                title: context.l10n.thirdPartyLicenses,
              ),
            ),
          ],
        ),
      ],
      // 列表里的内容都有卡片底色，标志放在列表上方。
    ).safeAreaBarVertical(
      BloomNativeColumn(
        spacing: 6,
        alignment: BloomNativeAlignment.center,
        children: [
          BloomNativeText(
                'T',
                style: BloomNativeTextStyle.largeTitle,
                bold: true,
                color: AppColors.of(context).onAccent,
              )
              .frame(width: 76, height: 76)
              .background(AppColors.of(context).accent)
              .clip(cornerRadius: 18)
              .accessibility(hidden: true),
          BloomNativeText(
            'Tsumugi',
            style: BloomNativeTextStyle.title2,
            bold: true,
          ),
          BloomNativeText(
            context.l10n.versionLabel(version ?? '…'),
            style: BloomNativeTextStyle.subheadline,
            secondary: true,
          ),
        ],
      ).padding(8).frame(expandWidth: true),
      edge: BloomNativeSafeAreaBarVertical.top,
    );
  }
}
