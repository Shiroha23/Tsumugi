import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/native/native_bar.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/repository/providers.dart';
import '../explore/explore_controller.dart';
import '../explore/explore_preferences.dart';
import '../source_home/source_home_routes.dart';
import 'import_source_dialog.dart';
import 'labels.dart';
import 'repository/native_repositories.dart';
import 'sources_page.dart' show NativeManageSources, NativeSortSources;
import 'sources_routes.dart';

/// 「源」（docs/design/ios.md §13）：可逛的源排成图块，只支持搜索的源收在末尾一行。
class NativeSourcesPage extends NativeStackPage {
  static const _searchOnlyRoute = '${SourcesRoutes.launcher}/search-only';
  static const _sortRoute = '${SourcesRoutes.manage}/sort';

  late final _manage = NativeManageSources(
    onRepositories: () => push(SourcesRoutes.repositories),
    onSort: () => push(_sortRoute),
  )..onChanged = _changed;
  late final _sort = NativeSortSources()..onChanged = _changed;
  late final _repositories = NativeRepositories(
    onOpen: (repo) {
      _browse.show(repo.url);
      _repositoryName = repo.name;
      push(SourcesRoutes.repositoryBrowse);
    },
  )..onChanged = _changed;
  late final _browse = NativeRepositoryBrowse()..onChanged = _changed;
  String _repositoryName = '';

  void _changed() => onChanged();

  static int _updates(WidgetRef ref) => ref
      .watch(sourceRepositoryStatusProvider)
      .values
      .whereType<SourceUpdateAvailable>()
      .length;

  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) =>
      switch (path.lastOrNull) {
        null => [
          [
            NativeBarItem(
              label: switch (_updates(ref)) {
                0 => context.l10n.manageSources,
                final count => context.l10n.manageSourcesUpdates(count),
              },
              text: context.l10n.manage,
              badge: _updates(ref),
              onPressed: () => push(SourcesRoutes.manage),
            ),
          ],
        ],
        SourcesRoutes.manage => _manage.bar(context, ref),
        SourcesRoutes.repositories => _repositories.bar(context, ref),
        SourcesRoutes.repositoryBrowse => _browse.bar(context, ref),
        _ => const [],
      };

  @override
  String? barTitle(BuildContext context) =>
      rootBarTitle(context, context.l10n.sources);

  @override
  NativeListSearch? search(BuildContext context, WidgetRef ref) =>
      path.lastOrNull == SourcesRoutes.repositoryBrowse
      ? _browse.search(context, ref)
      : null;

  @override
  void dispose() {
    _browse.dispose();
    super.dispose();
  }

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
    final loading =
        !launchable.hasValue || !searchOnly.hasValue || !preferences.hasValue;
    final width = nativeContentWidth(context);
    final plain = searchOnly.value ?? const <InstalledSource>[];
    return stack(
      // 键固定不变：系统在键变化时会退回第一页。
      destinations: {
        SourcesRoutes.manage: (
          context.l10n.manageSources,
          () => _manage.build(context, ref),
        ),
        _sortRoute: (context.l10n.sort, () => _sort.build(context, ref)),
        SourcesRoutes.repositories: (
          context.l10n.ruleRepositories,
          () => _repositories.build(context, ref),
        ),
        SourcesRoutes.repositoryBrowse: (
          NativeBarActions.fitTitle(context, _repositoryName, 1),
          () => _browse.build(context, ref),
        ),
        _searchOnlyRoute: (
          context.l10n.searchOnly,
          () => _searchOnly(context, plain),
        ),
      },
      root: titled(
        context,
        context.l10n.sources,
        barRow: true,
        wrap: (page) => BloomNativeRefreshable(
          isRefreshing: _refreshing,
          onRefreshingChanged: (value) {
            if (value && !_refreshing) _refresh(ref).ignore();
          },
          child: page,
        ),
        children: loading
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
    );
  }

  /// 页面里的一行卡片，进入下级页。
  BloomNativeNode _card(
    BuildContext context,
    String route, {
    required String title,
    String? subtitle,
    String? value,
  }) => BloomNativeButton(
    key: route,
    label: title,
    style: BloomNativeButtonStyle.plain,
    onPressed: () => push(route),
    // 上下 12，左右 16；包里的内边距四边只能相同。
    child: BloomNativeRow(
      spacing: 0,
      children: [
        BloomNativeSpacer(minLength: 0).frame(width: 4, height: 0),
        nativeRowLabel(
          context,
          title: title,
          subtitle: subtitle,
          value: value,
          chevron: true,
        ),
        BloomNativeSpacer(minLength: 0).frame(width: 4, height: 0),
      ],
    ).padding(12).background(AppColors.of(context).card).clip(cornerRadius: 12),
  );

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
          systemImage: 'square.stack.3d.up',
          actions: BloomNativeColumn(
            alignment: BloomNativeAlignment.center,
            children: [
              nativeImportMenu(context),
              BloomNativeButton(
                label: context.l10n.browseRepositories,
                style: BloomNativeButtonStyle.automatic,
                onPressed: () => push(SourcesRoutes.repositories),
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
          // 与上面的分段控件相距 20，与下面的卡片相距 24。
          BloomNativeColumn(
            spacing: 0,
            children: [
              BloomNativeSpacer(minLength: 0).frame(height: 4),
              BloomNativeLazyGrid(
                count: columns,
                spacing: 16,
                children: [for (final source in tiles) _tile(context, source)],
              ),
              BloomNativeSpacer(minLength: 0).frame(height: 8),
            ],
          ),
        ),
      if (plain.isNotEmpty)
        nativeInset(
          width,
          _card(
            context,
            _searchOnlyRoute,
            title: context.l10n.searchOnly,
            subtitle: context.l10n.searchOnlyHint,
            value: '${plain.length}',
          ),
        ),
    ];
  }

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
            nativeMonogram(context, source.name, 64),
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
  ) => nativeListPage(context, [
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
  ]);
}

/// 「导入源」菜单按钮，内容与 Flutter 页面相同。
BloomNativeNode nativeImportMenu(BuildContext context) => BloomNativeMenu(
  label: context.l10n.importSource,
  icon: 'plus',
  children: nativeImportItems(context),
);

/// 「导入源」菜单的各项。
List<BloomNativeNode> nativeImportItems(BuildContext context) => [
  for (final item in importSourceMenu(context))
    BloomNativeButton(
      key: item.label,
      label: item.label,
      style: BloomNativeButtonStyle.automatic,
      onPressed: item.value,
    ),
];
