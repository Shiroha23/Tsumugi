import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/widgets/window_class.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/app_route_page.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/fluent_selector_transition.dart';
import '../../shared/widgets/skeleton.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/repository/providers.dart';
import '../../sources/session/source_sessions.dart';
import '../source_home/source_home_routes.dart';
import 'cleared_sessions.dart';
import 'import_source_dialog.dart';
import 'labels.dart';
import 'repository/repositories_page.dart';
import 'repository/repository_install_dialog.dart';
import 'material_source_sort_page.dart';
import 'material_source_views.dart';
import 'source_actions.dart';
import 'source_monogram.dart';
import 'sources_routes.dart';

/// 源管理（`/sources/manage`，architecture §4.7）：导入、规则仓库、启用、排序、更新与源操作。
class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const AppMessageScope(child: _SourcesView());
}

class _SourcesView extends ConsumerStatefulWidget {
  const _SourcesView();

  @override
  ConsumerState<_SourcesView> createState() => _SourcesPageState();
}

class _SourcesPageState extends ConsumerState<_SourcesView> {
  /// 拖动排序后、数据库回推新顺序之前的本地顺序，避免列表闪回。
  final _pendingOrder = <MediaType, List<String>>{};

  /// 排序模式：显示拖动柄、隐藏开关，点行无效。
  var _sorting = false;
  MediaType? _type;
  String _filter = '';

  Future<void> _import() async {
    final installed = await showImportSourceDialog(context);
    if (installed == null || !mounted) return;
    showAppSuccess(context, content: Text('已安装「${installed.name}」'));
  }

  Future<void> _confirmRemove(InstalledSource source) async {
    final deleteDownloads = await _askRemove(source);
    if (deleteDownloads != null) await _remove(source, deleteDownloads);
  }

  /// 确认删除；结果为是否同时删除下载，取消时为 null。
  Future<bool?> _askRemove(InstalledSource source) async {
    final downloads = ref.read(downloadManagerProvider);
    final hasDownloads = await downloads.repository.hasSource(source.id);
    if (!mounted) return null;
    var deleteDownloads = false;
    final question = '确定删除「${source.name}」吗？此操作不可撤销。';
    final message = Text(question);
    // iOS 的警告框只放文字和按钮，两种删法各一个按钮（ios.md §4.7）。
    if (hasDownloads &&
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return showAppDialog<bool>(
        context: context,
        title: const Text('删除源'),
        content: Text('$question保留的下载仍可离线阅读。'),
        actions: [
          AppDialogAction(
            label: '删除源，保留下载',
            onPressed: () => false,
            isDestructive: true,
          ),
          AppDialogAction(
            label: '删除源和下载',
            onPressed: () => true,
            isDestructive: true,
          ),
          AppDialogAction(label: '取消', onPressed: () => null),
        ],
      );
    }
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('删除源'),
      content: !hasDownloads
          ? message
          : StatefulBuilder(
              builder: (context, setState) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  message,
                  // 默认保留下载（标“源已删除”，仍可离线阅读，architecture §4.5）。
                  AppSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    value: deleteDownloads,
                    onChanged: (v) => setState(() => deleteDownloads = v),
                    title: const Text('同时删除该源的下载'),
                    subtitle: const Text('不勾选则保留，仍可离线阅读'),
                  ),
                ],
              ),
            ),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: '删除',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    return ok == true ? deleteDownloads : null;
  }

  Future<void> _remove(InstalledSource source, bool deleteDownloads) async {
    if (deleteDownloads) {
      await ref.read(downloadManagerProvider).deleteSource(source.id);
    }
    // 先取会话管理器：即使它此前尚未创建，删除也会立即清理该源的 Cookie 文件，
    // 不依赖之后的 registry 推送。
    final sessions = ref.read(sourceSessionsProvider);
    await ref.read(sourceRegistryProvider).remove(source.id);
    sessions.remove(source.id);
  }

  void _openRepositories() {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      context.go(SourcesRoutes.repositories);
    } else {
      Navigator.of(context).push(
        AppPageRoute<void>.imperative(builder: (_) => const RepositoriesPage()),
      );
    }
  }

  Future<void> _update(SourceUpdateAvailable update) async {
    final result = await showRepositoryInstallDialog(
      context,
      repository: update.repository,
      entry: update.entry,
    );
    if (result == RepositoryInstallResult.installed && mounted) {
      showAppSuccess(
        context,
        content: Text('已更新「${update.entry.name}」到 ${update.entry.version}'),
      );
    }
  }

  void _reorder(MediaType type, List<InstalledSource> group, int from, int to) {
    if (from == to) return;
    final ids = [for (final s in group) s.id];
    ids.insert(to, ids.removeAt(from));
    setState(() => _pendingOrder[type] = ids);
    ref.read(sourceRegistryProvider).reorder(ids);
  }

  List<InstalledSource> _ordered(MediaType type, List<InstalledSource> group) {
    final pending = _pendingOrder[type];
    if (pending == null || pending.length != group.length) return group;
    final byId = {for (final s in group) s.id: s};
    if (!pending.every(byId.containsKey)) return group;
    return [for (final id in pending) byId[id]!];
  }

  // --- iOS（ios.md §5.8）---

  /// 左滑确认时是否选了同时删除下载。确认后到行滑走之间列表可能重建，不能放在行里。
  bool _deleteDownloads = false;

  Widget _cupertinoPage(
    AsyncValue<List<InstalledSource>> sources,
    int updates,
  ) {
    final all = sources.value ?? const [];
    final groups = [
      for (final type in MediaType.values)
        (
          type,
          _ordered(type, [
            for (final s in all)
              if (s.type == type) s,
          ]),
        ),
    ].where((g) => g.$2.isNotEmpty).toList();
    return CupertinoGroupedPage.slivers(
      title: '源管理',
      sidebarRoot: true,
      gap: 12,
      onRefresh: () async {
        ref.invalidate(installedSourcesProvider());
        await ref.read(installedSourcesProvider().future);
      },
      actions: [
        AppPageAction.bar(
          AppBarItem(
            onPressed: _openRepositories,
            label: updates > 0 ? '规则仓库，$updates 个可更新' : '规则仓库',
            icon: Icons.inventory_2_outlined,
            badge: updates,
          ),
        ),
        AppPageAction(onPressed: _import, label: '导入源', icon: Icons.add),
      ],
      status: switch (sources) {
        AsyncValue(:final value?) when value.isEmpty => CupertinoStatusView(
          icon: Icons.extension_outlined,
          title: '还没有安装任何源',
          description: '从文件、剪贴板导入源，或从规则仓库安装。',
          actions: [
            CupertinoActionButton(
              style: CupertinoActionStyle.prominent,
              label: '导入源',
              onPressed: _import,
            ),
          ],
        ),
        AsyncValue(value: null, :final error?) => CupertinoStatusView(
          icon: Icons.error_outline_rounded,
          title: '读取已安装的源失败',
          description: '$error',
          screenTop: 270,
        ),
        _ => null,
      },
      slivers: [
        if (!sources.hasValue)
          const SliverToBoxAdapter(
            child: CupertinoSkeletonGroup(
              rowHeight: 64,
              leading: Size(32, 32),
              leadingRadius: 8,
            ),
          )
        else
          for (final (i, (type, group)) in groups.indexed)
            CupertinoSliverGroup(
              title: type.label,
              footer: i == groups.length - 1 ? '长按拖动可调整顺序；向左轻扫可删除源。' : null,
              itemCount: group.length,
              onReorder: (from, to) => _reorder(type, group, from, to),
              itemBuilder: (_, i) => _cupertinoRow(group[i]),
            ),
      ],
    );
  }

  Widget _cupertinoRow(InstalledSource source) {
    final status = ref.watch(sourceRepositoryStatusProvider)[source.id];
    final cleared = ref.watch(clearedSessionsProvider).contains(source.id);
    final m = source.manifest;
    void showActions([Offset? position]) =>
        _showActions(source, status, position);
    return CupertinoSwipeAction(
      key: ValueKey(source.id),
      confirm: () async {
        final answer = await _askRemove(source);
        _deleteDownloads = answer ?? false;
        return answer != null;
      },
      onAction: () => _remove(source, _deleteDownloads),
      child: AppActionRegion(
        onContextMenu: showActions,
        child: CupertinoGroupRow(
          minHeight: 64,
          trailingInset: CupertinoGroupRow.switchInset,
          leading: SourceMonogram(name: source.name, size: 32),
          title: Text(
            source.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            source.loadError ??
                (cleared
                    ? ClearedSessions.label
                    : _sourceSubtitle(source, status)),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: m == null
                ? TextStyle(color: AppleColors.red.resolveFrom(context))
                : null,
          ),
          trailing: AppSwitch(
            value: source.enabled,
            semanticLabel: '启用 ${source.name}',
            onChanged: m == null
                ? null
                : (v) =>
                      ref.read(sourceRegistryProvider).setEnabled(source.id, v),
          ),
          onTap: showActions,
        ),
      ),
    );
  }

  // --- 安卓（android.md §5.5、画板 A1-5、A2-11、A2-12）---

  Widget _materialPage(
    BuildContext context,
    AsyncValue<List<InstalledSource>> sources,
    int updates,
  ) {
    final value = sources.value;
    final insets = materialPageInsets(context);
    return AppPage(
      title: '源管理',
      onRefresh: () async {
        ref.invalidate(installedSourcesProvider());
        await ref.read(installedSourcesProvider().future);
      },
      actions: [
        if (value != null && value.length > 1)
          AppPageAction(
            // 手机上盖住底部导航栏（画板 A2-12），更宽时保留导航轨。
            onPressed: () =>
                Navigator.of(
                  context,
                  rootNavigator: WindowClass.of(context) == WindowClass.compact,
                ).push(
                  AppPageRoute<void>.imperative(
                    builder: (_) => const MaterialSourceSortPage(),
                  ),
                ),
            label: '排序',
            icon: Icons.swap_vert,
          ),
        AppPageAction.custom(
          AppIconButton(
            onPressed: _openRepositories,
            label: updates > 0 ? '规则仓库，$updates 个可更新' : '规则仓库',
            icon: Badge(
              isLabelVisible: updates > 0,
              label: Text('$updates'),
              child: const AppIcon(Icons.inventory_2_outlined),
            ),
          ),
        ),
      ],
      // 空状态里已有同名按钮。
      floatingActionButton: value == null || value.isEmpty
          ? null
          : AppExtendedFab(label: '导入源', icon: Icons.add, onPressed: _import),
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: switch (sources) {
          AsyncValue(:final value?) when value.isEmpty => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: MaterialStatusView(
                icon: Icons.extension_outlined,
                title: '还没有安装任何源',
                description: '从文件、剪贴板导入源，或从规则仓库安装。',
                actions: [
                  AppButton(onPressed: _import, child: const Text('导入源')),
                ],
              ),
            ),
          ],
          AsyncValue(:final value?) => _materialGroups(value, insets),
          AsyncValue(:final error?) => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: MaterialStatusView(
                icon: Icons.error_outline,
                title: '读取已安装的源失败',
                description: '$error',
              ),
            ),
          ],
          _ => [
            SliverPadding(
              padding: insets.copyWith(top: 36),
              sliver: SliverList.separated(
                itemCount: 6,
                separatorBuilder: (_, _) => const SizedBox(height: 2),
                itemBuilder: (_, _) =>
                    const SkeletonBox(height: 68, radius: 20, card: true),
              ),
            ),
          ],
        },
      ),
    );
  }

  List<Widget> _materialGroups(List<InstalledSource> all, EdgeInsets insets) {
    final statuses = ref.watch(sourceRepositoryStatusProvider);
    final slivers = <Widget>[];
    for (final type in MediaType.values) {
      final group = [
        for (final s in all)
          if (s.type == type) s,
      ];
      if (group.isEmpty) continue;
      slivers.add(
        SliverPadding(
          padding: insets,
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: AppGroupTitle(
                  '${type.label}（${group.length}）',
                  padding: EdgeInsets.fromLTRB(
                    4,
                    slivers.isEmpty ? 8 : 14,
                    4,
                    8,
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: group.length,
                itemBuilder: (context, i) => AppGroupItem(
                  index: i,
                  count: group.length,
                  child: _materialRow(group[i], statuses[group[i].id]),
                ),
              ),
            ],
          ),
        ),
      );
    }
    // 最后一行不被悬浮按钮挡住：56 + 上下各 16。
    return [...slivers, const SliverToBoxAdapter(child: SizedBox(height: 88))];
  }

  Widget _materialRow(InstalledSource source, SourceRepositoryStatus? status) {
    final m = source.manifest;
    void showActions([Offset? position]) =>
        _showActions(source, status, position);
    return AppActionRegion(
      key: ValueKey(source.id),
      onContextMenu: showActions,
      child: MaterialSourceRow(
        name: source.name,
        subtitle: source.loadError ?? _materialSubtitle(source, status),
        error: m == null,
        dimmed: m != null && !source.enabled,
        trailing: AppSwitch(
          value: source.enabled,
          semanticLabel: '启用 ${source.name}',
          onChanged: m == null
              ? null
              : (v) =>
                    ref.read(sourceRegistryProvider).setEnabled(source.id, v),
        ),
        onTap: showActions,
        onLongPress: showActions,
      ),
    );
  }

  /// 「v1.0.0 · 漫画 · example.com」；停用或仓库有状态时换掉域名，保持一行。
  String _materialSubtitle(
    InstalledSource source,
    SourceRepositoryStatus? status,
  ) {
    final m = source.manifest;
    final host = m == null ? null : Uri.tryParse(m.baseUrl)?.host;
    return [
      'v${source.version}',
      source.type.label,
      if (m?.nsfw ?? false) 'NSFW',
      if (!source.enabled) '已停用',
      ?switch (status) {
        SourceUpdateAvailable() => '可更新',
        SourceUpdateNeedsClient(:final entry) => '${entry.version} 需要更新客户端',
        SourceRepositoryRemoved() => '仓库已移除',
        null => source.enabled && host != null && host.isNotEmpty ? host : null,
      },
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(installedSourcesProvider(), (_, next) {
      if (next.hasValue && _pendingOrder.isNotEmpty) {
        setState(_pendingOrder.clear);
      }
    });
    final sources = ref.watch(installedSourcesProvider());
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .length;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _materialPage(context, sources, updates);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertinoPage(sources, updates);
    }
    final hasSources = sources.value?.isNotEmpty == true;
    final showSelector = !_sorting && hasSources;
    final insets = fluentPageInsets(context).copyWith(top: 0);
    final content = switch (sources) {
      AsyncValue(:final value?) when value.isEmpty => Padding(
        padding: insets,
        child: _emptySources(),
      ),
      AsyncValue(:final value?) when !_sorting => _buildList([
        for (final source in value)
          if ((_type == null || source.type == _type) &&
              source.name.toLowerCase().contains(_filter))
            source,
      ]),
      AsyncValue(:final value?) => _buildList(value),
      AsyncValue(:final error?) => Padding(
        padding: insets,
        child: EmptyState(
          icon: Icons.error_outline,
          message: '读取已安装的源失败：$error',
        ),
      ),
      _ => SkeletonList(
        padding: MediaQuery.paddingOf(context) + insets,
        header: const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: SkeletonLine(width: 88),
        ),
        tile: const SkeletonTile(
          leading: SkeletonBox(width: 24, height: 24, radius: 6),
          subtitleLines: 1,
          trailing: SkeletonBox(width: 52, height: 32, radius: 16),
        ),
      ),
    };
    return AppPage(
      fluentTitleSelector: showSelector
          ? FluentContentWidth(
              child: FluentSelectorBar<Object>(
                segments: [
                  const AppSegment(value: '全部', label: Text('全部')),
                  for (final type in MediaType.values)
                    AppSegment(value: type, label: Text(type.label)),
                ],
                selected: _type ?? '全部',
                onChanged: (value) =>
                    setState(() => _type = value is MediaType ? value : null),
              ),
            )
          : null,
      onRefresh: _sorting
          ? null
          : () async {
              ref.invalidate(installedSourcesProvider());
              await ref.read(installedSourcesProvider().future);
            },
      title: _sorting ? '拖动调整顺序' : '源管理',
      actions: _sorting
          ? [
              AppPageAction.custom(
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => setState(() => _sorting = false),
                  child: const Text('完成'),
                ),
              ),
              AppPageAction.custom(const SizedBox(width: 8)),
            ]
          : [
              AppPageAction.custom(
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 200,
                      child: AppTextField(
                        key: const ValueKey('manage-source-filter'),
                        hintText: '筛选源',
                        onChanged: (value) => setState(
                          () => _filter = value.trim().toLowerCase(),
                        ),
                      ),
                    ),
                    CommandKey(
                      letter: 'C',
                      child: AppButton(
                        onPressed: _import,
                        child: const Text('导入源'),
                      ),
                    ),
                    CommandKey(
                      letter: 'B',
                      child: AppButton(
                        variant: AppButtonVariant.secondary,
                        onPressed: _openRepositories,
                        child: Text(updates == 0 ? '规则仓库' : '规则仓库（$updates）'),
                      ),
                    ),
                    AppMenuButton<VoidCallback>(
                      tooltip: '更多',
                      onSelected: (action) => action(),
                      items: [
                        AppMenuItem(
                          value: () => setState(() => _sorting = true),
                          label: '排序',
                        ),
                        AppMenuItem(
                          value: () =>
                              ref.invalidate(installedSourcesProvider()),
                          label: '刷新',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
      body: FluentSelectorTransition(
        index: showSelector ? (_type?.index ?? -1) + 1 : null,
        child: content,
      ),
    );
  }

  Widget _emptySources() => EmptyState(
    icon: Icons.extension_outlined,
    message: '还没有安装任何源',
    action: AppButton(
      onPressed: _import,
      icon: const Icon(Icons.add),
      child: const Text('导入源'),
    ),
  );

  Widget _buildList(List<InstalledSource> all) {
    final groups = {
      for (final type in MediaType.values)
        type: [
          for (final s in all)
            if (s.type == type) s,
        ],
    }..removeWhere((_, list) => list.isEmpty);

    if (all.isEmpty) {
      return Padding(
        padding: fluentPageInsets(context).copyWith(top: 0),
        child: const EmptyState(icon: Icons.search, message: '没有符合筛选条件的源'),
      );
    }
    final slivers = <Widget>[
      for (final MapEntry(key: type, value: raw) in groups.entries) ...[
        SliverToBoxAdapter(
          child: _GroupHeader(type: type, count: raw.length),
        ),
        _buildGroup(type, _ordered(type, raw)),
      ],
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: fluentPageInsets(context).copyWith(top: 0, bottom: 24),
          sliver: SliverConstrainedCrossAxis(
            maxExtent: fluentContentMaxWidth,
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
        ),
      ],
    );
  }

  Widget _buildGroup(MediaType type, List<InstalledSource> group) {
    final statuses = ref.watch(sourceRepositoryStatusProvider);
    return SliverReorderableList(
      itemCount: group.length,
      onReorderItem: (from, to) => _reorder(type, group, from, to),
      proxyDecorator: (child, _, _) => Material(child: child),
      itemBuilder: (context, i) {
        final s = group[i];
        return _SourceTile(
          key: ValueKey(s.id),
          index: i,
          source: s,
          sorting: _sorting,
          repositoryStatus: statuses[s.id],
          onEnabledChanged: (v) =>
              ref.read(sourceRegistryProvider).setEnabled(s.id, v),
          onActions: ([position]) => _showActions(s, statuses[s.id], position),
        );
      },
    );
  }

  /// 点行打开的操作面板（architecture §4.7「源管理」）。
  Future<void> _showActions(
    InstalledSource source,
    SourceRepositoryStatus? status,
    Offset? position,
  ) async {
    final m = source.manifest;
    final update = status is SourceUpdateAvailable ? status : null;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final host = m == null ? null : Uri.tryParse(m.baseUrl)?.host;
    final action = await showAppContextActions<_SourceAction>(
      context: context,
      title: Text(source.name),
      leading: SourceMonogram(name: source.name, size: 40),
      subtitle: Text(
        [
          update == null
              ? 'v${source.version}'
              : 'v${source.version} → v${update.entry.version} 可更新',
          if (host != null && host.isNotEmpty) host,
        ].join(' · '),
      ),
      position: position,
      actions: [
        if (m != null && source.enabled)
          AppDialogAction(
            label: '打开',
            icon: material ? Icons.play_arrow_outlined : Icons.open_in_new,
            onPressed: () => _SourceAction.open,
          ),
        if (update != null)
          AppDialogAction(
            label: material ? '更新到 v${update.entry.version}' : '更新',
            icon: material ? Icons.refresh : Icons.system_update_alt,
            onPressed: () => _SourceAction.update,
          ),
        if (SourceActions.hasSettings(source))
          AppDialogAction(
            label: '源设置',
            icon: material ? Icons.settings_outlined : Icons.tune,
            onPressed: () => _SourceAction.settings,
          ),
        if (m != null)
          AppDialogAction(
            label: '登录 / 打开网页',
            icon: material ? Icons.public : Icons.login,
            onPressed: () => _SourceAction.login,
          ),
        AppDialogAction(
          label: '清除 Cookie 与登录状态',
          icon: Icons.cookie_outlined,
          onPressed: () => _SourceAction.clearSession,
        ),
        AppDialogAction(
          label: '删除',
          icon: Icons.delete_outline,
          onPressed: () => _SourceAction.remove,
          isDestructive: true,
        ),
      ],
    );
    if (action == null || !mounted) return;
    final actions = SourceActions(context, ref);
    switch (action) {
      case _SourceAction.open:
        context.push(SourceHomeRoutes.path(source.id));
      case _SourceAction.update:
        if (update != null) await _update(update);
      case _SourceAction.settings:
        await actions.openSettings(source);
      case _SourceAction.login:
        await actions.openLogin(source);
      case _SourceAction.clearSession:
        await actions.confirmClearSession(source);
      case _SourceAction.remove:
        await _confirmRemove(source);
    }
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.type, required this.count});

  final MediaType type;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: FluentGroupHeading('${type.label}（$count）'),
  );
}

/// Windows 源管理的一行：点行打开操作菜单。排序模式下只有拖动柄，点行无效。
class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.index,
    required this.source,
    required this.sorting,
    this.repositoryStatus,
    required this.onEnabledChanged,
    required this.onActions,
  });

  final int index;
  final InstalledSource source;
  final bool sorting;

  /// 来自仓库的源的状态（可更新 / 需要更新客户端 / 仓库已移除）。
  final SourceRepositoryStatus? repositoryStatus;
  final ValueChanged<bool> onEnabledChanged;
  final void Function([Offset?]) onActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = source.manifest;
    final subtitle =
        source.loadError ?? _sourceSubtitle(source, repositoryStatus);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent && !sorting) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: AppActionRegion(
          onContextMenu: onActions,
          // 点行或「···」都从按钮下方弹出 MenuFlyout（画板「状态与弹出层」第 8 个窗口），
          // 不传位置时会退回到手机的底部面板。
          child: Builder(
            builder: (row) => FluentCardRow(
              leading: FluentSourceIcon(source.name, size: 20),
              title: Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Text(
                    source.enabled ? '开' : '关',
                    style: TextStyle(color: muted),
                  ),
                  AppSwitch(
                    value: source.enabled,
                    semanticLabel: '启用 ${source.name}',
                    onChanged: m == null ? null : onEnabledChanged,
                  ),
                  Builder(
                    builder: (button) => AppIconButton(
                      label: '源操作',
                      icon: const Icon(Icons.more_horiz, size: 14),
                      onPressed: () => onActions(_bottomEnd(button)),
                    ),
                  ),
                ],
              ),
              onPressed: () => onActions(_bottomEnd(row)),
            ),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: AppListTile(
        leading: Icon(
          m == null ? Icons.error_outline : source.type.icon,
          color: m == null
              ? theme.colorScheme.error
              : source.enabled
              ? null
              : muted,
        ),
        title: Text(
          source.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: source.enabled ? null : TextStyle(color: muted),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: m == null ? TextStyle(color: theme.colorScheme.error) : null,
        ),
        trailing: ReorderableDragStartListener(
          index: index,
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: AppIcon(Icons.drag_handle, semanticLabel: '拖动排序'),
          ),
        ),
      ),
    );
  }
}

/// 「v1.0.0 · 声明式 · example.com」，后面是停用与仓库状态。
String _sourceSubtitle(InstalledSource source, SourceRepositoryStatus? status) {
  final m = source.manifest;
  final host = m == null ? null : Uri.tryParse(m.baseUrl)?.host;
  return [
    'v${source.version}',
    if (m != null) m.engine.label,
    if (host != null && host.isNotEmpty) host,
    if (m?.nsfw ?? false) 'NSFW',
    if (!source.enabled) '已停用',
    ?switch (status) {
      SourceUpdateAvailable(:final entry) => '可更新到 ${entry.version}',
      SourceUpdateNeedsClient(:final entry) => '${entry.version} 需要更新客户端',
      SourceRepositoryRemoved() => '仓库已移除',
      null => null,
    },
  ].join(' · ');
}

enum _SourceAction { open, update, settings, login, clearSession, remove }

/// [context] 所在控件右下角的全局坐标，用作 MenuFlyout 的锚点。
Offset? _bottomEnd(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.bottomRight(Offset.zero));
}
