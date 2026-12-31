import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/widgets/app_route_page.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/repository/providers.dart';
import '../explore/explore_controller.dart';
import '../explore/explore_preferences.dart';
import '../library/native_library.dart' show nativeImportMenu;
import '../source_home/source_home_routes.dart';
import 'labels.dart';
import 'repository/repositories_page.dart';
import 'sources_routes.dart';

/// 「源」（docs/design/ios.md §13）：可逛的源排成图块，只支持搜索的源收在末尾一行。
class NativeSourcesPage extends NativePage {
  bool _refreshing = false;

  Future<void> _refresh(WidgetRef ref) async {
    update(() => _refreshing = true);
    try {
      await Future.wait([
        ref.refresh(exploreSourcesProvider.future),
        ref.refresh(searchOnlySourcesProvider.future),
      ]);
    } on Object {
      // 页面按 provider 的状态显示。
    }
    if (ref.context.mounted) update(() => _refreshing = false);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final launchable = ref.watch(exploreSourcesProvider);
    final searchOnly = ref.watch(searchOnlySourcesProvider);
    final preferences = ref.watch(exploreSettingsProvider);
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .length;
    final loading =
        !launchable.hasValue || !searchOnly.hasValue || !preferences.hasValue;
    final width = nativeContentWidth(context);
    return BloomNativeNavigation(
      title: context.l10n.sources,
      trailing: BloomNativeButton(
        label: updates > 0
            ? '${context.l10n.manage} ($updates)'
            : context.l10n.manage,
        style: BloomNativeButtonStyle.automatic,
        onPressed: () => context.push(SourcesRoutes.manage),
      ),
      child: BloomNativeRefreshable(
        isRefreshing: _refreshing,
        onRefreshingChanged: (value) {
          if (value && !_refreshing) _refresh(ref).ignore();
        },
        child: nativeScrollPage(
          loading
              ? [BloomNativeProgress()]
              : _content(
                  context,
                  ref,
                  launchable.value!,
                  searchOnly.value!,
                  preferences.value!,
                  width,
                ),
        ),
      ),
    );
  }

  List<BloomNativeNode> _content(
    BuildContext context,
    WidgetRef ref,
    List<InstalledSource> launchable,
    List<InstalledSource> searchOnly,
    ExplorePreferences preferences,
    double width,
  ) {
    if (launchable.isEmpty && searchOnly.isEmpty) {
      return [
        BloomNativeContentUnavailable(
          title: context.l10n.noEnabledSources,
          description: context.l10n.noEnabledSourcesInstall,
          systemImage: 'puzzlepiece.extension',
          actions: BloomNativeColumn(
            alignment: BloomNativeAlignment.center,
            children: [
              nativeImportMenu(context),
              BloomNativeButton(
                label: context.l10n.browseRepositories,
                style: BloomNativeButtonStyle.automatic,
                onPressed: () => Navigator.of(context).push(
                  AppPageRoute<void>.imperative(
                    builder: (_) => const RepositoriesPage(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final types = {
      for (final source in launchable) source.type,
      for (final source in searchOnly) source.type,
    };
    final selected = types.contains(preferences.type) ? preferences.type : null;
    bool matches(InstalledSource s) => selected == null || s.type == selected;
    final tiles = orderExploreSources(
      launchable.where(matches).toList(),
      preferences.recent,
    );
    final plain = searchOnly.where(matches).toList();
    // 每列至少 96，手机竖屏为 4 列；字号放大后减少列数。
    final column = math.max(96.0, MediaQuery.textScalerOf(context).scale(56));
    final columns = math.max(
      column > 96 ? 2 : 4,
      ((width + 8) / (column + 8)).floor(),
    );
    return [
      if (types.length > 1)
        nativeInset(
          width,
          nativeSegments<MediaType?>(
            label: context.l10n.sources,
            options: [
              (null, context.l10n.all),
              for (final type in MediaType.values.where(types.contains))
                (type, type.label(context.l10n)),
            ],
            selected: selected,
            onSelected: (type) => ref
                .read(exploreSettingsProvider.notifier)
                .change((p) => p.withType(type)),
          ),
        ),
      if (tiles.isEmpty)
        BloomNativeContentUnavailable(
          title: selected == null
              ? context.l10n.noBrowsableSources
              : context.l10n.noBrowsableSourcesOfType,
          systemImage: 'line.3.horizontal.decrease',
        )
      else
        nativeInset(
          width,
          BloomNativeLazyGrid(
            count: columns,
            spacing: 16,
            children: [for (final source in tiles) _tile(context, source)],
          ),
        ),
      if (plain.isNotEmpty)
        nativeInset(
          width,
          BloomNativeNavigationLink(
            label:
                nativeRowLabel(
                      context,
                      title: context.l10n.searchOnly,
                      subtitle: context.l10n.searchOnlyHint,
                      value: '${plain.length}',
                      chevron: true,
                    )
                    .padding(16)
                    .background(AppColors.of(context).card)
                    .clip(cornerRadius: 26),
            destination: _searchOnly(
              context,
              plain,
            ).navigationTitle(context.l10n.searchOnly, largeTitle: false),
          ),
        ),
    ];
  }

  static String _initial(String name) =>
      name.trim().isEmpty ? '?' : name.trim().characters.first;

  BloomNativeNode _monogram(
    BuildContext context,
    String name,
    double size,
    Color background,
  ) =>
      BloomNativeText(
            _initial(name),
            style: size > 48
                ? BloomNativeTextStyle.title
                : BloomNativeTextStyle.subheadline,
            bold: true,
            color: AppColors.of(context).accent,
          )
          .frame(width: size, height: size)
          .background(background)
          .clip(cornerRadius: size / 4);

  BloomNativeNode _tile(BuildContext context, InstalledSource source) =>
      BloomNativeButton(
        key: source.id,
        label: source.name,
        style: BloomNativeButtonStyle.plain,
        onPressed: () => context.push(SourceHomeRoutes.path(source.id)),
        child: BloomNativeColumn(
          spacing: 6,
          alignment: BloomNativeAlignment.center,
          children: [
            _monogram(context, source.name, 64, AppColors.of(context).card),
            BloomNativeText(
              source.name,
              style: BloomNativeTextStyle.footnote,
              maxLines: 1,
            ),
          ],
        ).frame(expandWidth: true),
      );

  BloomNativeNode _searchOnly(
    BuildContext context,
    List<InstalledSource> sources,
  ) => BloomNativeList(
    children: [
      BloomNativeSection(
        children: [
          for (final source in sources)
            nativeActionRow(
              title: source.name,
              label: nativeRowLabel(
                context,
                title: source.name,
                value: source.type.label(context.l10n),
                chevron: true,
              ),
              onTap: () => context.push(SourceHomeRoutes.path(source.id)),
            ),
        ],
      ),
    ],
  );
}
