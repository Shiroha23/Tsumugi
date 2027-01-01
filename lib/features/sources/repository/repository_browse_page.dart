import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
import '../../../shared/ui/cupertino_search_bar.dart';
import '../../../shared/ui/fluent_info_bar.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/repository/providers.dart';
import '../../settings/fluent_settings_page.dart';
import '../labels.dart';
import '../material_source_views.dart';
import '../source_monogram.dart';
import '../sources_routes.dart';
import 'repository_install_dialog.dart';
import '../source_message_box.dart';
import '../../../l10n/l10n.dart';
import 'repositories_page.dart';
import '../../../shared/source_error_text.dart';

/// 浏览一个仓库的源：按类型 / 语言 / NSFW 过滤，安装或更新。
class RepositoryBrowsePage extends ConsumerStatefulWidget {
  const RepositoryBrowsePage({super.key, required this.url});

  /// 仓库地址（[SubscribedRepository.url]）。
  final String url;

  @override
  ConsumerState<RepositoryBrowsePage> createState() =>
      _RepositoryBrowsePageState();
}

class _RepositoryBrowsePageState extends ConsumerState<RepositoryBrowsePage> {
  List<(String, String)> get _parents => [
    (context.l10n.manageSources, SourcesRoutes.manage),
    (context.l10n.ruleRepositories, SourcesRoutes.repositories),
  ];

  MediaType? _type;
  String? _lang;
  bool _hideNsfw = false;
  String _query = '';

  /// iOS 的搜索框。
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// 安卓：顶栏的「筛选」是否展开了输入框。
  bool _filtering = false;

  Future<void> _install(
    SubscribedRepository repo,
    RepositoryEntry entry,
  ) async {
    final result = await showRepositoryInstallDialog(
      context,
      repository: repo,
      entry: entry,
    );
    if (result == RepositoryInstallResult.installed && mounted) {
      showAppSuccess(
        context,
        content: Text(context.l10n.installedVersion(entry.name, entry.version)),
      );
    }
  }

  Widget _entryTile(
    SubscribedRepository repo,
    RepositoryEntry entry,
    InstalledSource? installed,
  ) => _EntryTile(
    entry: entry,
    state: entryState(repo.url, entry, installed),
    installedVersion: installed?.version,
    onInstall: () => _install(repo, entry),
  );

  Widget _buildFluent(
    SubscribedRepository repo,
    Map<String, InstalledSource> installed,
  ) {
    final types = {for (final entry in repo.entries) entry.type};
    final langs = {for (final entry in repo.entries) ?entry.lang}.toList()
      ..sort();
    final type = types.contains(_type) ? _type : null;
    final lang = langs.contains(_lang) ? _lang : null;
    final visible = [
      for (final entry in repo.entries)
        if ((type == null || entry.type == type) &&
            (lang == null || entry.lang == lang) &&
            !(_hideNsfw && entry.nsfw) &&
            entry.name.toLowerCase().contains(_query))
          entry,
    ];
    return FluentSettingsPage(
      parents: _parents,
      section: repo.name,
      actions: [
        AppPageAction.custom(
          SizedBox(
            width: 200,
            child: f.TextBox(
              placeholder: context.l10n.filterSources,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
        ),
      ],
      selector: FluentContentWidth(
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              FluentSelectorBar<Object>(
                segments: [
                  AppSegment(
                    value: context.l10n.all,
                    label: Text(context.l10n.all),
                  ),
                  for (final type in MediaType.values)
                    if (types.contains(type))
                      AppSegment(
                        value: type,
                        label: Text(type.label(context.l10n)),
                      ),
                ],
                selected: type ?? context.l10n.all,
                onChanged: (value) =>
                    setState(() => _type = value is MediaType ? value : null),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (langs.isNotEmpty)
                    SizedBox(
                      width: 160,
                      // 「全部语言」用空串而不是 null：ComboBox 把 null 当作没有选中，
                      // 会显示居中的占位文字，而 WinUI 的选中项靠左。
                      child: AppDropdown<String>(
                        value: lang ?? '',
                        semanticLabel: context.l10n.language,
                        isExpanded: true,
                        overflow: TextOverflow.ellipsis,
                        onChanged: (value) => setState(
                          () => _lang = value == null || value.isEmpty
                              ? null
                              : value,
                        ),
                        items: [
                          AppDropdownItem(
                            value: '',
                            label: context.l10n.allLanguages,
                          ),
                          for (final language in langs)
                            AppDropdownItem(value: language, label: language),
                        ],
                      ),
                    ),
                  f.Checkbox(
                    content: Text(context.l10n.hideNsfw),
                    checked: _hideNsfw,
                    onChanged: (value) =>
                        setState(() => _hideNsfw = value ?? false),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      fill: visible.isEmpty
          ? EmptyState(
              icon: Icons.extension_outlined,
              message: repo.index == null
                  ? context.l10n.repoIndexUnreadableRefresh
                  : context.l10n.noSourcesMatch,
            )
          : null,
      children: [
        if (repo.lastError != null)
          FluentInfoBar(
            severity: f.InfoBarSeverity.error,
            title: context.l10n.lastCheckFailed,
            message: [
              repositoryErrorText(repo, context.l10n),
              if (repo.index != null) context.l10n.showingLastList,
            ].join('\n'),
          ),
        for (final entry in visible)
          _entryTile(repo, entry, installed[entry.id]),
      ],
    );
  }

  /// 安卓（android.md §5.5、画板 A1-7）：芯片筛选，第二行为「隐藏 NSFW」。
  Widget _buildMaterial(
    AsyncValue<List<SubscribedRepository>> repositories,
    SubscribedRepository? repo,
    Map<String, InstalledSource> installed,
  ) {
    final insets = materialPageInsets(context);
    if (repo == null) {
      return AppPage(
        title: context.l10n.repositoryDetails,
        body: switch (repositories) {
          AsyncValue(value: _?) => MaterialStatusView(
            icon: Icons.inventory_2_outlined,
            title: context.l10n.repositoryGone,
          ),
          AsyncValue(:final error?) => MaterialStatusView(
            icon: Icons.error_outline,
            title: context.l10n.repositoriesLoadFailed,
            description: errorText(error, context.l10n),
          ),
          _ => ListView.separated(
            padding: insets.copyWith(top: 84),
            itemCount: 6,
            separatorBuilder: (_, _) => const SizedBox(height: 2),
            itemBuilder: (_, _) =>
                const SkeletonBox(height: 68, radius: 20, card: true),
          ),
        },
      );
    }
    final types = {for (final e in repo.entries) e.type};
    final langs = {for (final e in repo.entries) ?e.lang}.toList()..sort();
    // 刷新后索引里可能不再有所选的类型或语言：视为没有筛选，避免无法清除。
    final type = types.contains(_type) ? _type : null;
    final lang = langs.contains(_lang) ? _lang : null;
    final hasNsfw = repo.entries.any((e) => e.nsfw);
    final visible = [
      for (final e in repo.entries)
        if ((type == null || e.type == type) &&
            (lang == null || e.lang == lang) &&
            !(_hideNsfw && e.nsfw) &&
            e.name.toLowerCase().contains(_query))
          e,
    ];
    final host = Uri.tryParse(repo.url)?.host;
    return AppPage(
      title: repo.name,
      subtitle: host == null || host.isEmpty ? null : host,
      actions: [
        AppPageAction(
          label: _filtering ? context.l10n.closeFilter : context.l10n.filter,
          icon: _filtering ? Icons.close : Icons.search,
          onPressed: () => setState(() {
            _filtering = !_filtering;
            _query = '';
          }),
        ),
      ],
      body: CustomScrollView(
        slivers: [
          if (_filtering)
            SliverPadding(
              padding: insets.copyWith(bottom: 10),
              sliver: SliverToBoxAdapter(
                child: AppTextField(
                  key: const ValueKey('repository-filter'),
                  autofocus: true,
                  labelText: context.l10n.filterSources,
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: insets,
              child: Row(
                spacing: 8,
                children: [
                  for (final t in [
                    null,
                    ...MediaType.values.where(types.contains),
                  ])
                    AppChoiceChip(
                      label: Text(t?.label(context.l10n) ?? context.l10n.all),
                      selected: type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                  if (langs.isNotEmpty)
                    AppMenuChip<String>(
                      label: lang ?? context.l10n.allLanguages,
                      selected: lang != null,
                      items: [
                        AppMenuItem(
                          value: '',
                          label: context.l10n.allLanguages,
                        ),
                        for (final l in langs) AppMenuItem(value: l, label: l),
                      ],
                      onSelected: (value) =>
                          setState(() => _lang = value.isEmpty ? null : value),
                    ),
                ],
              ),
            ),
          ),
          if (hasNsfw || _hideNsfw)
            SliverPadding(
              padding: insets,
              sliver: SliverToBoxAdapter(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppFilterChip(
                    label: Text(context.l10n.hideNsfw),
                    selected: _hideNsfw,
                    onSelected: (v) => setState(() => _hideNsfw = v),
                  ),
                ),
              ),
            ),
          if (repo.lastError != null)
            SliverPadding(
              padding: insets.copyWith(top: 10),
              sliver: SliverToBoxAdapter(
                child: SourceMessageBox(
                  messages: [
                    context.l10n.lastCheckFailedReason(
                      repositoryErrorText(repo, context.l10n),
                    ),
                    if (repo.index != null) context.l10n.showingLastList,
                  ],
                  error: true,
                ),
              ),
            ),
          if (visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: MaterialStatusView(
                icon: Icons.extension_outlined,
                title: repo.index == null
                    ? context.l10n.repoIndexUnreadable
                    : context.l10n.noSourcesMatch,
                description: repo.index == null
                    ? context.l10n.repoIndexUnreadableHint
                    : null,
                top: 48,
              ),
            )
          else
            SliverPadding(
              padding: insets.copyWith(top: 10, bottom: 24),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, i) => AppGroupItem(
                  index: i,
                  count: visible.length,
                  child: _entryTile(repo, visible[i], installed[visible[i].id]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// iOS（ios.md §5.10、画板 10）：条件收在右上的菜单里，分组标题写出当前条件。
  Widget _buildCupertino(
    AsyncValue<List<SubscribedRepository>> repositories,
    SubscribedRepository? repo,
    Map<String, InstalledSource> installed,
  ) {
    if (repo == null) {
      return CupertinoGroupedPage.slivers(
        title: context.l10n.repositoryDetails,
        top: CupertinoGroup.titledGap,
        status: switch (repositories) {
          AsyncValue(value: _?) => CupertinoStatusView(
            icon: Icons.inventory_2_outlined,
            title: context.l10n.repositoryGone,
          ),
          AsyncValue(:final error?) => CupertinoStatusView(
            icon: Icons.error_outline_rounded,
            title: context.l10n.repositoriesLoadFailed,
            description: errorText(error, context.l10n),
          ),
          _ => null,
        },
        slivers: const [
          SliverToBoxAdapter(
            child: CupertinoSkeletonGroup(
              leading: Size(32, 32),
              leadingRadius: 8,
            ),
          ),
        ],
      );
    }
    final types = {for (final e in repo.entries) e.type};
    final langs = {for (final e in repo.entries) ?e.lang}.toList()..sort();
    // 刷新后索引里可能不再有所选的类型或语言：视为没有筛选，避免无法清除。
    final type = types.contains(_type) ? _type : null;
    final lang = langs.contains(_lang) ? _lang : null;
    final visible = [
      for (final e in repo.entries)
        if ((type == null || e.type == type) &&
            (lang == null || e.lang == lang) &&
            !(_hideNsfw && e.nsfw) &&
            e.name.toLowerCase().contains(_query))
          e,
    ];
    AppMenuItem<VoidCallback> item(
      String label,
      bool selected,
      VoidCallback change, {
      bool divider = false,
    }) => AppMenuItem(
      value: () => setState(change),
      label: label,
      selected: selected,
      dividerBefore: divider,
    );
    return CupertinoGroupedPage.slivers(
      title: repo.name,
      top: repo.lastError == null
          ? CupertinoGroup.titledGap
          : CupertinoGroup.gap,
      gap: CupertinoGroup.titledGap,
      listSearch: repo.entries.isEmpty
          ? null
          : CupertinoListSearch(
              key: const ValueKey('repository-filter'),
              controller: _text,
              hintText: context.l10n.searchThisRepository,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
      actions: [
        if (repo.entries.isNotEmpty)
          AppPageAction.bar(
            AppBarItem(
              label: context.l10n.filter,
              icon: Icons.filter_list_rounded,
              menu: [
                item(context.l10n.allTypes, type == null, () => _type = null),
                for (final t in MediaType.values)
                  if (types.contains(t))
                    item(t.label(context.l10n), type == t, () => _type = t),
                if (langs.isNotEmpty)
                  item(
                    context.l10n.allLanguages,
                    lang == null,
                    () => _lang = null,
                    divider: true,
                  ),
                for (final l in langs) item(l, lang == l, () => _lang = l),
                item(
                  context.l10n.hideNsfw,
                  _hideNsfw,
                  () => _hideNsfw = !_hideNsfw,
                  divider: true,
                ),
              ],
            ),
          ),
      ],
      slivers: [
        if (repo.lastError != null)
          SliverToBoxAdapter(
            child: CupertinoGroup(
              footer: repo.index == null ? null : context.l10n.showingLastList,
              children: [
                CupertinoGroupRow(
                  leading: Icon(
                    Icons.warning_rounded,
                    size: 22,
                    color: AppleColors.orange.resolveFrom(context),
                  ),
                  title: Text(context.l10n.lastCheckFailed),
                  subtitle: Text(repositoryErrorText(repo, context.l10n)),
                ),
              ],
            ),
          ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: CupertinoStatusView(
              icon: Icons.extension_outlined,
              title: repo.index == null
                  ? context.l10n.repoIndexUnreadable
                  : context.l10n.noSourcesMatch,
              description: repo.index == null
                  ? context.l10n.repoIndexUnreadableHint
                  : null,
              top: 64,
            ),
          )
        else
          CupertinoSliverGroup(
            title: [
              context.l10n.sourceCount(visible.length),
              ?type?.label(context.l10n),
              ?lang,
              if (_hideNsfw) context.l10n.hideNsfw,
            ].join(' · '),
            itemCount: visible.length,
            itemBuilder: (context, i) =>
                _entryTile(repo, visible[i], installed[visible[i].id]),
          ),
      ],
    );
  }

  static const _skeleton = SkeletonTile(
    leading: SkeletonBox(width: 24, height: 24, radius: 6),
    subtitleLines: 1,
    trailing: SkeletonBox(width: 56, height: 36, radius: 10),
  );

  @override
  Widget build(BuildContext context) {
    final repositories = ref.watch(subscribedRepositoriesProvider);
    final repos = repositories.value;
    final installed = {
      for (final s
          in ref.watch(installedSourcesProvider()).value ??
              const <InstalledSource>[])
        s.id: s,
    };
    final repo = repos?.where((r) => r.url == widget.url).firstOrNull;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      if (repo != null) return _buildFluent(repo, installed);
      return FluentSettingsPage(
        parents: _parents,
        section: context.l10n.repositoryDetails,
        children: [
          if (repositories.error case final error?)
            EmptyState(
              icon: Icons.error_outline,
              message: context.l10n.repositoriesLoadFailedReason(error),
            )
          else if (repos == null)
            for (var i = 0; i < 4; i++) _skeleton
          else
            EmptyState(
              icon: f.WindowsIcons.package,
              message: context.l10n.repositoryGone,
            ),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _buildMaterial(repositories, repo, installed);
    }
    return _buildCupertino(repositories, repo, installed);
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.state,
    required this.installedVersion,
    required this.onInstall,
  });

  final RepositoryEntry entry;
  final RepositoryEntryState state;
  final String? installedVersion;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final subtitle = [
      state == RepositoryEntryState.updateAvailable
          ? 'v$installedVersion → v${e.version}'
          : 'v${e.version}',
      e.type.label(context.l10n),
      ?e.lang,
      if (e.nsfw) 'NSFW',
      if (state == RepositoryEntryState.otherOrigin)
        context.l10n.installedElsewhere,
      if (state == RepositoryEntryState.needsClientUpdate)
        context.l10n.needsAppUpdate,
    ].join(' · ');
    final Widget trailing = switch (state) {
      RepositoryEntryState.notInstalled => AppButton(
        variant: AppButtonVariant.secondary,
        onPressed: onInstall,
        child: Text(context.l10n.install),
      ),
      RepositoryEntryState.updateAvailable => AppButton(
        onPressed: onInstall,
        child: Text(context.l10n.update),
      ),
      RepositoryEntryState.installed => AppButton(
        variant: AppButtonVariant.text,
        onPressed: null,
        child: Text(context.l10n.installed),
      ),
      RepositoryEntryState.otherOrigin ||
      RepositoryEntryState.needsClientUpdate => AppButton(
        variant: AppButtonVariant.text,
        onPressed: null,
        child: Text(context.l10n.unavailable),
      ),
    };
    final key = ValueKey('repo-entry-${e.id}');
    final title = Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    final description = Text(
      subtitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentCardRow(
        key: key,
        height: 60,
        leading: FluentSourceIcon(e.name, size: 20),
        title: title,
        subtitle: description,
        trailing: trailing,
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialSourceRow(
        key: key,
        name: e.name,
        subtitle: state == RepositoryEntryState.needsClientUpdate
            ? context.l10n.needsNewerApp
            : subtitle,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        trailing: trailing,
      );
    }
    final action = switch (state) {
      RepositoryEntryState.notInstalled => (
        CupertinoActionStyle.tinted,
        context.l10n.install,
      ),
      RepositoryEntryState.updateAvailable => (
        CupertinoActionStyle.filled,
        context.l10n.update,
      ),
      _ => null,
    };
    return CupertinoGroupRow(
      key: key,
      // 状态文字与胶囊按钮里的文字对齐。
      trailingInset: action == null ? CupertinoGroup.inset + 14 : null,
      leading: SourceMonogram(name: e.name, size: 32),
      title: title,
      subtitle: state == RepositoryEntryState.needsClientUpdate
          ? Text(context.l10n.needsNewerApp)
          : description,
      trailing: action == null
          ? Text(
              state == RepositoryEntryState.installed
                  ? context.l10n.installed
                  : context.l10n.unavailable,
              style: TextStyle(
                fontSize: 15,
                height: 20 / 15,
                fontWeight: systemWeight(context, FontWeight.w600),
                color: AppColors.of(context).textSecondary,
              ),
            )
          : CupertinoActionButton(
              style: action.$1,
              label: action.$2,
              onPressed: onInstall,
            ),
    );
  }
}
