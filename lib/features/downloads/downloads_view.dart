import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_error_text.dart';
import '../../sources/source.dart';
import '../comic/reader/reader_route.dart';
import '../me/me_routes.dart';
import '../novel/novel_routes.dart';
import '../settings/fluent_settings_page.dart';
import '../video/video_routes.dart';
import 'download_routes.dart';

part 'material_downloads.dart';

/// 「我的 › 下载」页的列表：下载的条目，点击进入章节状态页（architecture §4.5）。
class DownloadsList extends ConsumerWidget {
  const DownloadsList({super.key});

  static const _padding = EdgeInsets.symmetric(vertical: 8);
  static const _coverWidth = 42.0;

  static bool get _iosHint => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final insets = fluent
        ? fluentPageInsets(context).copyWith(top: 0)
        : EdgeInsets.zero;
    final items = ref.watch(downloadItemsProvider);
    final units = ref.watch(allDownloadUnitsProvider).value ?? const [];
    final sources = {
      for (final s in ref.watch(installedSourcesProvider()).value ?? const [])
        s.id: s,
    };
    return switch (items) {
      AsyncData(:final value) when value.isEmpty => Padding(
        padding: insets,
        child: const EmptyState(
          icon: Icons.download_outlined,
          message: '还没有下载的内容',
        ),
      ),
      AsyncData(:final value) when fluent => _fluentList(
        context,
        ref,
        value,
        units,
        insets,
      ),
      AsyncData(:final value) => ListView.builder(
        padding: _padding,
        itemCount: value.length + (_iosHint ? 1 : 0),
        itemBuilder: (context, index) {
          if (_iosHint && index == 0) {
            // iOS 只允许在后台继续约 30 秒（architecture §4.5.1「后台下载」）。
            return _backgroundHint(context);
          }
          final i = index - (_iosHint ? 1 : 0);
          final d = value[i];
          final mine = [
            for (final u in units)
              if (u.sourceId == d.sourceId && u.itemId == d.itemId) u,
          ];
          final done = mine.where((u) => u.status == DownloadStatus.done);
          final source = sources[d.sourceId];
          void open() =>
              context.push(DownloadRoutes.item(d.sourceId, d.itemId));
          void showActions([Offset? position]) => runAppContextAction(
            context: context,
            title: d.item.title,
            position: position,
            actions: [
              AppDialogAction(
                label: '打开',
                icon: Icons.open_in_new,
                onPressed: () => open,
              ),
            ],
          );
          return AppActionRegion(
            onContextMenu: showActions,
            child: AppListTile(
              leading: SizedBox(
                width: _coverWidth,
                child: CoverImage(
                  sourceId: d.sourceId,
                  url: d.item.cover,
                  headers: d.item.coverHeaders,
                ),
              ),
              title: Text(
                d.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${source?.name ?? '源已删除'} · 已下载 ${done.length} / ${mine.length} '
                '${d.item.mediaType == MediaType.video ? '集' : '章'}'
                '${_summary(mine)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: open,
              onLongPress: showActions,
            ),
          );
        },
      ),
      AsyncError(:final error) => Padding(
        padding: insets,
        child: EmptyState(
          icon: Icons.error_outline,
          message: '下载列表加载失败：$error',
        ),
      ),
      _ => SkeletonList(
        header: _iosHint ? _backgroundHint(context) : null,
        padding: insets + _padding,
        tile: const SkeletonTile(
          leading: SkeletonCover(width: _coverWidth),
          subtitleLines: 1,
        ),
      ),
    };
  }

  Widget _fluentList(
    BuildContext context,
    WidgetRef ref,
    List<DownloadItem> items,
    List<DownloadUnit> units,
    EdgeInsets insets,
  ) {
    final grouped = <(String, String), List<DownloadUnit>>{};
    for (final unit in units) {
      (grouped[(unit.sourceId, unit.itemId)] ??= []).add(unit);
    }
    final active = <Widget>[];
    final downloaded = <Widget>[];
    final other = <Widget>[];
    final manager = ref.read(downloadManagerProvider);
    for (final item in items) {
      final mine = grouped[(item.sourceId, item.itemId)] ?? const [];
      final done = mine
          .where((unit) => unit.status == DownloadStatus.done)
          .toList();
      final running = mine
          .where(
            (unit) =>
                unit.status == DownloadStatus.running ||
                unit.status == DownloadStatus.queued,
          )
          .toList();
      void open() => context.push(
        DownloadRoutes.item(item.sourceId, item.itemId, inShell: true),
      );

      final label = item.item.mediaType == MediaType.video ? '集' : '章';
      final completed = '${done.length}/${mine.length} $label';
      final partial = running.fold(0.0, (sum, unit) {
        final total = unit.totalFiles;
        return sum +
            (total > 0 ? (unit.completedFiles / total).clamp(0.0, 1.0) : 0.0);
      });
      final row = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: FluentCardRow(
          listRow: true,
          leading: CoverImage(
            width: 36,
            sourceId: item.sourceId,
            url: item.item.cover,
            headers: item.item.coverHeaders,
          ),
          title: Text(
            item.item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: running.isEmpty
              ? Text(
                  '$completed · ${formatBytes(done.fold(0, (sum, unit) => sum + unit.bytes))}${_summary(mine)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      '$completed${_summary(mine)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (mine.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: SizedBox(
                          width: double.infinity,
                          child: AppProgressBar(
                            value: (done.length + partial) / mine.length,
                            minHeight: 3,
                          ),
                        ),
                      ),
                  ],
                ),
          trailing: running.isEmpty
              ? const AppIcon(Icons.chevron_right, size: 12)
              : AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: () async {
                    for (final unit in running) {
                      await manager.pause(unit);
                    }
                  },
                  child: const Text('暂停'),
                ),
          onPressed: open,
        ),
      );
      if (running.isNotEmpty) {
        active.add(row);
      } else if (mine.isNotEmpty && done.length == mine.length) {
        downloaded.add(row);
      } else {
        other.add(row);
      }
    }
    final rows = <Widget>[
      for (final (title, rows) in [
        ('正在下载', active),
        ('已下载', downloaded),
        ('其他下载', other),
      ])
        if (rows.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: FluentGroupHeading(title),
          ),
          ...rows,
        ],
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: insets.copyWith(bottom: 24),
          sliver: SliverConstrainedCrossAxis(
            maxExtent: fluentContentMaxWidth,
            sliver: SliverList.list(children: rows),
          ),
        ),
      ],
    );
  }

  // iOS 在后台继续下载的时间有限（architecture §4.5.1）。
  Widget _backgroundHint(BuildContext context) => AppListTile(
    dense: true,
    leading: const Icon(Icons.info_outline),
    title: Text(
      'iOS 上切到后台约 30 秒后下载会暂停，回到应用时自动继续。',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );

  static String _summary(List<DownloadUnit> units) {
    if (units.any((u) => u.status == DownloadStatus.running)) return ' · 下载中';
    if (units.any((u) => u.pausesSource)) return ' · 已暂停（需要处理）';
    if (units.any((u) => u.status == DownloadStatus.failed)) return ' · 有失败';
    if (units.any((u) => u.status == DownloadStatus.queued)) return ' · 排队中';
    if (units.any((u) => u.status == DownloadStatus.paused)) return ' · 已暂停';
    return '';
  }
}

/// 一个条目的下载：章节状态、进度，暂停 / 继续 / 重试 / 删除；已下载的章节点击打开阅读器
/// （离线时阅读器按下载时的详情快照显示目录）。
class DownloadItemPage extends ConsumerWidget {
  const DownloadItemPage({
    super.key,
    required this.sourceId,
    required this.itemId,
  });

  final String sourceId;
  final String itemId;

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    String title, {
    DownloadUnit? unit,
  }) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('删除下载'),
      content: Text(
        unit == null
            ? '确定删除「$title」的全部下载吗？阅读进度会保留。'
            : '确定删除「${unit.title}」的下载吗？',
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
    if (ok != true) return;
    final manager = ref.read(downloadManagerProvider);
    if (unit == null) {
      await manager.deleteItem(sourceId, itemId);
      if (context.mounted) context.pop();
    } else {
      await manager.deleteUnit(unit);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(downloadItemProvider(sourceId, itemId)).value;
    final unitsState = ref.watch(downloadUnitsProvider(sourceId, itemId));
    final units = unitsState.value ?? const [];
    final manager = ref.read(downloadManagerProvider);
    final title = item?.item.title ?? '';
    // 按源判断：同源其他条目的验证错误同样让本条目停在排队中。
    final pausing = (ref.watch(allDownloadUnitsProvider).value ?? units)
        .where((u) => u.sourceId == sourceId && u.pausesSource)
        .firstOrNull;
    final active = units.any(
      (u) =>
          u.status == DownloadStatus.queued ||
          u.status == DownloadStatus.running,
    );
    final resumable = units.any(
      (u) =>
          u.status == DownloadStatus.paused ||
          u.status == DownloadStatus.failed,
    );
    final groups = <String>{for (final u in units) u.groupName};
    final loading = unitsState.isLoading && !unitsState.hasValue;

    Widget unitRow(DownloadUnit u) => _UnitTile(
      unit: u,
      showGroup: groups.length > 1,
      onOpen: item == null || u.status != DownloadStatus.done
          ? null
          : () => context.push(switch (item.item.mediaType) {
              MediaType.novel => NovelRoutes.reader(sourceId, itemId, u.unitId),
              MediaType.video => VideoRoutes.player(sourceId, itemId, u.unitId),
              _ => comicReaderLocation(sourceId, itemId, u.unitId),
            }),
      onDelete: () => _confirmDelete(context, ref, title, unit: u),
    );

    Iterable<Widget> rows() sync* {
      if (pausing != null) yield _SourcePausedBanner(unit: pausing);
      for (final u in units) {
        yield unitRow(u);
      }
    }

    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      AppPageAction action(String label, VoidCallback onPressed) =>
          AppPageAction.custom(
            AppButton(
              variant: AppButtonVariant.subtle,
              onPressed: onPressed,
              child: Text(label),
            ),
          );
      return FluentSettingsPage(
        section: title,
        sectionMaxLines: 1,
        parents: const [('下载', MeRoutes.downloads)],
        actions: [
          if (active) action('全部暂停', () => manager.pauseItem(sourceId, itemId)),
          if (resumable)
            action('全部继续', () => manager.resumeItem(sourceId, itemId)),
          action('删除全部', () => _confirmDelete(context, ref, title)),
        ],
        // 一部作品可能有成百上千个章节，只构建可见的行。
        itemCount: loading ? 0 : units.length,
        itemBuilder: (context, i) => unitRow(units[i]),
        children: [
          if (loading)
            for (var i = 0; i < 8; i++) const SkeletonTile(subtitleLines: 1)
          else if (pausing != null)
            _SourcePausedBanner(unit: pausing),
        ],
      );
    }

    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final actions = [
      if (active)
        AppPageAction(
          label: '全部暂停',
          icon: Icons.pause,
          onPressed: () => manager.pauseItem(sourceId, itemId),
        ),
      if (resumable)
        AppPageAction(
          label: '全部继续',
          icon: Icons.play_arrow,
          onPressed: () => manager.resumeItem(sourceId, itemId),
        ),
      AppPageAction(
        label: '删除全部下载',
        icon: Icons.delete_outline,
        overflow: material,
        onPressed: () => _confirmDelete(context, ref, title),
      ),
    ];
    if (material) {
      return _MaterialDownloadItemPage(
        title: title,
        unitLabel: switch (item?.item.mediaType) {
          MediaType.video => '集',
          MediaType.novel => '章',
          _ => '话',
        },
        units: units,
        loading: loading,
        pausing: pausing,
        actions: actions,
        row: unitRow,
      );
    }
    return AppPage(
      title: title,
      actions: actions,
      body: loading
          ? const SkeletonList(tile: SkeletonTile(subtitleLines: 1))
          : ListView(children: [...rows(), const SizedBox(height: 24)]),
    );
  }
}

/// 整个源因验证 / 登录或源不可用而暂停时的提示：验证类错误提供「打开验证页」，完成后自动继续。
class _SourcePausedBanner extends ConsumerWidget {
  const _SourcePausedBanner({required this.unit});

  final DownloadUnit unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(downloadManagerProvider);
    void resume() => manager.resumeSource(unit.sourceId);
    final code = SourceErrorCode.fromWire(unit.errorCode ?? '');
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    if (code == null) {
      if (fluent) {
        return f.InfoBar(
          title: const Text('源不可用，该源的下载已暂停'),
          content: const Text('源已被删除、禁用或清单无法加载。恢复后点「继续」。'),
          severity: f.InfoBarSeverity.warning,
          action: AppButton(
            variant: AppButtonVariant.secondary,
            onPressed: resume,
            child: const Text('继续'),
          ),
        );
      }
      return AppCard(
        margin: const EdgeInsets.all(12),
        child: AppListTile(
          leading: const Icon(Icons.pause_circle_outline),
          title: const Text('源不可用，该源的下载已暂停'),
          subtitle: const Text('源已被删除、禁用或清单无法加载。恢复后点「继续」。'),
          trailing: AppButton(
            variant: AppButtonVariant.text,
            onPressed: resume,
            child: const Text('继续'),
          ),
        ),
      );
    }
    final errorView = SourceErrorView(
      error: SourceException(code, '该源的下载已暂停，完成验证 / 登录后自动继续'),
      sourceId: unit.sourceId,
      onRetry: resume,
      compact: true,
    );
    return switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.fluent => errorView,
      // 安卓的错误提示自带卡片底色。
      AppPlatformStyle.material => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: errorView,
      ),
      AppPlatformStyle.cupertino => AppCard(
        margin: const EdgeInsets.all(12),
        child: errorView,
      ),
    };
  }
}

class _UnitTile extends ConsumerWidget {
  const _UnitTile({
    required this.unit,
    required this.showGroup,
    required this.onOpen,
    required this.onDelete,
  });

  final DownloadUnit unit;
  final bool showGroup;
  final VoidCallback? onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(downloadManagerProvider);
    final u = unit;
    final status = switch (u.status) {
      DownloadStatus.done => '已下载',
      DownloadStatus.running => [
        '下载中',
        if (u.totalFiles > 1) ' ${u.completedFiles} / ${u.totalFiles}',
        if (u.bytes > 0) ' · ${formatBytes(u.bytes)}',
      ].join(),
      DownloadStatus.queued => '排队中',
      DownloadStatus.paused => u.pausesSource ? '已暂停（需要处理）' : '已暂停',
      DownloadStatus.failed => '失败：${_errorText(u.errorCode)}',
    };
    final size = u.status == DownloadStatus.done
        ? ' · ${formatBytes(u.bytes)}'
        : '';
    final subtitle = '${showGroup ? '${u.groupName} · ' : ''}$status$size';
    final title = Text(u.title, maxLines: 1, overflow: TextOverflow.ellipsis);
    final showProgress = u.status == DownloadStatus.running && u.totalFiles > 1;
    final pause =
        u.status == DownloadStatus.queued || u.status == DownloadStatus.running;
    final resume = u.status == DownloadStatus.paused;
    final retry = u.status == DownloadStatus.failed;
    void pauseUnit() => manager.pause(u);
    void resumeUnit() => manager.resume(u);
    void showActions([Offset? position]) => runAppContextAction(
      context: context,
      title: u.title,
      position: position,
      actions: [
        if (onOpen != null)
          AppDialogAction(
            label: '打开',
            icon: Icons.open_in_new,
            onPressed: () => onOpen,
          ),
        if (pause)
          AppDialogAction(
            label: '暂停',
            icon: Icons.pause,
            onPressed: () => pauseUnit,
          ),
        if (resume || retry)
          AppDialogAction(
            label: resume ? '继续' : '重试',
            icon: resume ? Icons.play_arrow : Icons.refresh,
            onPressed: () => resumeUnit,
          ),
        AppDialogAction(
          label: '删除',
          icon: Icons.delete_outline,
          isDestructive: true,
          onPressed: () => onDelete,
        ),
      ],
    );
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final row = FluentCardRow(
        listRow: true,
        title: title,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (showProgress)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: SizedBox(
                  width: double.infinity,
                  child: AppProgressBar(
                    value: u.completedFiles / u.totalFiles,
                    minHeight: 3,
                  ),
                ),
              ),
          ],
        ),
        trailing: pause || resume || retry
            ? AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: pause ? pauseUnit : resumeUnit,
                child: Text(pause ? '暂停' : (resume ? '继续' : '重试')),
              )
            : null,
        trailingActionAlwaysVisible: true,
        trailingAction: SizedBox.square(
          dimension: 32,
          child: AppIconButton(
            label: '删除',
            icon: const Icon(Icons.close, size: 12),
            onPressed: onDelete,
          ),
        ),
        onPressed: onOpen,
      );
      return AppActionRegion(
        onContextMenu: showActions,
        child: GestureDetector(onLongPress: showActions, child: row),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return AppActionRegion(
        onContextMenu: showActions,
        child: AppListTile(
          padding: _rowPadding,
          gap: 8,
          title: title,
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                subtitle,
                style: AppTypography.of(context).supporting.copyWith(
                  color: retry ? Theme.of(context).colorScheme.error : null,
                ),
              ),
              if (showProgress)
                Container(
                  constraints: const BoxConstraints(maxWidth: 360),
                  padding: const EdgeInsets.only(top: 8),
                  child: AppProgressBar(value: u.completedFiles / u.totalFiles),
                ),
            ],
          ),
          onTap: onOpen,
          onLongPress: showActions,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pause || resume || retry)
                AppIconButton(
                  label: pause ? '暂停' : (resume ? '继续' : '重试'),
                  variant: AppIconButtonVariant.tonal,
                  icon: Icon(
                    pause
                        ? Icons.pause
                        : (resume ? Icons.play_arrow : Icons.refresh),
                  ),
                  onPressed: pause ? pauseUnit : resumeUnit,
                ),
              AppIconButton(
                label: '删除',
                variant: AppIconButtonVariant.small,
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      );
    }
    return AppActionRegion(
      onContextMenu: showActions,
      child: AppListTile(
        title: title,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle),
            if (showProgress)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: AppProgressBar(value: u.completedFiles / u.totalFiles),
              ),
          ],
        ),
        onTap: onOpen,
        onLongPress: showActions,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pause)
              AppIconButton(
                label: '暂停',
                icon: const Icon(Icons.pause),
                onPressed: pauseUnit,
              ),
            if (resume)
              AppIconButton(
                label: '继续',
                icon: const Icon(Icons.play_arrow),
                onPressed: resumeUnit,
              ),
            if (retry)
              AppIconButton(
                label: '重试',
                icon: const Icon(Icons.refresh),
                onPressed: resumeUnit,
              ),
            AppIconButton(
              label: '删除',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }

  static String _errorText(String? code) => switch (code) {
    downloadFilesMissing => '本地文件缺失或损坏',
    downloadIoError || downloadStorageError => '写入文件失败（存储空间不足？）',
    downloadSourceUnavailable => '源不可用',
    null => '未知错误',
    final c => switch (SourceErrorCode.fromWire(c)) {
      final known? => describeSourceError(SourceException(known)).title,
      null => c,
    },
  };
}

/// 只在 unit 增删或状态变化时重新统计占用（下载中的进度更新不触发全目录扫描）。
void listenDownloadUsage(WidgetRef ref) => ref.listen(
  allDownloadUnitsProvider.select(
    (v) => {
      for (final u in v.value ?? const <DownloadUnit>[])
        '${u.sourceId}\n${u.itemId}\n${u.unitId}': u.status,
    }.toString(),
  ),
  (_, _) => ref.invalidate(downloadTotalBytesProvider),
);

/// 字节数的简短显示：`512 B` / `1.2 MB`。
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var v = bytes / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[i]}';
}
