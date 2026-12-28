import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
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

  /// iOS：右上的「检查更新」正在进行。
  bool _checking = false;

  RepositoryService get _service => ref.read(repositoryServiceProvider);

  /// iOS：检查更新整个失败的原因；单个仓库的写在它自己那一行。
  String? _problem;

  void _showSuccess(String message) =>
      showAppSuccess(context, content: Text(message));

  Future<void> _add() async {
    final added = await showAppDialog<SubscribedRepository>(
      context: context,
      barrierDismissible: false,
      form: true,
      builder: (_) => const AddRepositoryDialog(),
    );
    if (added != null && mounted) _showSuccess('已订阅「${added.name}」');
  }

  Future<void> _refresh() async {
    try {
      await _service.refreshAll();
      if (mounted && _problem != null) setState(() => _problem = null);
    } on Object catch (e) {
      if (!mounted) return;
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        setState(() => _problem = '检查更新失败：$e');
      } else {
        showAppMessage(context, replace: true, content: Text('检查更新失败：$e'));
      }
    }
  }

  Future<void> _confirmUnsubscribe(SubscribedRepository repo) async {
    if (await _askUnsubscribe(repo)) await _unsubscribe(repo);
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    await _refresh();
    if (mounted) setState(() => _checking = false);
  }

  Future<bool> _askUnsubscribe(SubscribedRepository repo) async {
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
    return ok ?? false;
  }

  Future<void> _unsubscribe(SubscribedRepository repo) async {
    await _service.unsubscribe(repo.url);
    if (mounted) _showSuccess('已退订「${repo.name}」');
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
    if (mounted) _showSuccess('已更新 $done 个源');
  }

  /// iOS（ios.md §5.9、画板 9）。
  Widget _buildCupertino(
    AsyncValue<List<SubscribedRepository>> repos,
    List<SourceUpdateAvailable> updates,
  ) => CupertinoGroupedPage.slivers(
    title: '规则仓库',
    gap: 12,
    onRefresh: _refresh,
    actions: [
      if (repos.value?.isNotEmpty ?? false)
        AppPageAction.bar(
          AppBarItem(
            label: _checking ? '正在检查更新' : '检查更新',
            icon: Icons.refresh_rounded,
            busy: _checking,
            onPressed: _check,
          ),
        ),
      AppPageAction(onPressed: _add, label: '添加仓库', icon: Icons.add_rounded),
    ],
    status: switch (repos) {
      AsyncValue(:final value?) when value.isEmpty => CupertinoStatusView(
        icon: Icons.inventory_2_outlined,
        title: '还没有订阅任何仓库',
        description: '仓库只是分发渠道，只订阅你信任的仓库。',
        actions: [
          CupertinoActionButton(
            style: CupertinoActionStyle.prominent,
            label: '添加仓库',
            onPressed: _add,
          ),
        ],
      ),
      AsyncValue(value: null, :final error?) => CupertinoStatusView(
        icon: Icons.error_outline_rounded,
        title: '读取仓库失败',
        description: '$error',
        screenTop: 270,
      ),
      _ => null,
    },
    slivers: [
      if (_problem case final problem?)
        SliverToBoxAdapter(
          child: CupertinoGroup(
            children: [
              CupertinoGroupRow(
                title: Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppleColors.red.resolveFrom(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      if (updates.isNotEmpty)
        SliverToBoxAdapter(
          child: CupertinoGroup(
            children: [
              CupertinoGroupRow(
                leading: const CupertinoIconTile(
                  icon: Icons.arrow_downward_rounded,
                  color: AppleColors.blue,
                ),
                title: Text('${updates.length} 个源可更新'),
                trailing: CupertinoActionButton(
                  label: '全部更新',
                  onPressed: _updating ? null : () => _updateAll(updates),
                ),
              ),
            ],
          ),
        ),
      if (repos.value case final value?)
        CupertinoSliverGroup(
          title: '已订阅',
          footer: '仓库只是分发渠道，只订阅你信任的仓库。向左轻扫可退订。',
          itemCount: value.length,
          itemBuilder: (context, i) => _cupertinoRow(context, value[i]),
        )
      else
        const SliverToBoxAdapter(
          child: CupertinoSkeletonGroup(
            rows: 3,
            rowHeight: 64,
            leading: Size(30, 30),
            leadingRadius: 8,
          ),
        ),
    ],
  );

  Widget _cupertinoRow(BuildContext context, SubscribedRepository r) {
    final failed = r.lastError != null;
    final checked = r.lastCheckedAt;
    void open() => _open(r);
    void showActions([Offset? position]) =>
        _showActions(context, r, position, open);
    return CupertinoSwipeAction(
      key: ValueKey(r.url),
      label: '退订',
      confirm: () => _askUnsubscribe(r),
      onAction: () => _unsubscribe(r),
      child: AppActionRegion(
        onContextMenu: showActions,
        child: CupertinoGroupRow(
          minHeight: 64,
          leading: const CupertinoIconTile(
            icon: Icons.inventory_2_outlined,
            color: CupertinoColors.systemGrey,
          ),
          title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            failed
                ? '检查失败：${r.lastErrorMessage ?? r.lastError!.name}'
                : [
                    Uri.tryParse(r.url)?.host ?? r.url,
                    '${r.entries.length} 个源',
                    checked == null ? '尚未检查' : friendlyTime(checked),
                  ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: failed
                ? TextStyle(color: AppleColors.red.resolveFrom(context))
                : null,
          ),
          disclosure: true,
          onTap: open,
          onLongPress: showActions,
        ),
      ),
    );
  }

  void _open(SubscribedRepository r) => Navigator.of(context).push(
    AppPageRoute<void>.imperative(
      builder: (_) => RepositoryBrowsePage(url: r.url),
    ),
  );

  void _showActions(
    BuildContext context,
    SubscribedRepository r,
    Offset? position,
    VoidCallback open,
  ) => runAppContextAction(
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
    void open() => _open(r);
    void showActions([Offset? position]) =>
        _showActions(context, r, position, open);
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
                          style: TextStyle(
                            fontWeight: systemWeight(context, FontWeight.w400),
                          ),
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
    return _buildCupertino(repos, updates);
  }
}

/// Windows 的仓库行。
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
    final r = repository;
    final checked = r.lastCheckedAt;
    final status = r.lastError != null
        ? '检查失败：${r.lastErrorMessage ?? r.lastError!.name}'
        : checked == null
        ? '尚未检查'
        : '上次检查 ${_formatTime(checked.toLocal())}';
    final title = Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    final menu = AppMenuButton<VoidCallback>(
      tooltip: '仓库菜单',
      icon: const Icon(f.WindowsIcons.more),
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
  static const _trustNote = '仓库只是分发渠道：源的能力仍受沙箱与主机白名单限制，安装与更新前都会让你确认。只订阅你信任的仓库。';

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
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final status = [
      if (_busy) ...[const SizedBox(height: 12), const AppProgressBar()],
      if (_error case final e?) ...[
        const SizedBox(height: 12),
        SourceMessageBox(messages: [e], error: true),
      ],
    ];
    return AppDialog<SubscribedRepository>(
      formChildren: index == null
          ? [
              CupertinoGroup(
                footer: _trustNote,
                children: [
                  CupertinoFieldRow(
                    label: '地址',
                    controller: _url,
                    enabled: !_busy,
                    autofocus: true,
                    keyboardType: TextInputType.url,
                    placeholder: 'https://example.com/index.json',
                    // 「下一步」随有没有内容启用。
                    onChanged: (_) => setState(() => _error = null),
                    onSubmitted: (_) => _busy ? null : _fetch(),
                  ),
                ],
              ),
              ...status,
            ]
          : null,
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
              Text(_trustNote, style: theme.textTheme.bodySmall),
            ] else ...[
              Text(index.name, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              AppSelectableText(index.url.toString()),
              const SizedBox(height: 8),
              Text('共 ${index.entries.length} 个源'),
            ],
            ...status,
          ],
        ),
      ),
      actions: [
        if (cupertino && index != null)
          AppDialogAction<SubscribedRepository>.stayOpen(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _index = null;
                    _error = null;
                  }),
            label: '返回',
          )
        else
          AppDialogAction<SubscribedRepository>(
            onPressed: _busy ? null : () => null,
            label: '取消',
          ),
        AppDialogAction<SubscribedRepository>.stayOpen(
          isDefault: true,
          onPressed:
              _busy || (cupertino && index == null && _url.text.trim().isEmpty)
              ? null
              : (index == null ? _fetch : _subscribe),
          label: index == null ? '下一步' : '订阅',
        ),
      ],
    );
  }
}
