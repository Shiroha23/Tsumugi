import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/source_error_text.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/friendly_time.dart';
import '../../../shared/ui/native/native_bar.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/repository/providers.dart';
import '../labels.dart';
import 'repositories_page.dart' show AddRepositoryDialog, repositoryErrorText;
import 'repository_install_dialog.dart';

/// iPhone 的「规则仓库」（docs/design/ios.md §13）。
class NativeRepositories extends NativePage {
  NativeRepositories({required this.onOpen});

  final ValueChanged<SubscribedRepository> onOpen;

  bool _busy = false;
  String? _problem;

  /// 上次填了但没有订阅成功的地址，再点添加时不用重填。
  String _draft = '';

  Future<void> _add(BuildContext context) async {
    final l10n = context.l10n;
    final url = await showCupertinoPrompt(
      context,
      title: l10n.addRepository,
      message: l10n.repoTrustPrompt,
      confirm: l10n.next,
      placeholder: 'https://example.com/index.json',
      initialText: _draft,
    );
    if (url == null || !context.mounted) return;
    _draft = url;
    final added = await showAppForm<SubscribedRepository>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AddRepositoryDialog(url: url),
    );
    if (added != null) _draft = '';
  }

  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final repos = ref.watch(subscribedRepositoriesProvider).value;
    return [
      [
        if (repos?.isNotEmpty ?? false)
          NativeBarItem(
            label: _busy ? l10n.checkingUpdates : l10n.checkUpdates,
            symbol: 'arrow.clockwise',
            busy: _busy,
            onPressed: () => _check(context, ref).ignore(),
          ),
        NativeBarItem(
          label: l10n.addRepository,
          symbol: 'plus',
          onPressed: () => _add(context).ignore(),
        ),
      ],
    ];
  }

  Future<void> _check(BuildContext context, WidgetRef ref) async {
    if (_busy) return;
    update(() => _busy = true);
    String? problem;
    try {
      await ref.read(repositoryServiceProvider).refreshAll();
    } on Object catch (e) {
      if (context.mounted) problem = context.l10n.checkUpdatesFailed(e);
    }
    if (!context.mounted) return;
    update(() {
      _busy = false;
      _problem = problem;
    });
  }

  /// 逐个弹出预览，不批量跳过确认。
  Future<void> _updateAll(
    BuildContext context,
    List<SourceUpdateAvailable> updates,
  ) async {
    for (final (i, u) in updates.indexed) {
      if (!context.mounted) return;
      final result = await showRepositoryInstallDialog(
        context,
        repository: u.repository,
        entry: u.entry,
        position: '${i + 1} / ${updates.length}',
      );
      if (result == RepositoryInstallResult.stopped) return;
    }
  }

  Future<void> _unsubscribe(
    BuildContext context,
    WidgetRef ref,
    SubscribedRepository repo,
  ) async {
    final l10n = context.l10n;
    final service = ref.read(repositoryServiceProvider);
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(l10n.unsubscribeRepo),
      content: Text(l10n.unsubscribeConfirm(repo.name)),
      actions: [
        AppDialogAction(label: l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: l10n.unsubscribe,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok == true) await service.unsubscribe(repo.url);
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final repositories = ref.watch(subscribedRepositoriesProvider);
    final repos = repositories.value;
    if (repos == null) {
      return repositories.hasError
          ? BloomNativeContentUnavailable(
              title: l10n.repositoriesLoadFailed,
              description: errorText(repositories.error!, l10n),
              systemImage: 'exclamationmark.circle',
            )
          : BloomNativeProgress();
    }
    final updates = ref
        .watch(sourceRepositoryStatusProvider)
        .values
        .whereType<SourceUpdateAvailable>()
        .toList();
    if (repos.isEmpty) {
      return BloomNativeContentUnavailable(
        title: l10n.noRepositories,
        description: l10n.repoTrustNote,
        systemImage: 'shippingbox',
        actions: BloomNativeButton(
          label: l10n.addRepository,
          style: BloomNativeButtonStyle.glassProminent,
          onPressed: () => _add(context).ignore(),
        ),
      );
    }
    return BloomNativeList(
      children: [
        if (_problem case final problem?)
          BloomNativeSection(
            key: 'problem',
            children: [
              BloomNativeText(
                problem,
                color: AppleColors.red.resolveFrom(context),
              ),
            ],
          ),
        if (updates.isNotEmpty)
          BloomNativeSection(
            key: 'updates',
            children: [
              BloomNativeRow(
                children: [
                  nativeIconTile(
                    context,
                    Icons.arrow_downward_rounded,
                    AppleColors.blue,
                  ),
                  BloomNativeText(l10n.updatesAvailable(updates.length)),
                  BloomNativeSpacer(),
                  BloomNativeButton(
                    label: l10n.updateAll,
                    style: BloomNativeButtonStyle.bordered,
                    shape: BloomNativeButtonShape.capsule,
                    onPressed: () => _updateAll(context, updates).ignore(),
                  ),
                ],
              ),
            ],
          ),
        BloomNativeSection(
          key: 'repositories',
          title: l10n.subscribed,
          footer: l10n.repoSwipeNote,
          children: [for (final r in repos) _row(context, ref, r)],
        ),
      ],
    );
  }

  BloomNativeNode _row(
    BuildContext context,
    WidgetRef ref,
    SubscribedRepository r,
  ) {
    final l10n = context.l10n;
    final failed = r.lastError != null;
    final unsubscribe = [
      BloomNativeContextAction(
        id: 'unsubscribe',
        title: l10n.unsubscribe,
        systemImage: 'trash',
        destructive: true,
      ),
    ];
    void select(String _) => _unsubscribe(context, ref, r).ignore();
    return BloomNativeSwipeActions(
      key: r.url,
      allowsFullSwipe: false,
      actions: unsubscribe,
      onSelected: select,
      child: BloomNativeContextMenu(
        actions: unsubscribe,
        onSelected: select,
        child: nativeActionRow(
          title: r.name,
          label: BloomNativeRow(
            children: [
              nativeIconTile(
                context,
                Icons.inventory_2_outlined,
                CupertinoColors.systemGrey,
              ),
              BloomNativeColumn(
                spacing: 2,
                children: [
                  BloomNativeText(r.name, maxLines: 1),
                  BloomNativeText(
                    failed
                        ? l10n.checkFailedReason(repositoryErrorText(r, l10n))
                        : [
                            Uri.tryParse(r.url)?.host ?? r.url,
                            l10n.sourceCount(r.entries.length),
                            switch (r.lastCheckedAt) {
                              null => l10n.neverChecked,
                              final at => friendlyTime(at, l10n),
                            },
                          ].join(' · '),
                    style: BloomNativeTextStyle.subheadline,
                    secondary: !failed,
                    color: failed ? AppleColors.red.resolveFrom(context) : null,
                    maxLines: 2,
                  ),
                ],
              ),
              BloomNativeSpacer(),
              nativeChevron(context),
            ],
          ),
          onTap: () => onOpen(r),
        ),
      ),
    );
  }
}

/// iPhone 的仓库详情：条件用系统菜单选择，下面是源。
class NativeRepositoryBrowse extends NativePage {
  String? _url;
  MediaType? _type;
  String? _lang;
  bool _hideNsfw = false;
  final _query = TextEditingController();

  @override
  void dispose() => _query.dispose();

  @override
  NativeListSearch? search(BuildContext context, WidgetRef ref) =>
      _repo(ref)?.entries.isNotEmpty ?? false
      ? (
          placeholder: context.l10n.searchThisRepository,
          controller: _query,
          onChanged: (_) => update(() {}),
        )
      : null;

  /// 换一个仓库看：条件重新开始。
  void show(String url) {
    if (_url == url) return;
    _url = url;
    _type = null;
    _lang = null;
    _hideNsfw = false;
    _query.clear();
  }

  SubscribedRepository? _repo(WidgetRef ref) => ref
      .watch(subscribedRepositoriesProvider)
      .value
      ?.where((r) => r.url == _url)
      .firstOrNull;

  static List<MediaType> _types(SubscribedRepository repo) => [
    for (final t in MediaType.values)
      if (repo.entries.any((e) => e.type == t)) t,
  ];

  static List<String> _langs(SubscribedRepository repo) =>
      {for (final e in repo.entries) ?e.lang}.toList()..sort();

  /// 「筛选」菜单：类型、语言、隐藏 NSFW，选中的打勾。
  @override
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final repo = _repo(ref);
    if (repo == null || repo.entries.isEmpty) return const [];
    final types = _types(repo);
    final langs = _langs(repo);
    final type = types.contains(_type) ? _type : null;
    final lang = langs.contains(_lang) ? _lang : null;
    BloomNativeNode item(String label, bool selected, VoidCallback apply) =>
        BloomNativeButton(
          key: label,
          label: label,
          icon: selected ? 'checkmark' : null,
          style: BloomNativeButtonStyle.automatic,
          onPressed: () => update(apply),
        );
    final nsfw = repo.entries.any((e) => e.nsfw);
    return [
      [
        NativeBarItem(
          label: l10n.filter,
          symbol: 'line.3.horizontal.decrease',
          menu: [
            item(l10n.allTypes, type == null, () => _type = null),
            for (final t in types)
              item(t.label(l10n), type == t, () => _type = t),
            if (langs.isNotEmpty) ...[
              BloomNativeDivider(key: 'langs'),
              item(l10n.allLanguages, lang == null, () => _lang = null),
              for (final l in langs) item(l, lang == l, () => _lang = l),
            ],
            if (nsfw) ...[
              BloomNativeDivider(key: 'nsfw'),
              item(l10n.hideNsfw, _hideNsfw, () => _hideNsfw = !_hideNsfw),
            ],
          ],
        ),
      ],
    ];
  }

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final repo = _repo(ref);
    if (repo == null) {
      return BloomNativeContentUnavailable(
        title: l10n.repositoryGone,
        systemImage: 'shippingbox',
      );
    }
    final installed = {
      for (final s
          in ref.watch(installedSourcesProvider()).value ??
              const <InstalledSource>[])
        s.id: s,
    };
    final types = _types(repo);
    final langs = _langs(repo);
    // 刷新后索引里可能不再有所选的类型或语言：视为没有筛选，避免无法清除。
    final type = types.contains(_type) ? _type : null;
    final lang = langs.contains(_lang) ? _lang : null;
    final query = _query.text.trim().toLowerCase();
    final visible = [
      for (final e in repo.entries)
        if ((type == null || e.type == type) &&
            (lang == null || e.lang == lang) &&
            !(_hideNsfw && e.nsfw) &&
            e.name.toLowerCase().contains(query))
          e,
    ];
    final list = BloomNativeList(
      children: [
        if (repo.lastError != null)
          BloomNativeSection(
            key: 'error',
            footer: repo.index == null ? null : l10n.showingLastList,
            children: [
              BloomNativeText(
                '${l10n.lastCheckFailed}\n${repositoryErrorText(repo, l10n)}',
                color: AppleColors.red.resolveFrom(context),
              ),
            ],
          ),
        BloomNativeSection(
          key: 'entries',
          title: [
            l10n.sourceCount(visible.length),
            ?type?.label(l10n),
            ?lang,
            if (_hideNsfw) l10n.hideNsfw,
          ].join(' · '),
          children: [
            if (visible.isEmpty)
              BloomNativeText(
                repo.index == null
                    ? '${l10n.repoIndexUnreadable}\n'
                          '${l10n.repoIndexUnreadableHint}'
                    : l10n.noSourcesMatch,
                secondary: true,
              ),
            for (final e in visible) _entry(context, repo, e, installed[e.id]),
          ],
        ),
      ],
    );
    return repo.entries.isEmpty ? list : nativeListSearchSpace(context, list);
  }

  BloomNativeNode _entry(
    BuildContext context,
    SubscribedRepository repo,
    RepositoryEntry e,
    InstalledSource? installed,
  ) {
    final l10n = context.l10n;
    final state = entryState(repo.url, e, installed);
    final update = state == RepositoryEntryState.updateAvailable;
    final subtitle = state == RepositoryEntryState.needsClientUpdate
        ? l10n.needsNewerApp
        : [
            update ? 'v${installed?.version} → v${e.version}' : 'v${e.version}',
            e.type.label(l10n),
            ?e.lang,
            if (e.nsfw) 'NSFW',
            if (state == RepositoryEntryState.otherOrigin)
              l10n.installedElsewhere,
          ].join(' · ');
    return BloomNativeRow(
      key: e.id,
      children: [
        BloomNativeColumn(
          spacing: 2,
          children: [
            BloomNativeText(e.name, maxLines: 1),
            BloomNativeText(
              subtitle,
              style: BloomNativeTextStyle.subheadline,
              secondary: true,
              maxLines: 2,
            ),
          ],
        ),
        BloomNativeSpacer(),
        if (update || state == RepositoryEntryState.notInstalled)
          BloomNativeButton(
            label: update ? l10n.update : l10n.install,
            style: update
                ? BloomNativeButtonStyle.borderedProminent
                : BloomNativeButtonStyle.bordered,
            shape: BloomNativeButtonShape.capsule,
            onPressed: () => showRepositoryInstallDialog(
              context,
              repository: repo,
              entry: e,
            ).ignore(),
          )
        else
          BloomNativeText(
            state == RepositoryEntryState.installed
                ? l10n.installed
                : l10n.unavailable,
            style: BloomNativeTextStyle.subheadline,
            secondary: true,
          ),
      ],
    );
  }
}
