import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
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
  static const _parents = [
    ('源管理', SourcesRoutes.manage),
    ('规则仓库', SourcesRoutes.repositories),
  ];

  MediaType? _type;
  String? _lang;
  bool _hideNsfw = false;
  String _query = '';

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
      showAppMessage(
        context,
        replace: true,
        content: Text('已安装「${entry.name}」${entry.version}'),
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
              placeholder: '筛选源',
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
                  const AppSegment(value: '全部', label: Text('全部')),
                  for (final type in MediaType.values)
                    if (types.contains(type))
                      AppSegment(value: type, label: Text(type.label)),
                ],
                selected: type ?? '全部',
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
                        semanticLabel: '语言',
                        isExpanded: true,
                        overflow: TextOverflow.ellipsis,
                        onChanged: (value) => setState(
                          () => _lang = value == null || value.isEmpty
                              ? null
                              : value,
                        ),
                        items: [
                          const AppDropdownItem(value: '', label: '全部语言'),
                          for (final language in langs)
                            AppDropdownItem(value: language, label: language),
                        ],
                      ),
                    ),
                  f.Checkbox(
                    content: const Text('隐藏 NSFW'),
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
              message: repo.index == null ? '无法读取该仓库的索引，请刷新' : '没有符合条件的源',
            )
          : null,
      children: [
        if (repo.lastError case final error?)
          f.InfoBar(
            severity: f.InfoBarSeverity.error,
            title: const Text('上次检查失败'),
            content: Text(
              [
                repo.lastErrorMessage ?? error.name,
                if (repo.index != null) '以下为上次成功取得的列表。',
              ].join('\n'),
            ),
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
        title: '仓库详情',
        body: switch (repositories) {
          AsyncValue(value: _?) => const MaterialStatusView(
            icon: Icons.inventory_2_outlined,
            title: '仓库已退订',
          ),
          AsyncValue(:final error?) => MaterialStatusView(
            icon: Icons.error_outline,
            title: '读取仓库失败',
            description: '$error',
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
          label: _filtering ? '关闭筛选' : '筛选',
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
                  labelText: '筛选源',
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
                      label: Text(t?.label ?? '全部'),
                      selected: type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                  if (langs.isNotEmpty)
                    AppMenuChip<String>(
                      label: lang ?? '全部语言',
                      selected: lang != null,
                      items: [
                        const AppMenuItem(value: '', label: '全部语言'),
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
                    label: const Text('隐藏 NSFW'),
                    selected: _hideNsfw,
                    onSelected: (v) => setState(() => _hideNsfw = v),
                  ),
                ),
              ),
            ),
          if (repo.lastError case final error?)
            SliverPadding(
              padding: insets.copyWith(top: 10),
              sliver: SliverToBoxAdapter(
                child: SourceMessageBox(
                  messages: [
                    '上次检查失败：${repo.lastErrorMessage ?? error.name}',
                    if (repo.index != null) '以下为上次成功取得的列表。',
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
                title: repo.index == null ? '无法读取该仓库的索引' : '没有符合条件的源',
                description: repo.index == null ? '返回「规则仓库」检查更新后重试。' : null,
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
        title: '仓库详情',
        status: switch (repositories) {
          AsyncValue(value: _?) => const CupertinoStatusView(
            icon: Icons.inventory_2_outlined,
            title: '仓库已退订',
          ),
          AsyncValue(:final error?) => CupertinoStatusView(
            icon: Icons.error_outline_rounded,
            title: '读取仓库失败',
            description: '$error',
            screenTop: 270,
          ),
          _ => null,
        },
        slivers: const [
          SliverToBoxAdapter(
            child: CupertinoSkeletonGroup(
              rowHeight: 60,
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
      gap: 12,
      actions: [
        if (repo.entries.isNotEmpty)
          AppPageAction.custom(
            AppMenuButton<VoidCallback>(
              tooltip: '筛选',
              icon: const Icon(Icons.filter_list_rounded),
              onSelected: (change) => change(),
              items: [
                item('全部类型', type == null, () => _type = null),
                for (final t in MediaType.values)
                  if (types.contains(t))
                    item(t.label, type == t, () => _type = t),
                if (langs.isNotEmpty)
                  item('全部语言', lang == null, () => _lang = null, divider: true),
                for (final l in langs) item(l, lang == l, () => _lang = l),
                item(
                  '隐藏 NSFW',
                  _hideNsfw,
                  () => _hideNsfw = !_hideNsfw,
                  divider: true,
                ),
              ],
            ),
          ),
      ],
      slivers: [
        if (repo.lastError case final error?)
          SliverToBoxAdapter(
            child: CupertinoGroup(
              footer: repo.index == null ? null : '以下为上次成功取得的列表。',
              children: [
                CupertinoGroupRow(
                  leading: Icon(
                    Icons.warning_rounded,
                    size: 22,
                    color: AppleColors.orange.resolveFrom(context),
                  ),
                  title: const Text('上次检查失败'),
                  subtitle: Text(repo.lastErrorMessage ?? error.name),
                ),
              ],
            ),
          ),
        if (repo.entries.isNotEmpty)
          SliverToBoxAdapter(
            child: AppTextField(
              key: const ValueKey('repository-filter'),
              hintText: '在此仓库中搜索',
              prefix: const Icon(Icons.search_rounded),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: CupertinoStatusView(
              icon: Icons.extension_outlined,
              title: repo.index == null ? '无法读取该仓库的索引' : '没有符合条件的源',
              description: repo.index == null ? '返回「规则仓库」检查更新后重试。' : null,
              top: 64,
            ),
          )
        else
          CupertinoSliverGroup(
            title: [
              '${visible.length} 个源',
              ?type?.label,
              ?lang,
              if (_hideNsfw) '隐藏 NSFW',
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
        section: '仓库详情',
        children: [
          if (repositories.error case final error?)
            EmptyState(icon: Icons.error_outline, message: '读取仓库失败：$error')
          else if (repos == null)
            for (var i = 0; i < 4; i++) _skeleton
          else
            const EmptyState(icon: f.WindowsIcons.package, message: '仓库已退订'),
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
      e.type.label,
      ?e.lang,
      if (e.nsfw) 'NSFW',
      if (state == RepositoryEntryState.otherOrigin) '已从其他来源安装',
      if (state == RepositoryEntryState.needsClientUpdate) '需要更新客户端',
    ].join(' · ');
    final Widget trailing = switch (state) {
      RepositoryEntryState.notInstalled => AppButton(
        variant: AppButtonVariant.secondary,
        onPressed: onInstall,
        child: const Text('安装'),
      ),
      RepositoryEntryState.updateAvailable => AppButton(
        onPressed: onInstall,
        child: const Text('更新'),
      ),
      RepositoryEntryState.installed => const AppButton(
        variant: AppButtonVariant.text,
        onPressed: null,
        child: Text('已安装'),
      ),
      RepositoryEntryState.otherOrigin ||
      RepositoryEntryState.needsClientUpdate => const AppButton(
        variant: AppButtonVariant.text,
        onPressed: null,
        child: Text('不可用'),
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
            ? '需要更新的客户端'
            : subtitle,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        trailing: trailing,
      );
    }
    final action = switch (state) {
      RepositoryEntryState.notInstalled => (CupertinoActionStyle.tinted, '安装'),
      RepositoryEntryState.updateAvailable => (
        CupertinoActionStyle.filled,
        '更新',
      ),
      _ => null,
    };
    return CupertinoGroupRow(
      key: key,
      minHeight: 60,
      // 状态文字与胶囊按钮里的文字对齐。
      trailingInset: action == null ? 30 : 16,
      leading: SourceMonogram(name: e.name, size: 32),
      title: title,
      subtitle: state == RepositoryEntryState.needsClientUpdate
          ? const Text('需要更新的客户端')
          : description,
      trailing: action == null
          ? Text(
              state == RepositoryEntryState.installed ? '已安装' : '不可用',
              style: TextStyle(
                fontSize: 15,
                height: 20 / 15,
                fontWeight: FontWeight.w600,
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
