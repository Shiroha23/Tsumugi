import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/repository/providers.dart';
import '../../settings/fluent_settings_page.dart';
import '../labels.dart';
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
    if (repos == null) {
      return AppPage(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  AppChoiceChip(
                    label: const Text('全部'),
                    selected: true,
                    onSelected: null,
                  ),
                  AppFilterChip(
                    label: const Text('隐藏 NSFW'),
                    selected: _hideNsfw,
                    onSelected: null,
                  ),
                ],
              ),
            ),
            const AppDivider(),
            const Expanded(child: SkeletonList(tile: _skeleton)),
          ],
        ),
      );
    }
    if (repo == null) {
      return AppPage(
        body: const EmptyState(
          icon: Icons.inventory_2_outlined,
          message: '仓库已退订',
        ),
      );
    }
    final langs = {for (final e in repo.entries) ?e.lang}.toList()..sort();
    final types = {for (final e in repo.entries) e.type};
    // 刷新后索引里可能不再有所选语言：视为“全部语言”，避免无法清除的筛选。
    final lang = langs.contains(_lang) ? _lang : null;
    final visible = [
      for (final e in repo.entries)
        if ((_type == null || e.type == _type) &&
            (lang == null || e.lang == lang) &&
            !(_hideNsfw && e.nsfw))
          e,
    ];

    return AppPage(
      title: repo.name,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (repo.lastError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SourceMessageBox(
                messages: [
                  '上次检查失败：${repo.lastErrorMessage ?? repo.lastError!.name}',
                  if (repo.index != null) '以下为上次成功取得的列表。',
                ],
                error: true,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppChoiceChip(
                  label: const Text('全部'),
                  selected: _type == null,
                  onSelected: (_) => setState(() => _type = null),
                ),
                for (final t in MediaType.values)
                  if (types.contains(t))
                    AppChoiceChip(
                      label: Text(t.label),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                if (langs.isNotEmpty)
                  AppDropdown<String?>(
                    value: lang,
                    hint: const Text('全部语言'),
                    onChanged: (v) => setState(() => _lang = v),
                    items: [
                      const AppDropdownItem(value: null, label: '全部语言'),
                      for (final l in langs)
                        AppDropdownItem(value: l, label: l),
                    ],
                  ),
                AppFilterChip(
                  label: const Text('隐藏 NSFW'),
                  selected: _hideNsfw,
                  onSelected: (v) => setState(() => _hideNsfw = v),
                ),
              ],
            ),
          ),
          const AppDivider(),
          Expanded(
            child: visible.isEmpty
                ? EmptyState(
                    icon: Icons.extension_outlined,
                    message: repo.index == null ? '无法读取该仓库的索引，请刷新' : '没有符合条件的源',
                  )
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final e = visible[i];
                      return _entryTile(repo, e, installed[e.id]);
                    },
                  ),
          ),
        ],
      ),
    );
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
    return AppListTile(
      key: key,
      leading: Icon(e.type.icon),
      title: title,
      subtitle: description,
      trailing: trailing,
    );
  }
}
