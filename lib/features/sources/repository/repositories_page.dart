import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/page_refresh.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/friendly_time.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../shared/ui/platform_style.dart';
import '../native_source_preview.dart';
import '../../../shared/widgets/app_route_page.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/repository/providers.dart';
import '../../settings/fluent_settings_page.dart';
import '../sources_routes.dart';
import 'repository_browse_page.dart';
import 'repository_install_dialog.dart';
import '../source_message_box.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/app_text_l10n.dart';
import '../../../shared/source_error_text.dart';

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

  /// iOS 上次填了但没有订阅成功的地址，再点添加时不用重填。
  String _draftUrl = '';

  Future<void> _add() async {
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final String? url;
    if (cupertino) {
      url = await showCupertinoPrompt(
        context,
        title: context.l10n.addRepository,
        message: context.l10n.repoTrustPrompt,
        confirm: context.l10n.next,
        placeholder: 'https://example.com/index.json',
        initialText: _draftUrl,
      );
      if (url == null || !mounted) return;
      _draftUrl = url;
    } else {
      url = null;
    }
    final added = await showAppDialog<SubscribedRepository>(
      context: context,
      barrierDismissible: false,
      form: true,
      builder: (_) => AddRepositoryDialog(url: url),
    );
    if (added != null) _draftUrl = '';
    if (added != null && mounted) {
      _showSuccess(context.l10n.repoSubscribed(added.name));
    }
  }

  Future<void> _refresh() async {
    try {
      await _service.refreshAll();
      if (mounted && _problem != null) setState(() => _problem = null);
    } on Object catch (e) {
      if (!mounted) return;
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        setState(() => _problem = context.l10n.checkUpdatesFailed(e));
      } else {
        showAppMessage(
          context,
          replace: true,
          content: Text(context.l10n.checkUpdatesFailed(e)),
        );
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
      title: Text(context.l10n.unsubscribeRepo),
      content: Text(context.l10n.unsubscribeConfirm(repo.name)),
      actions: [
        AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: context.l10n.unsubscribe,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    return ok ?? false;
  }

  Future<void> _unsubscribe(SubscribedRepository repo) async {
    await _service.unsubscribe(repo.url);
    if (mounted) _showSuccess(context.l10n.repoUnsubscribed(repo.name));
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
    if (mounted) _showSuccess(context.l10n.sourcesUpdated(done));
  }

  /// iOS（ios.md §5.9、画板 9）。
  Widget _buildCupertino(
    AsyncValue<List<SubscribedRepository>> repos,
    List<SourceUpdateAvailable> updates,
  ) => CupertinoGroupedPage.slivers(
    title: context.l10n.ruleRepositories,
    gap: CupertinoGroup.titledGap,
    onRefresh: _refresh,
    actions: [
      if (repos.value?.isNotEmpty ?? false)
        AppPageAction.bar(
          AppBarItem(
            label: _checking
                ? context.l10n.checkingUpdates
                : context.l10n.checkUpdates,
            icon: Icons.refresh_rounded,
            busy: _checking,
            onPressed: _check,
          ),
        ),
      AppPageAction(
        onPressed: _add,
        label: context.l10n.addRepository,
        icon: Icons.add_rounded,
      ),
    ],
    status: switch (repos) {
      AsyncValue(:final value?) when value.isEmpty => CupertinoStatusView(
        icon: Icons.inventory_2_outlined,
        title: context.l10n.noRepositories,
        description: context.l10n.repoTrustNote,
        primary: CupertinoActionButton(
          style: CupertinoActionStyle.prominent,
          label: context.l10n.addRepository,
          onPressed: _add,
        ),
      ),
      AsyncValue(value: null, :final error?) => CupertinoStatusView(
        icon: Icons.error_outline_rounded,
        title: context.l10n.repositoriesLoadFailed,
        description: errorText(error, context.l10n),
      ),
      _ => null,
    },
    slivers: [
      if (_problem case final problem?)
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: updates.isEmpty
                ? 0
                : CupertinoGroup.gap - CupertinoGroup.titledGap,
          ),
          sliver: SliverToBoxAdapter(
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
                title: Text(context.l10n.updatesAvailable(updates.length)),
                trailing: CupertinoActionButton(
                  label: context.l10n.updateAll,
                  onPressed: _updating ? null : () => _updateAll(updates),
                ),
              ),
            ],
          ),
        ),
      if (repos.value case final value?)
        CupertinoSliverGroup(
          title: context.l10n.subscribed,
          footer: context.l10n.repoSwipeNote,
          itemCount: value.length,
          itemBuilder: (context, i) => _cupertinoRow(context, value[i]),
        )
      else
        const SliverToBoxAdapter(
          child: CupertinoSkeletonGroup(
            rows: 3,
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
      label: context.l10n.unsubscribe,
      confirm: () => _askUnsubscribe(r),
      onAction: () => _unsubscribe(r),
      child: AppActionRegion(
        onContextMenu: showActions,
        child: CupertinoGroupRow(
          leading: const CupertinoIconTile(
            icon: Icons.inventory_2_outlined,
            color: CupertinoColors.systemGrey,
          ),
          title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            failed
                ? context.l10n.checkFailedReason(
                    repositoryErrorText(r, context.l10n),
                  )
                : [
                    Uri.tryParse(r.url)?.host ?? r.url,
                    context.l10n.sourceCount(r.entries.length),
                    checked == null
                        ? context.l10n.neverChecked
                        : friendlyTime(checked, context.l10n),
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
        label: context.l10n.open,
        icon: Icons.open_in_new,
        onPressed: () => open,
      ),
      AppDialogAction(
        label: context.l10n.unsubscribe,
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
      title: context.l10n.ruleRepositories,
      actions: [
        if (!empty)
          AppPageAction(
            onPressed: () => _refreshKey.currentState?.show(),
            label: context.l10n.checkUpdates,
            icon: Icons.refresh,
          ),
      ],
      floatingActionButton: empty || !repos.hasValue
          ? null
          : AppExtendedFab(
              label: context.l10n.addRepository,
              icon: Icons.add,
              onPressed: _add,
            ),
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
                  title: context.l10n.noRepositories,
                  description: context.l10n.repoTrustNote,
                  actions: [
                    AppButton(
                      onPressed: _add,
                      child: Text(context.l10n.addRepository),
                    ),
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
                  title: context.l10n.hasUpdates,
                  message: context.l10n.updatesAvailableSentence(
                    updates.length,
                  ),
                  actions: [
                    AppButton(
                      onPressed: _updating ? null : () => _updateAll(updates),
                      child: Text(context.l10n.updateAll),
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
                  context.l10n.repoLongPressNote,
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
                title: context.l10n.repositoriesLoadFailed,
                description: errorText(error, context.l10n),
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
              ? context.l10n.checkFailedReason(
                  repositoryErrorText(r, context.l10n),
                )
              : [
                  context.l10n.repoHostAndCount(
                    Uri.tryParse(r.url)?.host ?? r.url,
                    r.entries.length,
                  ),
                  checked == null
                      ? context.l10n.neverChecked
                      : context.l10n.lastChecked(
                          friendlyTime(checked, context.l10n),
                        ),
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
      child: Text(context.l10n.addRepository),
    );
    return FluentSettingsPage(
      parents: [(context.l10n.manageSources, SourcesRoutes.manage)],
      section: context.l10n.ruleRepositories,
      actions: [
        AppPageAction.custom(
          AppButton(
            variant: AppButtonVariant.secondary,
            onPressed: _refresh,
            icon: const Icon(f.WindowsIcons.refresh),
            child: Text(context.l10n.checkUpdates),
          ),
        ),
        AppPageAction.custom(add),
      ],
      fill: repos.value?.isEmpty == true
          ? EmptyState(
              icon: f.WindowsIcons.package,
              message: context.l10n.noRepositories,
              description: context.l10n.repoTrustNote,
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
                      Text(context.l10n.hasUpdates),
                      Expanded(
                        child: Text(
                          context.l10n.updatesAvailableSentence(updates.length),
                          style: TextStyle(
                            fontWeight: systemWeight(context, FontWeight.w400),
                          ),
                        ),
                      ),
                      AppButton(
                        variant: AppButtonVariant.secondary,
                        onPressed: _updating ? null : () => _updateAll(updates),
                        child: Text(context.l10n.updateAll),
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
              context.l10n.repoListHint,
              style: theme.typography.caption?.copyWith(
                color: theme.resources.textFillColorSecondary,
              ),
            ),
          ),
        ],
        AsyncValue(:final error?) => [
          EmptyState(
            icon: Icons.error_outline,
            message: context.l10n.repositoriesLoadFailedReason(error),
          ),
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
      return PageRefresh(
        onRefresh: _refresh,
        child: _buildFluent(context, repos, updates),
      );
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
        ? context.l10n.checkFailedReason(repositoryErrorText(r, context.l10n))
        : checked == null
        ? context.l10n.neverChecked
        : context.l10n.lastChecked(_formatTime(checked.toLocal()));
    final title = Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis);
    final menu = AppMenuButton<VoidCallback>(
      tooltip: context.l10n.repositoryMenu,
      icon: const Icon(f.WindowsIcons.more),
      onSelected: (action) => action(),
      items: [
        AppMenuItem(
          value: onUnsubscribe,
          label: context.l10n.unsubscribe,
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
            ? context.l10n.repoSummary(r.url, r.entries.length, status)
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

/// 上次检查失败的原因。
String repositoryErrorText(SubscribedRepository r, AppLocalizations l10n) =>
    switch (r.lastErrorMessage) {
      null => r.lastError!.name,
      final message => l10n.text(message),
    };

String _formatTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 添加仓库：输入地址 → 取索引 → 展示仓库名与源数量 → 确认订阅。
class AddRepositoryDialog extends ConsumerStatefulWidget {
  const AddRepositoryDialog({super.key, this.url});

  /// iOS 已在警告框里填好的地址（ios.md §4.7）：打开就读取，没有填地址这一步。
  final String? url;

  @override
  ConsumerState<AddRepositoryDialog> createState() =>
      _AddRepositoryDialogState();
}

class _AddRepositoryDialogState extends ConsumerState<AddRepositoryDialog> {
  late final _url = TextEditingController(text: widget.url);
  RepositoryIndex? _index;
  String? _error;
  late bool _busy = widget.url != null;

  @override
  void initState() {
    super.initState();
    // 出错时要用 context 取文字，等第一帧之后再读。
    if (widget.url != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
    }
  }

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
      if (mounted) setState(() => _error = context.l10n.text(e.message));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e, context.l10n));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fetch() => _run(() async {
    final input = _url.text.trim();
    if (input.isEmpty) {
      setState(() => _error = context.l10n.enterRepositoryUrl);
      return;
    }
    final index = await ref.read(repositoryServiceProvider).fetchIndex(input);
    if (mounted) setState(() => _index = index);
  });

  void _subscribe() => _run(() async {
    final repo = await ref.read(repositoryServiceProvider).subscribe(_index!);
    if (mounted) Navigator.of(context).pop(repo);
  });

  /// iOS 已在警告框里填好地址，这里只有读取与核对。
  Widget _native(BuildContext context, String url) {
    final l10n = context.l10n;
    final index = _index;
    return NativeSheet(
      title: l10n.subscribeRepository,
      // 读取仓库可能很久，随时可以取消。
      cancelEnabled: !_busy || index == null,
      dismissible: false,
      busy: _busy,
      action: (
        label: index == null && _error != null ? l10n.retry : l10n.subscribe,
        onPressed: index == null ? _fetch : _subscribe,
      ),
      children: [
        if (_error case final error?) nativeErrors(context, [error]),
        BloomNativeSection(
          key: 'repository',
          footer: index == null
              ? null
              : l10n.totalSources(index.entries.length),
          children: [
            if (index != null)
              BloomNativeText(index.name, style: BloomNativeTextStyle.headline),
            BloomNativeText(
              index?.url.toString() ?? url,
              key: 'url',
              secondary: index != null,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final index = _index;
    final theme = Theme.of(context);
    final given = widget.url;
    if (given != null && ref.watch(nativeShellProvider)) {
      return _native(context, given);
    }
    final status = [
      if (_busy) ...[const SizedBox(height: 12), const AppProgressBar()],
      if (_error case final e?) ...[
        const SizedBox(height: 12),
        SourceMessageBox(messages: [e], error: true),
      ],
    ];
    return AppDialog<SubscribedRepository>(
      title: Text(
        index == null && given == null
            ? context.l10n.addRepository
            : context.l10n.subscribeRepository,
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (index == null && given != null)
              AppSelectableText(given)
            else if (index == null) ...[
              AppTextField(
                controller: _url,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.url,
                labelText: context.l10n.repositoryUrl,
                hintText: 'https://example.com/index.json',
                onSubmitted: (_) => _busy ? null : _fetch(),
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.repoSubscribeNote,
                style: theme.textTheme.bodySmall,
              ),
            ] else ...[
              Text(index.name, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              AppSelectableText(index.url.toString()),
              const SizedBox(height: 8),
              Text(context.l10n.totalSources(index.entries.length)),
            ],
            ...status,
          ],
        ),
      ),
      actions: [
        AppDialogAction<SubscribedRepository>(
          // 读取仓库可能很久，iOS 的表单随时可以取消。
          onPressed: _busy && (given == null || index != null)
              ? null
              : () => null,
          label: context.l10n.cancel,
        ),
        AppDialogAction<SubscribedRepository>.stayOpen(
          isDefault: true,
          onPressed: _busy ? null : (index == null ? _fetch : _subscribe),
          label: index != null || (given != null && _error == null)
              ? context.l10n.subscribe
              : given != null
              ? context.l10n.retry
              : context.l10n.next,
        ),
      ],
    );
  }
}
