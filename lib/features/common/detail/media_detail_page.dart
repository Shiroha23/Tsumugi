import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        RenderBoxContainerDefaultsMixin;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/download/providers.dart';
import '../../../shared/export/export_models.dart' show groupText, unitGroupsOf;
import '../../../shared/history/providers.dart';
import '../../../shared/image/source_image.dart';
import '../../../shared/library/providers.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/ui/cupertino_layout.dart';
import '../../../shared/ui/cupertino_pad.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/ui/native/native_route.dart';
import '../../../shared/ui/native/native_source_error.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/source_error_view.dart';
import '../../../shared/widgets/window_class.dart';
import '../../../features/common/search_item_grid.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../../sources/model/cover_shape.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/runtime/source_runtime.dart';
import '../cover_action.dart';
import '../native_items.dart';
import '../reading_order.dart';
import '../source_app_link.dart';
import '../source_session.dart';
import '../../source_home/source_home_routes.dart';
import '../../video/player/video_playlist.dart' show formatPlaybackPosition;
import 'detail_cover_size.dart';
import 'detail_parts.dart';
import 'media_detail_provider.dart';
import '../../../l10n/l10n.dart';

part 'cupertino_media_detail.dart';
part 'material_media_detail.dart';
part 'native_media_detail.dart';

/// 由章节 id 得到阅读器地址。[resume] 为该章节的最新进度（从“上次读到”的章节继续时），否则为 null。
typedef ReaderLocationBuilder = String Function(
  String unitId,
  ItemProgress? resume,
);

/// 各媒体额外的操作（如小说的“导出”），显示在“开始阅读”之后；安卓放在顶栏的「更多」里。
typedef DetailActionsBuilder = List<DetailAction> Function(
  BuildContext context,
  Detail detail,
  Headers? coverHeaders,
);

typedef DetailAction = ({String label, IconData icon, VoidCallback? onPressed});

/// 作品详情（漫画 / 小说 / 视频共用）：封面、标题、作者、简介、标签、状态、章节列表（多线路、正序 / 倒序）、
/// 加入书架、继续 / 开始阅读、已读与“上次读到”标记。
class MediaDetailPage extends ConsumerStatefulWidget {
  const MediaDetailPage({
    super.key,
    required this.sourceId,
    required this.itemId,
    required this.mediaType,
    required this.readerLocation,
    required this.progressLabel,
    this.preview,
    this.extraActions,
  });

  final String sourceId;
  final String itemId;
  final MediaType mediaType;
  final ReaderLocationBuilder readerLocation;

  /// “上次读到”的说明文字。
  final String Function(ItemProgress progress) progressLabel;

  /// 从搜索结果进入时带上的条目，用于加载期间先显示标题，并提供封面 headers。
  final SearchItem? preview;

  final DetailActionsBuilder? extraActions;

  @override
  ConsumerState<MediaDetailPage> createState() => _MediaDetailPageState();
}

class _MediaDetailPageState extends ConsumerState<MediaDetailPage> {
  int _group = 0;
  bool _descending = false;

  Widget? _fallbackBack(BuildContext context) {
    if (AppPlatformStyle.of(context) != AppPlatformStyle.material ||
        (ModalRoute.canPopOf(context) ?? false) ||
        GoRouter.maybeOf(context) == null) {
      return null;
    }
    return AppIconButton(
      label: context.l10n.back,
      icon: const Icon(Icons.arrow_back_rounded),
      onPressed: () => context.go('/library'),
    );
  }

  void _retry() {
    // 源实例创建失败的结果也被 provider 缓存着，重试时一并清掉。
    ref.invalidate(sourceInstanceProvider(widget.sourceId));
    ref.invalidate(mediaDetailProvider(widget.sourceId, widget.itemId));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(
      mediaDetailProvider(widget.sourceId, widget.itemId),
    );
    final title = async.value?.detail.title ?? widget.preview?.title ?? '';
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final cupertino = !fluent && !material;
    if (ref.watch(nativeShellProvider) && async is! AsyncData) {
      return _NativeDetail(
        title: title,
        coverSize: _nativeCoverSize,
        sourceId: widget.sourceId,
        error: async.error,
        onRetry: _retry,
      );
    }
    return switch (async) {
      AsyncData(:final value) => _buildDetail(context, value),
      AsyncError(:final error) => AppPage(
        inlineBar: material,
        leading: _fallbackBack(context),
        title: cupertino
            ? null
            : title.isEmpty && fluent
            ? context.l10n.details
            : title,
        body: Padding(
          padding: fluent
              ? fluentPageInsets(context).copyWith(top: 0)
              : EdgeInsets.zero,
          child: SourceErrorView(
            error: error,
            sourceId: widget.sourceId,
            onRetry: _retry,
          ),
        ),
      ),
      _ when material => _MaterialDetailSkeleton(
        title: title,
        leading: _fallbackBack(context),
        cover: materialCoverSize(
          _previewAspectRatio,
          watchCoverShape(ref, widget.sourceId),
        ),
      ),
      _ when fluent => _fluentLayout(
        header: _fluentLoadingHeader(context, title),
        unitsHeader: _fluentUnitsHeading(context),
        unitCount: 12,
        unitTile: (_, _) => const SkeletonBox(radius: 4),
      ),
      _ => _CupertinoDetailSkeleton(
        title: title,
        cover: cupertinoCoverSize(
          _previewAspectRatio,
          watchCoverShape(ref, widget.sourceId),
          pad: WindowClass.of(context) != WindowClass.compact,
        ),
      ),
    };
  }

  Size get _nativeCoverSize => cupertinoCoverSize(
    _previewAspectRatio,
    watchCoverShape(ref, widget.sourceId),
    pad: WindowClass.of(context) != WindowClass.compact,
  );

  Widget _buildDetail(BuildContext context, MediaDetailData data) {
    final detail = data.detail;
    final groups = unitGroupsOf(detail);
    final index = groups.isEmpty ? 0 : _group.clamp(0, groups.length - 1);
    final units = groups.isEmpty ? const <Unit>[] : groups[index].units;
    final ordered = _descending ? units.reversed.toList() : units;
    final readUnits =
        ref.watch(readUnitIdsProvider(widget.sourceId, widget.itemId)).value ??
        const <String>{};
    final progress = ref
        .watch(itemProgressProvider(widget.sourceId, widget.itemId))
        .value;
    final downloaded = {
      for (final u
          in ref
                  .watch(downloadUnitsProvider(widget.sourceId, widget.itemId))
                  .value ??
              const <DownloadUnit>[])
        u.unitId: u.status,
    };
    final preview = widget.preview;
    final coverHeaders =
        preview != null &&
            preview.cover == detail.cover &&
            preview.coverHeaders != null
        ? preview.coverHeaders
        : data.sourceHeaders;

    final style = AppPlatformStyle.of(context);
    if (style != AppPlatformStyle.fluent) {
      final coverShape = watchCoverShape(ref, widget.sourceId);
      final actions = _actions(detail, coverHeaders);
      final menu =
          widget.extraActions?.call(context, detail, coverHeaders) ?? const [];
      void onGroup(int i) => setState(() => _group = i);
      void onToggleOrder() => setState(() => _descending = !_descending);
      // 打开上次读到的章节时从记录的位置继续。
      void onOpen(Unit unit) => context.push(
        widget.readerLocation(
          unit.id,
          progress?.unitId == unit.id ? progress : null,
        ),
      );
      if (ref.watch(nativeShellProvider)) {
        return _NativeDetail(
          title: detail.title,
          coverSize: _nativeCoverSize,
          sourceId: widget.sourceId,
          content: _NativeDetailContent(
            actions: actions,
            menu: menu,
            groups: groups,
            group: index,
            onGroup: onGroup,
            units: ordered,
            descending: _descending,
            onToggleOrder: onToggleOrder,
            progress: progress,
            read: readUnits,
            downloads: downloaded,
            onOpen: onOpen,
          ),
        );
      }
      return style == AppPlatformStyle.material
          ? _MaterialDetail(
              sourceId: widget.sourceId,
              mediaType: widget.mediaType,
              detail: detail,
              coverHeaders: coverHeaders,
              coverShape: coverShape,
              leading: _fallbackBack(context),
              actions: actions,
              menu: menu,
              groups: groups,
              group: index,
              onGroup: onGroup,
              units: ordered,
              descending: _descending,
              onToggleOrder: onToggleOrder,
              progress: progress,
              read: readUnits,
              downloads: downloaded,
              onOpen: onOpen,
            )
          : _CupertinoDetail(
              sourceId: widget.sourceId,
              mediaType: widget.mediaType,
              detail: detail,
              coverHeaders: coverHeaders,
              coverShape: coverShape,
              actions: actions,
              menu: menu,
              groups: groups,
              group: index,
              onGroup: onGroup,
              units: ordered,
              descending: _descending,
              onToggleOrder: onToggleOrder,
              progress: progress,
              read: readUnits,
              downloads: downloaded,
              onOpen: onOpen,
            );
    }

    final header = _Header(
      coverShape: watchCoverShape(ref, widget.sourceId),
      sourceId: widget.sourceId,
      detail: detail,
      coverHeaders: coverHeaders,
      actions: _actions(detail, coverHeaders),
    );
    final unitsHeader = _fluentUnitsHeading(context, count: units.length);
    final groupChips = groups.length > 1
        ? SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (i, g) in groups.indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: AppChoiceChip(
                        label: Text(groupText(context.l10n, g.name)),
                        selected: i == index,
                        onSelected: (_) => setState(() => _group = i),
                      ),
                    ),
                ],
              ),
            ),
          )
        : null;

    Widget unitTile(BuildContext context, int i) {
      final unit = ordered[i];
      final read = readUnits.contains(unit.id);
      final current = progress?.unitId == unit.id;
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;
      final mark = current
          ? AppIcon(
              Icons.bookmark,
              semanticLabel: _currentLabel(progress!, context.l10n),
            )
          : read
          ? AppIcon(
              Icons.check,
              color: muted,
              semanticLabel: widget.mediaType._video
                  ? context.l10n.watched
                  : context.l10n.read,
            )
          : null;
      final download = _downloadMark(downloaded[unit.id], muted);
      void open() => context.push(
        widget.readerLocation(unit.id, current ? progress : null),
      );
      final theme = f.FluentTheme.of(context);
      final status = current
          ? _currentLabel(progress!, context.l10n)
          : downloaded[unit.id] == DownloadStatus.done
          ? context.l10n.downloaded
          : null;
      return Semantics(
        selected: current,
        child: f.HoverButton(
          onPressed: open,
          builder: (context, states) => Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 36,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: current || states.isHovered
                      ? theme.resources.subtleFillColorSecondary
                      : theme.resources.cardBackgroundFillColorDefault,
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: TruncationTooltip(
                        message: unit.title,
                        child: Text(
                          unit.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (status != null)
                      Text(
                        status,
                        style: theme.typography.caption?.copyWith(color: muted),
                      )
                    else ...[
                      ?download,
                      ?mark,
                    ],
                  ],
                ),
              ),
              if (current)
                Container(
                  width: 3,
                  height: 16,
                  decoration: BoxDecoration(
                    color: theme.accentColor.normal,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return _fluentLayout(
      header: header,
      unitsHeader: unitsHeader,
      groupChips: groupChips,
      unitCount: ordered.length,
      unitTile: unitTile,
    );
  }

  _Actions _actions(Detail detail, Headers? coverHeaders) => _Actions(
    sourceId: widget.sourceId,
    itemId: widget.itemId,
    detail: detail,
    coverHeaders: coverHeaders,
    mediaType: widget.mediaType,
    readerLocation: widget.readerLocation,
    progressLabel: widget.progressLabel,
    extraActions: widget.extraActions,
  );

  Widget _fluentUnitsHeading(BuildContext context, {int? count}) =>
      SliverPadding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        sliver: SliverToBoxAdapter(
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: f.FluentTheme.of(context).typography.subtitle,
                  child: count == null
                      ? const SkeletonLine(width: 92)
                      : Text(
                          widget.mediaType._video
                              ? context.l10n.episodesCount(count)
                              : context.l10n.chaptersCount(count),
                        ),
                ),
              ),
              AppButton(
                variant: AppButtonVariant.text,
                onPressed: count == null
                    ? null
                    : () => setState(() => _descending = !_descending),
                child: count == null
                    ? const SkeletonLine(width: 48)
                    : Text(
                        _descending
                            ? context.l10n.ascending
                            : context.l10n.descending,
                      ),
              ),
            ],
          ),
        ),
      );

  /// 从网格点进来时封面多半已在内存里，骨架直接用它的比例。
  double? get _previewAspectRatio {
    final preview = widget.preview;
    final url = preview?.cover;
    if (url == null || url.isEmpty) return null;
    return cachedImageAspectRatio(
      ref.sourceImage(
        widget.sourceId,
        ImageRef(url: url, headers: preview!.coverHeaders),
      ),
    );
  }

  Widget _fluentLoadingHeader(BuildContext context, String title) {
    final typography = f.FluentTheme.of(context).typography;
    final declared = watchCoverShape(ref, widget.sourceId);
    final aspectRatio = _previewAspectRatio;
    return _fluentHeader(
      cover: (available) {
        final size = fluentCoverSize(aspectRatio, declared, available);
        return SkeletonBox(
          width: size.width,
          height: size.height,
          radius: _fluentCoverRadius,
        );
      },
      info: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: typography.title,
                child: title.isEmpty
                    ? const SkeletonLine(width: 144)
                    : Text(title),
              ),
            ),
            const SizedBox.square(
              dimension: 16,
              child: AppProgressRing(strokeWidth: 2),
            ),
          ],
        ),
        DefaultTextStyle.merge(
          style: typography.caption,
          child: const SkeletonLine(width: 96),
        ),
      ],
      actions: Row(
        spacing: 8,
        children: [
          for (final width in const [80.0, 72.0, 64.0])
            Flexible(child: SkeletonBox(width: width, height: 32)),
        ],
      ),
    );
  }

  Widget _fluentLayout({
    required Widget header,
    required Widget unitsHeader,
    Widget? groupChips,
    required int unitCount,
    required IndexedWidgetBuilder unitTile,
  }) {
    // 与窗口宽度有关的取值要随布局更新。
    return LayoutBuilder(
      builder: (context, _) {
        final insets = fluentPageInsets(context);
        final columns = switch (fluentPaneMode(context)) {
          f.PaneDisplayMode.expanded => 4,
          f.PaneDisplayMode.compact => 3,
          _ => 2,
        };
        final captionBack =
            WindowCaptionScope.maybeOf(context)?.hasBack ?? false;
        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: insets.copyWith(bottom: 24),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    if (!captionBack && (ModalRoute.canPopOf(context) ?? false))
                      SliverToBoxAdapter(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: AppIconButton(
                            label: context.l10n.back,
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () => context.pop(),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(child: header),
                    unitsHeader,
                    ?groupChips,
                    if (unitCount == 0)
                      SliverToBoxAdapter(
                        child: AppListTile(
                          title: Text(widget.mediaType._empty(context.l10n)),
                        ),
                      )
                    else
                      SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                          mainAxisExtent: 36,
                        ),
                        itemCount: unitCount,
                        itemBuilder: unitTile,
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 章节列表上的下载状态：已下载 / 排队或下载中；其他状态不标。
  Widget? _downloadMark(DownloadStatus? status, Color muted) =>
      switch (status) {
        DownloadStatus.done => AppIcon(
          Icons.download_done,
          color: muted,
          semanticLabel: context.l10n.downloaded,
        ),
        DownloadStatus.queued || DownloadStatus.running => AppIcon(
          Icons.downloading,
          color: muted,
          semanticLabel: context.l10n.downloading,
        ),
        _ => null,
      };
}

const _fluentCoverRadius = 8.0;

Widget _fluentHeader({
  required Widget Function(double available) cover,
  required List<Widget> info,
  required Widget actions,
}) => LayoutBuilder(
  builder: (context, constraints) {
    final width = constraints.maxWidth;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: width < 490 ? 16 : 24,
        children: [
          Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: 1,
            child: cover(width),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: info,
                ),
                const SizedBox(height: 8),
                const Spacer(),
                actions,
              ],
            ),
          ),
        ],
      ),
    );
  },
);

class _Header extends ConsumerStatefulWidget {
  const _Header({
    required this.sourceId,
    required this.detail,
    required this.coverHeaders,
    required this.coverShape,
    required this.actions,
  });

  final String sourceId;
  final Detail detail;
  final Headers? coverHeaders;

  /// 源声明的比例：图片到达前与没有封面时占位用。
  final CoverShape coverShape;
  final Widget actions;

  @override
  ConsumerState<_Header> createState() => _HeaderState();
}

class _HeaderState extends ConsumerState<_Header> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final status = seriesStatusLabel(detail.status, context.l10n);
    final description = detail.description?.trim();
    final fluent = f.FluentTheme.of(context);
    final metadata = fluent.typography.caption?.copyWith(
      color: fluent.resources.textFillColorSecondary,
    );
    final sourceName = ref.watch(
      installedSourcesProvider().select(
        (sources) => findInstalledSource(
          sources.value ?? const [],
          widget.sourceId,
        )?.name,
      ),
    );
    return _fluentHeader(
      cover: (available) => CoverImage(
        sourceId: widget.sourceId,
        url: detail.cover,
        headers: widget.coverHeaders,
        sizeOf: (aspectRatio) =>
            fluentCoverSize(aspectRatio, widget.coverShape, available),
        borderRadius: BorderRadius.circular(_fluentCoverRadius),
      ),
      info: [
        AppSelectableText(detail.title, style: fluent.typography.title),
        if (detail.author != null || sourceName != null || status != null)
          Text(
            [?detail.author, ?sourceName, ?status].join(' · '),
            style: metadata,
          ),
        if (detail.updatedAt case final updated?)
          Text(context.l10n.updatedAt(updated), style: metadata),
        if (detail.tags.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final tag in detail.tags)
                AppChip(label: Text(tag, style: fluent.typography.caption)),
            ],
          ),
        ..._fluentDescription(description),
      ],
      actions: widget.actions,
    );
  }

  Widget _links() =>
      DetailLinks(sourceId: widget.sourceId, detail: widget.detail);

  List<Widget> _fluentDescription(String? description) => [
    if (description != null && description.isNotEmpty)
      f.HoverButton(
        onPressed: () => setState(() => _expanded = !_expanded),
        builder: (context, _) => Text(
          description,
          maxLines: _expanded ? null : 3,
          overflow: _expanded ? null : TextOverflow.ellipsis,
        ),
      ),
    if (widget.detail.links.isNotEmpty) _links(),
  ];
}

/// 当前章节里的位置：漫画为页码，视频为时间。
String? _progressPosition(ItemProgress p, AppLocalizations l10n) =>
    switch ((p.item.mediaType, p.page, p.position)) {
      (MediaType.comic, final page?, _) => l10n.pageNumber(page + 1),
      (MediaType.video, _, final ms?) when ms > 0 => formatPlaybackPosition(
        Duration(milliseconds: ms),
      ),
      _ => null,
    };

/// 当前章节的标记：「读到第 9 页」「看到 12:04」。
String _currentLabel(ItemProgress p, AppLocalizations l10n) {
  final position = _progressPosition(p, l10n);
  return p.item.mediaType == MediaType.video
      ? (position == null ? l10n.lastWatchedHere : l10n.watchedTo(position))
      : (position == null ? l10n.lastReadHere : l10n.readTo(position));
}

/// 视频用「集」「看」，其他用「章节」「读」。
extension on MediaType {
  bool get _video => this == MediaType.video;
  String _empty(AppLocalizations l10n) =>
      _video ? l10n.noEpisodes : l10n.noChapters;
  String _start(AppLocalizations l10n) =>
      _video ? l10n.startPlaying : l10n.startReading;
  String _resume(AppLocalizations l10n) =>
      _video ? l10n.continuePlaying : l10n.continueReading;
  String _resumeUnit(AppLocalizations l10n, String title) => _video
      ? l10n.continuePlayingUnit(title)
      : l10n.continueReadingUnit(title);
  String _doneLabel(AppLocalizations l10n, String title) =>
      _video ? l10n.unitWatchedLabel(title) : l10n.unitReadLabel(title);
}

/// 书架与阅读入口：加入 / 移出书架；有进度时“继续阅读”，否则从第一章“开始阅读”。
class _Actions extends ConsumerWidget {
  const _Actions({
    required this.sourceId,
    required this.itemId,
    required this.detail,
    required this.coverHeaders,
    required this.mediaType,
    required this.readerLocation,
    required this.progressLabel,
    this.extraActions,
  });

  final String sourceId;
  final String itemId;
  final Detail detail;
  final Headers? coverHeaders;
  final MediaType mediaType;
  final ReaderLocationBuilder readerLocation;
  final String Function(ItemProgress progress) progressLabel;
  final DetailActionsBuilder? extraActions;

  LibraryItem get _item => LibraryItem(
    sourceId: sourceId,
    itemId: itemId,
    title: detail.title,
    mediaType: mediaType,
    cover: detail.cover,
    coverHeaders: coverHeaders,
  );

  /// 三个操作；不可用时为 null。
  ({
    bool inLibrary,
    VoidCallback? read,
    VoidCallback? toggle,
    VoidCallback? download,
  })
  entry(BuildContext context, WidgetRef ref) {
    final library = ref.watch(isInLibraryProvider(sourceId, itemId));
    final inLibrary = library.value ?? false;
    final progress = ref.watch(itemProgressProvider(sourceId, itemId)).value;
    final first = readingOrder(detail).firstOrNull;
    return (
      inLibrary: inLibrary,
      read: switch ((progress, first)) {
        (final p?, _) => () => context.push(readerLocation(p.unitId, p)),
        (null, final u?) => () => context.push(readerLocation(u.id, null)),
        _ => null,
      },
      toggle: library.hasValue
          ? () => toggleLibrary(context, ref, item: _item, inLibrary: inLibrary)
          : null,
      download: unitGroupsOf(detail).any((g) => g.units.isNotEmpty)
          ? () => addToDownloads(context, item: _item, detail: detail)
          : null,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inLibraryAsync = ref.watch(isInLibraryProvider(sourceId, itemId));
    final inLibrary = inLibraryAsync.value ?? false;
    final progress = ref.watch(itemProgressProvider(sourceId, itemId)).value;
    final first = readingOrder(detail).firstOrNull;

    final VoidCallback? read = switch ((progress, first)) {
      (final p?, _) => () => context.push(readerLocation(p.unitId, p)),
      (null, final u?) => () => context.push(readerLocation(u.id, null)),
      _ => null,
    };

    final canDownload = unitGroupsOf(detail).any((g) => g.units.isNotEmpty);
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertinoActionRow(
        context,
        primary: CupertinoActionButton(
          style: CupertinoActionStyle.prominent,
          expand: WindowClass.of(context) == WindowClass.compact,
          label: progress == null
              ? mediaType._start(context.l10n)
              : mediaType._resumeUnit(context.l10n, progress.unitTitle),
          onPressed: read,
        ),
        others: [
          CupertinoRoundButton(
            label: inLibrary
                ? context.l10n.removeFromLibrary
                : context.l10n.addToLibrary,
            icon: inLibrary
                ? Icons.bookmark_rounded
                : Icons.bookmark_border_rounded,
            onPressed: inLibraryAsync.hasValue
                ? () => toggleLibrary(
                    context,
                    ref,
                    item: _item,
                    inLibrary: inLibrary,
                  )
                : null,
          ),
          CupertinoRoundButton(
            label: context.l10n.download,
            icon: Icons.download_rounded,
            onPressed: canDownload
                ? () => addToDownloads(context, item: _item, detail: detail)
                : null,
          ),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return Row(
        spacing: 8,
        children: [
          Expanded(
            child: AppButton(
              size: AppButtonSize.medium,
              onPressed: read,
              supporting: progress == null
                  ? null
                  : Text(
                      _materialProgress(progress, context.l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              child: Text(
                progress == null
                    ? mediaType._start(context.l10n)
                    : mediaType._resume(context.l10n),
              ),
            ),
          ),
          AppIconButton(
            variant: AppIconButtonVariant.tonalSquare,
            label: inLibrary
                ? context.l10n.removeFromLibrary
                : context.l10n.addToLibrary,
            icon: Icon(inLibrary ? Icons.bookmark : Icons.bookmark_border),
            onPressed: inLibraryAsync.hasValue
                ? () => toggleLibrary(
                    context,
                    ref,
                    item: _item,
                    inLibrary: inLibrary,
                  )
                : null,
          ),
          AppIconButton(
            variant: AppIconButtonVariant.tonalSquare,
            label: context.l10n.download,
            icon: const Icon(Icons.download_outlined),
            onPressed: canDownload
                ? () => addToDownloads(context, item: _item, detail: detail)
                : null,
          ),
        ],
      );
    }
    final extra = [
      for (final action
          in extraActions?.call(context, detail, coverHeaders) ??
              const <DetailAction>[])
        AppButton(
          variant: AppButtonVariant.secondary,
          icon: Icon(action.icon),
          onPressed: action.onPressed,
          child: Text(action.label),
        ),
    ];

    return Wrap(
      key: const ValueKey('detail-fluent-actions'),
      spacing: 8,
      runSpacing: 8,
      children: [
        AppButton(
          onPressed: read,
          child: Text(
            progress == null
                ? mediaType._start(context.l10n)
                : mediaType._resumeUnit(context.l10n, progress.unitTitle),
          ),
        ),
        AppButton(
          variant: AppButtonVariant.secondary,
          icon: Icon(inLibrary ? Icons.bookmark : Icons.bookmark_border),
          onPressed: inLibraryAsync.hasValue
              ? () => toggleLibrary(
                  context,
                  ref,
                  item: _item,
                  inLibrary: inLibrary,
                )
              : null,
          child: Text(
            inLibrary ? context.l10n.inLibrary : context.l10n.addToLibrary,
          ),
        ),
        AppButton(
          variant: AppButtonVariant.secondary,
          icon: const Icon(Icons.download_outlined),
          onPressed: canDownload
              ? () => addToDownloads(context, item: _item, detail: detail)
              : null,
          child: Text(context.l10n.download),
        ),
        ...extra,
      ],
    );
  }
}
