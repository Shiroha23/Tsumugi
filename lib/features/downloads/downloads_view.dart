import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/download/providers.dart';
import '../../shared/image/source_image.dart';
import '../../shared/theme/app_tokens.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/app_page.dart';
import '../../shared/ui/cupertino_grouped_page.dart';
import '../../shared/ui/cupertino_motion.dart';
import '../../shared/ui/cupertino_pad.dart';
import '../../shared/ui/cupertino_tab_bar_visibility.dart';
import '../../shared/ui/fluent_layout.dart';
import '../../shared/ui/material_layout.dart';
import '../../shared/ui/native/native_bar.dart';
import '../../shared/ui/native/native_source_error.dart';
import '../../shared/ui/native/native_ui.dart';
import '../common/native_media_controls.dart';
import '../../shared/ui/platform_style.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/skeleton.dart';
import '../../shared/widgets/source_error_view.dart';
import '../../sources/model/common.dart';
import '../../sources/registry/providers.dart';
import '../../shared/source_error_text.dart';
import '../../sources/source.dart';
import '../comic/reader/reader_route.dart';
import '../me/me_routes.dart';
import '../novel/novel_routes.dart';
import '../settings/fluent_settings_page.dart';
import '../sources/labels.dart';
import '../video/video_routes.dart';
import 'download_routes.dart';
import '../../l10n/l10n.dart';
import '../../shared/export/export_models.dart';

part 'cupertino_downloads.dart';
part 'material_downloads.dart';
part 'native_downloads.dart';

/// Windows「下载」页的列表：下载的条目，点击进入章节状态页（architecture §4.5）。
class DownloadsList extends ConsumerWidget {
  const DownloadsList({super.key});

  static bool get _iosHint => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final insets = fluentPageInsets(context).copyWith(top: 0);
    final items = ref.watch(downloadItemsProvider);
    final units = ref.watch(allDownloadUnitsProvider).value ?? const [];
    return switch (items) {
      AsyncData(:final value) when value.isEmpty => Padding(
        padding: insets,
        child: EmptyState(
          icon: Icons.download_outlined,
          message: context.l10n.noDownloadedContent,
        ),
      ),
      AsyncData(:final value) => _fluentList(
        context,
        ref,
        value,
        units,
        insets,
      ),
      AsyncError(:final error) => Padding(
        padding: insets,
        child: EmptyState(
          icon: Icons.error_outline,
          message: context.l10n.downloadsLoadFailedReason(error),
        ),
      ),
      _ => SkeletonList(
        padding: insets + const EdgeInsets.symmetric(vertical: 8),
        tile: const SkeletonTile(
          leading: SkeletonCover(width: 42),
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
      void open() =>
          context.push(DownloadRoutes.item(item.sourceId, item.itemId));

      final completed = context.l10n.unitsOf(
        unitKind(item.item.mediaType),
        done.length,
        mine.length,
      );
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
          title: TruncationTooltip(
            message: item.item.title,
            child: Text(
              item.item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          subtitle: running.isEmpty
              ? Text(
                  '$completed · ${formatBytes(done.fold(0, (sum, unit) => sum + unit.bytes))}${_summary(mine, context.l10n)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      '$completed${_summary(mine, context.l10n)}',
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
                  child: Text(context.l10n.pause),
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
        (context.l10n.downloadingNow, active),
        (context.l10n.downloaded, downloaded),
        (context.l10n.otherDownloads, other),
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

  static String _summary(List<DownloadUnit> units, AppLocalizations l10n) {
    if (units.any((u) => u.status == DownloadStatus.running)) {
      return l10n.suffixDownloading;
    }
    if (units.any((u) => u.pausesSource)) return l10n.suffixPausedAction;
    if (units.any((u) => u.status == DownloadStatus.failed)) {
      return l10n.suffixFailed;
    }
    if (units.any((u) => u.status == DownloadStatus.queued)) {
      return l10n.suffixQueued;
    }
    if (units.any((u) => u.status == DownloadStatus.paused)) {
      return l10n.suffixPaused;
    }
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
    if (!await _askDelete(context, title, unit: unit)) return;
    final manager = ref.read(downloadManagerProvider);
    if (unit == null) {
      await manager.deleteItem(sourceId, itemId);
      if (context.mounted) context.pop();
    } else {
      await manager.deleteUnit(unit);
    }
  }

  static Future<bool> _askDelete(
    BuildContext context,
    String title, {
    DownloadUnit? unit,
  }) async =>
      await showAppDialog<bool>(
        context: context,
        title: Text(context.l10n.deleteDownload),
        content: Text(
          unit == null
              ? context.l10n.deleteWorkDownloadsConfirm(title)
              : context.l10n.deleteUnitDownloadConfirm(unit.title),
        ),
        actions: [
          AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
          AppDialogAction(
            label: context.l10n.delete,
            onPressed: () => true,
            isDestructive: true,
          ),
        ],
      ) ??
      false;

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
              MediaType.video => VideoRoutes.episode(
                sourceId,
                itemId,
                u.unitId,
              ),
              _ => comicReaderLocation(sourceId, itemId, u.unitId),
            }),
      onDelete: () => _confirmDelete(context, ref, title, unit: u),
    );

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
        parents: [(context.l10n.downloads, MeRoutes.downloads)],
        actions: [
          if (active)
            action(
              context.l10n.pauseAll,
              () => manager.pauseItem(sourceId, itemId),
            ),
          if (resumable)
            action(
              context.l10n.resumeAll,
              () => manager.resumeItem(sourceId, itemId),
            ),
          action(
            context.l10n.deleteAll,
            () => _confirmDelete(context, ref, title),
          ),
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
          label: context.l10n.pauseAll,
          icon: Icons.pause,
          onPressed: () => manager.pauseItem(sourceId, itemId),
        ),
      if (resumable)
        AppPageAction(
          label: context.l10n.resumeAll,
          icon: Icons.play_arrow,
          onPressed: () => manager.resumeItem(sourceId, itemId),
        ),
      AppPageAction(
        label: context.l10n.deleteAllDownloads,
        icon: Icons.delete_outline,
        overflow: material,
        onPressed: () => _confirmDelete(context, ref, title),
      ),
    ];
    if (material) {
      return _MaterialDownloadItemPage(
        title: title,
        kind: unitKind(item?.item.mediaType),
        units: units,
        loading: loading,
        pausing: pausing,
        actions: actions,
        row: unitRow,
      );
    }
    return _CupertinoDownloadItemPage(
      title: title,
      units: units,
      loading: loading,
      pausing: pausing,
      actions: actions,
      row: unitRow,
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
          title: Text(context.l10n.sourceUnavailablePaused),
          content: Text(context.l10n.sourceUnavailablePausedHint),
          severity: f.InfoBarSeverity.warning,
          action: AppButton(
            variant: AppButtonVariant.secondary,
            onPressed: resume,
            child: Text(context.l10n.resume),
          ),
        );
      }
      if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
        return CupertinoCard(
          child: CupertinoGroupRow(
            trailingInset: 12,
            title: Text(
              context.l10n.sourceUnavailablePaused,
              style: AppTypography.of(context).body,
            ),
            subtitle: Text(context.l10n.sourceUnavailablePausedHint),
            trailing: CupertinoActionButton(
              style: CupertinoActionStyle.tinted,
              label: context.l10n.resume,
              onPressed: resume,
            ),
          ),
        );
      }
      return AppCard(
        margin: const EdgeInsets.all(12),
        child: AppListTile(
          leading: const Icon(Icons.pause_circle_outline),
          title: Text(context.l10n.sourceUnavailablePaused),
          subtitle: Text(context.l10n.sourceUnavailablePausedHint),
          trailing: AppButton(
            variant: AppButtonVariant.text,
            onPressed: resume,
            child: Text(context.l10n.resume),
          ),
        ),
      );
    }
    final errorView = SourceErrorView(
      error: SourceException(code, context.l10n.sourceVerificationPaused),
      sourceId: unit.sourceId,
      onRetry: resume,
      compact: true,
      compactMessage: context.l10n.sourceVerificationPaused,
    );
    return switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.fluent || AppPlatformStyle.cupertino => errorView,
      // 安卓的错误提示自带卡片底色。
      AppPlatformStyle.material => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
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
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final status = switch (u.status) {
      DownloadStatus.done => context.l10n.downloaded,
      DownloadStatus.running => [
        context.l10n.downloading,
        if (u.totalFiles > 1)
          cupertino
              ? context.l10n.suffixPages(u.completedFiles, u.totalFiles)
              : ' ${u.completedFiles} / ${u.totalFiles}',
        if (u.bytes > 0) ' · ${formatBytes(u.bytes)}',
      ].join(),
      DownloadStatus.queued => context.l10n.queued,
      DownloadStatus.paused =>
        u.pausesSource ? context.l10n.pausedAction : context.l10n.paused,
      DownloadStatus.failed => context.l10n.failedReason(
        _errorText(u.errorCode, context.l10n),
      ),
    };
    final size = u.status == DownloadStatus.done
        ? ' · ${formatBytes(u.bytes)}'
        : '';
    final subtitle =
        '${showGroup ? '${groupText(context.l10n, u.groupName)} · ' : ''}$status$size';
    final title = TruncationTooltip(
      message: u.title,
      child: Text(u.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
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
            label: context.l10n.open,
            icon: Icons.open_in_new,
            onPressed: () => onOpen,
          ),
        if (pause)
          AppDialogAction(
            label: context.l10n.pause,
            icon: Icons.pause,
            onPressed: () => pauseUnit,
          ),
        if (resume || retry)
          AppDialogAction(
            label: resume ? context.l10n.resume : context.l10n.retry,
            icon: resume ? Icons.play_arrow : Icons.refresh,
            onPressed: () => resumeUnit,
          ),
        AppDialogAction(
          label: context.l10n.delete,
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
                child: Text(
                  pause
                      ? context.l10n.pause
                      : (resume ? context.l10n.resume : context.l10n.retry),
                ),
              )
            : null,
        trailingActionAlwaysVisible: true,
        trailingAction: SizedBox.square(
          dimension: 32,
          child: AppIconButton(
            label: context.l10n.delete,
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
                  label: pause
                      ? context.l10n.pause
                      : (resume ? context.l10n.resume : context.l10n.retry),
                  variant: AppIconButtonVariant.tonal,
                  icon: Icon(
                    pause
                        ? Icons.pause
                        : (resume ? Icons.play_arrow : Icons.refresh),
                  ),
                  onPressed: pause ? pauseUnit : resumeUnit,
                ),
              AppIconButton(
                label: context.l10n.delete,
                variant: AppIconButtonVariant.small,
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      );
    }
    return CupertinoSwipeAction(
      key: ValueKey('download-unit-${u.unitId}'),
      confirm: () => DownloadItemPage._askDelete(context, u.title, unit: u),
      onAction: () => manager.deleteUnit(u),
      child: AppActionRegion(
        onContextMenu: showActions,
        child: CupertinoGroupRow(
          trailingInset: pause || resume || retry
              ? CupertinoGroupRow.iconInset
              : null,
          title: title,
          subtitle: _CupertinoDownloadState(
            text: subtitle,
            error: retry,
            progress: showProgress ? u.completedFiles / u.totalFiles : null,
          ),
          trailing: pause
              ? CupertinoGlyphButton.stop(
                  label: context.l10n.pause,
                  onPressed: pauseUnit,
                )
              : resume || retry
              ? CupertinoGlyphButton(
                  label: resume ? context.l10n.resume : context.l10n.retry,
                  icon: resume
                      ? Icons.play_circle_outline_rounded
                      : Icons.refresh_rounded,
                  onPressed: resumeUnit,
                )
              : null,
          disclosure: onOpen != null,
          onTap: onOpen,
          onLongPress: showActions,
        ),
      ),
    );
  }

  static String _errorText(String? code, AppLocalizations l10n) =>
      switch (code) {
        downloadFilesMissing => l10n.localFileDamaged,
        downloadIoError || downloadStorageError => l10n.storageFailed,
        downloadSourceUnavailable => l10n.sourceUnavailable,
        null => l10n.unknownError,
        final c => switch (SourceErrorCode.fromWire(c)) {
          final known? => describeSourceError(
            SourceException(known),
            l10n,
          ).title,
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
