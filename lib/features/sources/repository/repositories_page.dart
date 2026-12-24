import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/friendly_time.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/app_route_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/repository/providers.dart';
import '../../settings/fluent_settings_page.dart';
import '../sources_routes.dart';
import 'repository_browse_page.dart';
import 'repository_install_dialog.dart';
import '../source_message_box.dart';

/// 规则仓库列表：添加、检查更新（下拉刷新 / 按钮）、退订、「全部更新」（architecture §4.4）。
class RepositoriesPage extends StatelessWidget {
  const RepositoriesPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const AppMessageScope(child: _RepositoriesView());
}

class _RepositoriesView extends ConsumerStatefulWidget {
  const _RepositoriesView();

  @override
  ConsumerState<_RepositoriesView> createState() => _RepositoriesPageState();
}

class _RepositoriesPageState extends ConsumerState<_RepositoriesView> {
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  bool _updating = false;

  RepositoryService get _service => ref.read(repositoryServiceProvider);

  void _showSnack(String message) {
    showAppMessage(context, replace: true, content: Text(message));
  }

  Future<void> _add() async {
    final added = await showAppDialog<SubscribedRepository>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AddRepositoryDialog(),
    );
    if (added != null && mounted) _showSnack('已订阅「${added.name}」');
  }

  Future<void> _refresh() async {
    try {
      await _service.refreshAll();
    } on Object catch (e) {
      if (mounted) _showSnack('检查更新失败：$e');
    }
  }

  Future<void> _confirmUnsubscribe(SubscribedRepository repo) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('退订仓库'),
      content: Text('确定退订「${repo.name}」吗？已安装的源会保留，但不再检查更新。'),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: '退订',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await _service.unsubscribe(repo.url);
    if (mounted) _showSnack('已退订「${repo.name}」');
  }

  /// 逐个弹出预览，不批量跳过确认。
  Future<void> _updateAll(List<SourceUpdateAvailable> updates) async {
    setState(() => _updating = true);
    var done = 0;
    try {
      for (var i = 0; i < updates.length; i++) {
        if (!mounted) return;
        final u = updates[i];
        final result = await showRepositoryInstallDialog(
          context,
          repository: u.repository,
          entry: u.entry,
          position: '${i + 1} / ${updates.length}',
        );
        if (result == RepositoryInstallResult.installed) done++;
        if (result == RepositoryInstallResult.stopped) break;
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
    if (mounted) _showSnack('已更新 $done 个源');
  }

  /// 安卓（android.md §5.5、画板 A1-6）。
  Widget _buildMaterial(
    BuildContext context,
    AsyncValue<List<SubscribedRepository>> repos,
    List<SourceUpdateAvailable> updates,
  ) {
    final empty = repos.value?.isEmpty == true;
    return AppPage(
      title: '规则仓库',
      actions: [
        if (!empty)
          AppPageAction(
            onPressed: () => _refreshKey.currentState?.show(),
            label: '检查更新',
            icon: Icons.refresh,
          ),
      ],
      floatingActionButton: empty || !repos.hasValue
          ? null
          : AppExtendedFab(label: '添加仓库', icon: Icons.add, onPressed: _add),
      body: AppRefreshIndicator(
        indicatorKey: _refreshKey,
        onRefresh: _refresh,
        child: switch (repos) {
          AsyncValue(:final value?) when value.isEmpty => CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: MaterialStatusView(
                  icon: Icons.inventory_2_outlined,
                  title: '还没有订阅任何仓库',
                  description: '仓库只是分发渠道，只订阅你信任的仓库。',
                  actions: [
                    AppButton(onPressed: _add, child: const Text('添加仓库')),
                  ],
                ),
              ),
            ],
          ),
          AsyncValue(:final value?) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            // 最后一行不被悬浮按钮挡住。
            padding: materialPageInsets(context).copyWith(bottom: 88),
            children: [
              if (updates.isNotEmpty) ...[
                AppInfoCard(
                  icon: Icons.info_outline,
                  title: '有更新',
                  message: '${updates.length} 个源可更新。',
                  actions: [
                    AppButton(
                      onPressed: _updating ? null : () => _updateAll(updates),
                      child: const Text('全部更新'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              AppSettingsGroup(
                children: [
                  for (final repo in value) _materialRow(context, repo),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Text(
                  '仓库只是分发渠道，只订阅你信任的仓库。长按仓库可退订。',
                  style: AppTypography.of(context).supporting
                      .copyWith(height: 1.5),
                ),
              ),
            ],
          ),
          AsyncValue(:final error?) => ListView(
            children: [
              MaterialStatusView(
                icon: Icons.error_outline,
                title: '读取仓库失败',
                description: '$error',
              ),
            ],
          ),
          _ => ListView(
            padding: materialPageInsets(context),
            children: const [
              SkeletonBox(height: 90, radius: 20, card: true),
              SizedBox(height: 2),
              SkeletonBox(height: 90, radius: 20, card: true),
            ],
          ),
        },
      ),
    );
  }

  Widget _materialRow(BuildContext context, SubscribedRepository r) {
    final error = Theme.of(context).colorScheme.error;
    final failed = r.lastError != null;
    final checked = r.lastCheckedAt;
    void open() => Navigator.of(context).push(
      AppPageRoute<void>.imperative(
        builder: (_) => RepositoryBrowsePage(url: r.url),
      ),
    );
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: r.name,
      subtitle: Uri.tryParse(r.url)?.host ?? r.url,
      leading: const Icon(Icons.inventory_2_outlined),
      position: position,
      actions: [
        AppDialogAction(
          label: '打开',
          icon: Icons.open_in_new,
          onPressed: () => open,
        ),
        AppDialogAction(
          label: '退订',
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () =>
              () => _confirmUnsubscribe(r),
        ),
      ],
    );
    return AppActionRegion(
      key: ValueKey(r.url),
      onContextMenu: showActions,
      child: AppListTile(
        leading: Icon(Icons.inventory_2_outlined, color: failed ? error : null),
        title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          failed
              ? '检查失败：${r.lastErrorMessage ?? r.lastError!.name}'
              : [
                  '${Uri.tryParse(r.url)?.host ?? r.url} · ${r.entries.length} 个源',
                  checked == null ? '尚未检查' : '上次检查 ${friendlyTime(checked)}',
                ].join('\n'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.of(context).supporting
              .copyWith(color: failed ? error : null),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: open,
        onLongPress: showActions,
      ),
    );
  }

  Widget _buildFluent(
    BuildContext context,
    AsyncValue<List<SubscribedRepository>> repos,
    List<SourceUpdateAvailable> updates,
  ) {
    final theme = f.FluentTheme.of(context);
    final add = AppButton(
      onPressed: _add,
      icon: const Icon(f.WindowsIcons.add),
      child: const Text('添加仓库'),
    );
    return FluentSettingsPage(
      parents: const [('源管理', SourcesRoutes.manage)],
      section: '规则仓库',
      actions: [
        AppPageAction.custom(
          AppButton(
            variant: AppButtonVariant.secondary,
            onPressed: _refresh,
            icon: const Icon(f.WindowsIcons.refresh),
            child: const Text('检查更新'),
          ),
        ),
        AppPageAction.custom(add),
      ],
      fill: repos.value?.isEmpty == true
          ? EmptyState(
              icon: f.WindowsIcons.package,
              message: '还没有订阅任何仓库',
              description: '仓库只是分发渠道，只订阅你信任的仓库。',
              action: add,
            )
          : null,
      children: switch (repos) {
        AsyncValue(:final value?) when value.isEmpty => const [],
        AsyncValue(:final value?) => [
          if (updates.isNotEmpty)
            f.InfoBar(
              severity: f.InfoBarSeverity.info,
              title: LayoutBuilder(
                builder: (context, constraints) => SizedBox(
                  width: constraints.maxWidth,
                  child: Row(
                    spacing: 12,
                    children: [
                      const Text('有更新'),
                      Expanded(
                        child: Text(
                          '${updates.length} 个源可更新。',
                          style: const TextStyle(fontWeight: FontWeight.w400),
                        ),
                      ),
                      AppButton(
                        variant: AppButtonVariant.secondary,
                        onPressed: _updating ? null : () => _updateAll(updates),
                        child: const Text('全部更新'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          for (final repo in value)
            _RepositoryTile(
              key: ValueKey(repo.url),
              repository: repo,
              onTap: () => context.go(SourcesRoutes.repository(repo.url)),
              onUnsubscribe: () => _confirmUnsubscribe(repo),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '点击仓库查看并安装其中的源；「···」菜单里可退订（已安装的源保留）。',
              style: theme.typography.caption?.copyWith(
                color: theme.resources.textFillColorSecondary,
              ),
            ),
          ),
        ],
        AsyncValue(:final error?) => [
          EmptyState(icon: Icons.error_outline, message: '读取仓库失败：$error'),
        ],
        _ => [for (var i = 0; i < 4; i++) _skeleton],
      },
    );
  }

  static const _skeleton = SkeletonTile(
    leading: SkeletonBox(width: 24, height: 24, radius: 6),
    subtitleLines: 2,
    trailing: SkeletonBox(width: 36, height: 36, radius: 10),
  );

  @override
  Widget build(BuildContext context) {
    final repos = ref.watch(subscribedRepositoriesProvider);
    final updates = [
      for (final s in ref.watch(sourceRepositoryStatusProvider).values)
        if (s is SourceUpdateAvailable) s,
    ];
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return _buildFluent(context, repos, updates);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _buildMaterial(context, repos, updates);
    }
    return AppPage(
      title: '规则仓库',
      actions: [
        AppPageAction(
          onPressed: () => _refreshKey.currentState?.show(),
          label: '检查更新',
          icon: Icons.refresh,
        ),
        AppPageAction(onPressed: _add, label: '添加仓库', icon: Icons.add),
      ],
      body: AppRefreshIndicator(
        indicatorKey: _refreshKey,
        onRefresh: _refresh,
        child: switch (repos) {
          AsyncValue(:final value?) when value.isEmpty => ListView(
            children: [
              const SizedBox(height: 80),
              const EmptyState(
                icon: Icons.inventory_2_outlined,
                message: '还没有订阅任何仓库\n仓库只是分发渠道，只订阅你信任的仓库',
              ),
              Center(
                child: AppButton(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  child: const Text('添加仓库'),
                ),
              ),
            ],
          ),
          AsyncValue(:final value?) => ListView(
            children: [
              if (updates.isNotEmpty)
                AppCard(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: AppListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: Text('${updates.length} 个源可更新'),
                    trailing: AppButton(
                      onPressed: _updating ? null : () => _updateAll(updates),
                      child: const Text('全部更新'),
                    ),
                  ),
                ),
              for (final repo in value)
                _RepositoryTile(
                  repository: repo,
                  onTap: () => Navigator.of(context).push(
                    AppPageRoute<void>.imperative(
                      builder: (_) => RepositoryBrowsePage(url: repo.url),
                    ),
                  ),
                  onUnsubscribe: () => _confirmUnsubscribe(repo),
                ),
            ],
          ),
          AsyncValue(:final error?) => ListView(
            children: [
              EmptyState(icon: Icons.error_outline, message: '读取仓库失败：$error'),
            ],
          ),
          _ => const SkeletonList(tile: _skeleton),
        },
      ),
    );
  }
}

class _RepositoryTile extends StatelessWidget {
  const _RepositoryTile({
    super.key,
    required this.repository,
    required this.onTap,
    required this.onUnsubscribe,
  });

  final SubscribedRepository repository;
  final VoidCallback onTap;
  final VoidCallback onUnsubscribe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = repository;
    final checked = r.lastCheckedAt;
    final status = r.lastError != null
        ? '检查失败：${r.lastErrorMessage ?? r.lastError!.name}'
        : checked == null
        ? '尚未检查'
        : '上次检查 ${_formatTime(checked.toLocal())}';
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final title = Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    final menu = AppMenuButton<VoidCallback>(
      tooltip: '仓库菜单',
      icon: fluent ? const Icon(f.WindowsIcons.more) : null,
      onSelected: (action) => action(),
      items: [
        AppMenuItem(
          value: onUnsubscribe,
          label: '退订',
          icon: Icons.delete_outline,
          isDestructive: true,
        ),
      ],
    );
    if (fluent) {
      return FluentCardRow(
        height: 68,
        listRow: true,
        leading: const Icon(f.WindowsIcons.package),
        title: title,
        subtitle: Text(
          r.lastError == null
              ? '${r.url} · ${r.entries.length} 个源 · $status'
              : status,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onPressed: onTap,
        trailingAction: menu,
        trailingActionAlwaysVisible: true,
        trailing: const Icon(f.WindowsIcons.chevron_right, size: 12),
      );
    }
    return AppListTile(
      leading: Icon(
        r.lastError == null ? Icons.inventory_2_outlined : Icons.error_outline,
        color: r.lastError == null ? null : theme.colorScheme.error,
      ),
      title: title,
      subtitle: Text(
        '${r.url}\n${r.entries.length} 个源 · $status',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      onTap: onTap,
      trailing: menu,
    );
  }
}

String _formatTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 添加仓库：输入地址 → 取索引 → 展示仓库名与源数量 → 确认订阅。
class AddRepositoryDialog extends ConsumerStatefulWidget {
  const AddRepositoryDialog({super.key});

  @override
  ConsumerState<AddRepositoryDialog> createState() =>
      _AddRepositoryDialogState();
}

class _AddRepositoryDialogState extends ConsumerState<AddRepositoryDialog> {
  final _url = TextEditingController();
  RepositoryIndex? _index;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fetch() => _run(() async {
    final input = _url.text.trim();
    if (input.isEmpty) {
      setState(() => _error = '请输入仓库地址');
      return;
    }
    final index = await ref.read(repositoryServiceProvider).fetchIndex(input);
    if (mounted) setState(() => _index = index);
  });

  void _subscribe() => _run(() async {
    final repo = await ref.read(repositoryServiceProvider).subscribe(_index!);
    if (mounted) Navigator.of(context).pop(repo);
  });

  @override
  Widget build(BuildContext context) {
    final index = _index;
    final theme = Theme.of(context);
    return AppDialog<SubscribedRepository>(
      title: Text(index == null ? '添加仓库' : '订阅仓库'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (index == null) ...[
              AppTextField(
                controller: _url,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.url,
                labelText: '仓库地址',
                hintText: 'https://example.com/index.json',
                onSubmitted: (_) => _busy ? null : _fetch(),
              ),
              const SizedBox(height: 8),
              Text(
                '仓库只是分发渠道：源的能力仍受沙箱与主机白名单限制，安装与更新前都会让你确认。只订阅你信任的仓库。',
                style: theme.textTheme.bodySmall,
              ),
            ] else ...[
              Text(index.name, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              AppSelectableText(index.url.toString()),
              const SizedBox(height: 8),
              Text('共 ${index.entries.length} 个源'),
            ],
            if (_busy) ...[const SizedBox(height: 12), const AppProgressBar()],
            if (_error case final e?) ...[
              const SizedBox(height: 12),
              SourceMessageBox(messages: [e], error: true),
            ],
          ],
        ),
      ),
      actions: [
        AppDialogAction<SubscribedRepository>(
          onPressed: _busy ? null : () => null,
          label: '取消',
        ),
        AppDialogAction<SubscribedRepository>.stayOpen(
          isDefault: true,
          onPressed: _busy ? null : (index == null ? _fetch : _subscribe),
          label: index == null ? '下一步' : '订阅',
        ),
      ],
    );
  }
}
