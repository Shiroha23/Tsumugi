import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/download/providers.dart';
import '../../../shared/export/export_models.dart' show unitGroupsOf;
import '../../../shared/history/providers.dart';
import '../../../shared/image/source_image.dart';
import '../../../shared/library/providers.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/app_icons.dart';
import '../../../shared/ui/app_page.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/material_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/source_error_view.dart';
import '../../../shared/widgets/window_class.dart';
import '../../../sources/model/common.dart';
import '../../../sources/model/content.dart';
import '../../../sources/model/cover_shape.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/runtime/source_runtime.dart';
import '../../downloads/download_dialog.dart';
import '../cover_action.dart';
import '../reading_order.dart';
import '../source_app_link.dart';
import '../source_session.dart';
import '../../source_home/source_home_routes.dart';
import '../../video/player/video_playlist.dart' show formatPlaybackPosition;
import 'media_detail_provider.dart';

part 'material_media_detail.dart';

/// 详情页改为左右两栏的最小内容宽度（窗口 ≥ 960 且带侧栏时，architecture §4.7）。
const detailTwoColumnMinWidth = 720.0;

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

/// 作品详情（漫画 / 小说共用）：封面、标题、作者、简介、标签、状态、章节列表（多线路、正序 / 倒序）、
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
      label: '返回',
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
    return switch (async) {
      AsyncData(:final value) => _buildDetail(context, value),
      AsyncError(:final error) => AppPage(
        inlineBar: !fluent,
        leading: _fallbackBack(context),
        title: title.isEmpty && fluent ? '详情' : title,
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
        cover: _coverSize(
          _previewAspectRatio,
          watchCoverShape(ref, widget.sourceId),
        ),
      ),
      _ => _layout(
        appBarTitle: title.isEmpty
            ? const SkeletonLine(width: 144)
            : Text(title),
        header: fluent
            ? _fluentLoadingHeader(context, title)
            : _loadingHeader(context),
        loading: true,
        unitsHeader: fluent
            ? _fluentUnitsHeading(context)
            : _unitsHeading(
                const SkeletonLine(width: 92),
                const AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: null,
                  child: SkeletonLine(width: 48),
                ),
              ),
        unitCount: 12,
        unitTile: (_, _) => const SkeletonTile(),
      ),
    };
  }

  Widget _buildDetail(BuildContext context, MediaDetailData data) {
    final detail = data.detail;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final groups = _groupsOf(detail);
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

    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _MaterialDetail(
        sourceId: widget.sourceId,
        detail: detail,
        coverHeaders: coverHeaders,
        coverShape: watchCoverShape(ref, widget.sourceId),
        leading: _fallbackBack(context),
        actions: _actions(detail, coverHeaders),
        menu:
            widget.extraActions?.call(context, detail, coverHeaders) ??
            const [],
        groups: groups,
        group: index,
        onGroup: (i) => setState(() => _group = i),
        units: ordered,
        descending: _descending,
        onToggleOrder: () => setState(() => _descending = !_descending),
        progress: progress,
        read: readUnits,
        downloads: downloaded,
        onOpen: (unit) => context.push(
          widget.readerLocation(
            unit.id,
            progress?.unitId == unit.id ? progress : null,
          ),
        ),
      );
    }

    final header = _Header(
      coverShape: watchCoverShape(ref, widget.sourceId),
      sourceId: widget.sourceId,
      itemId: widget.itemId,
      detail: detail,
      coverHeaders: coverHeaders,
      actions: _actions(detail, coverHeaders),
    );
    final unitsHeader = fluent
        ? _fluentUnitsHeading(context, count: units.length)
        : _unitsHeading(
            Text(
              '章节（${units.length}）',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            AppButton(
              variant: AppButtonVariant.text,
              icon: const Icon(Icons.swap_vert),
              child: Text(_descending ? '倒序' : '正序'),
              onPressed: () => setState(() => _descending = !_descending),
            ),
          );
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
                        label: Text(g.name),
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
          ? const AppIcon(Icons.bookmark, semanticLabel: '上次读到')
          : read
          ? AppIcon(Icons.check, color: muted, semanticLabel: '已读')
          : null;
      final download = _downloadMark(downloaded[unit.id], muted);
      void open() => context.push(
        widget.readerLocation(unit.id, current ? progress : null),
      );
      if (fluent) {
        final theme = f.FluentTheme.of(context);
        final status = current
            ? progress?.page == null
                  ? '上次读到'
                  : '读到第 ${progress!.page! + 1} 页'
            : downloaded[unit.id] == DownloadStatus.done
            ? '已下载'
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
                        child: Text(
                          unit.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (status != null)
                        Text(
                          status,
                          style: theme.typography.caption?.copyWith(
                            color: muted,
                          ),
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
      return AppListTile(
        title: Text(
          unit.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: read && !current ? TextStyle(color: muted) : null,
        ),
        subtitle: unit.updatedAt == null
            ? null
            : Text(unit.updatedAt!, maxLines: 1),
        trailing: download == null
            ? mark
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [download, ?mark],
              ),
        // 打开上次读到的章节时从记录的页码继续。
        onTap: () => context.push(
          widget.readerLocation(unit.id, current ? progress : null),
        ),
      );
    }

    return _layout(
      appBarTitle: Text(detail.title),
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

  Widget _unitsHeading(Widget title, Widget action) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(children: [title, const Spacer(), action]),
    ),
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
                      : Text('章节（$count）'),
                ),
              ),
              AppButton(
                variant: AppButtonVariant.text,
                onPressed: count == null
                    ? null
                    : () => setState(() => _descending = !_descending),
                child: count == null
                    ? const SkeletonLine(width: 48)
                    : Text(_descending ? '正序' : '倒序'),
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
        final size = _fluentCoverSize(aspectRatio, declared, available);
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

  Widget _loadingHeader(BuildContext context) {
    final size = _coverSize(
      _previewAspectRatio,
      watchCoverShape(ref, widget.sourceId),
    );
    return Padding(
      padding: _Header.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonCover(width: size.width, aspectRatio: size.aspectRatio),
              const SizedBox(width: 16),
              Expanded(
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleLarge!,
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(width: 180),
                      SizedBox(height: 4),
                      SkeletonLine(width: 96),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SkeletonBox(width: 104, height: 48, radius: 10),
              SkeletonBox(width: 104, height: 48, radius: 10),
            ],
          ),
        ],
      ),
    );
  }

  Widget _layout({
    required Widget appBarTitle,
    required Widget header,
    required Widget unitsHeader,
    Widget? groupChips,
    required int unitCount,
    required IndexedWidgetBuilder unitTile,
    bool loading = false,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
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
                      if (!captionBack &&
                          (ModalRoute.canPopOf(context) ?? false))
                        SliverToBoxAdapter(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AppIconButton(
                              label: '返回',
                              icon: const Icon(Icons.arrow_back),
                              onPressed: () => context.pop(),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(child: header),
                      unitsHeader,
                      ?groupChips,
                      if (unitCount == 0)
                        const SliverToBoxAdapter(
                          child: AppListTile(title: Text('没有章节')),
                        )
                      else
                        SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                crossAxisSpacing: 4,
                                mainAxisSpacing: 4,
                                mainAxisExtent: 36,
                              ),
                          itemCount: unitCount,
                          itemBuilder: loading
                              ? (_, _) => const SkeletonBox(radius: 4)
                              : unitTile,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        final twoColumns = constraints.maxWidth >= detailTwoColumnMinWidth;
        final unitList = unitCount == 0
            ? const SliverToBoxAdapter(child: AppListTile(title: Text('没有章节')))
            : twoColumns
            ? SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 360,
                    mainAxisExtent: 72,
                  ),
                  itemCount: unitCount,
                  itemBuilder: unitTile,
                ),
              )
            : SliverList.builder(itemCount: unitCount, itemBuilder: unitTile);
        const bottom = SliverPadding(padding: EdgeInsets.only(bottom: 24));
        if (!twoColumns) {
          return AppPage.sliver(
            titleWidget: appBarTitle,
            slivers: [
              SliverToBoxAdapter(child: header),
              unitsHeader,
              ?groupChips,
              unitList,
              bottom,
            ],
          );
        }
        // 宽：左栏封面、信息与操作，右栏章节多列（architecture §4.7）。
        return AppPage(
          inlineBar: true,
          titleWidget: appBarTitle,
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                key: const ValueKey('detail-info-column'),
                width: 360,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: header,
                ),
              ),
              const AppVerticalDivider(width: 1),
              Expanded(
                child: CustomScrollView(
                  key: const ValueKey('detail-units-column'),
                  slivers: [unitsHeader, ?groupChips, unitList, bottom],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 有 `groups`（多线路）时按线路展示，否则把 `units` 视为唯一一组。
  static List<UnitGroup> _groupsOf(Detail detail) => unitGroupsOf(detail);

  /// 章节列表上的下载状态：已下载 / 排队或下载中；其他状态不标。
  static Widget? _downloadMark(DownloadStatus? status, Color muted) =>
      switch (status) {
        DownloadStatus.done => AppIcon(
          Icons.download_done,
          color: muted,
          semanticLabel: '已下载',
        ),
        DownloadStatus.queued || DownloadStatus.running => AppIcon(
          Icons.downloading,
          color: muted,
          semanticLabel: '下载中',
        ),
        _ => null,
      };
}

const _fluentCoverRadius = 8.0;

/// 封面按图片真实比例取尺寸：宽度按类别固定，比例限制在 0.5–2.4
/// （architecture §4.8.4）。[aspectRatio] 为 null 时用源声明的比例。
Size _coverSizeFor(
  double? aspectRatio,
  CoverShape declared,
  double Function(CoverShape shape) widthOf,
) {
  final ratio = (aspectRatio ?? declared.aspectRatio).clamp(.5, 2.4);
  final width = widthOf(coverShapeForAspectRatio(ratio));
  return Size(width, (width / ratio).roundToDouble());
}

Size _coverSize(double? aspectRatio, CoverShape declared) => _coverSizeFor(
  aspectRatio,
  declared,
  (shape) => switch (shape) {
    CoverShape.portrait => 112,
    CoverShape.square => 132,
    CoverShape.landscape => 160,
  },
);

/// windows.md §5.3；[available] 为头部的可用宽。
Size _fluentCoverSize(
  double? aspectRatio,
  CoverShape declared,
  double available,
) => _coverSizeFor(
  aspectRatio,
  declared,
  (shape) => switch (shape) {
    CoverShape.portrait => available < 360 ? 92 : 160,
    CoverShape.square => math.min(213, available * .4),
    CoverShape.landscape => math.min(284, available * .4),
  },
);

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
  static const padding = EdgeInsets.fromLTRB(16, 8, 16, 0);

  const _Header({
    required this.sourceId,
    required this.itemId,
    required this.detail,
    required this.coverHeaders,
    required this.coverShape,
    required this.actions,
  });

  final String sourceId;
  final String itemId;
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
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final status = _statusLabel(detail.status);
    final description = detail.description?.trim();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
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
              _fluentCoverSize(aspectRatio, widget.coverShape, available),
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
            Text('更新于 $updated', style: metadata),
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

    return Padding(
      padding: _Header.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CoverImage(
                sourceId: widget.sourceId,
                url: detail.cover,
                headers: widget.coverHeaders,
                sizeOf: (aspectRatio) =>
                    _coverSize(aspectRatio, widget.coverShape),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSelectableText(
                      detail.title,
                      style: theme.textTheme.titleLarge,
                    ),
                    if (detail.author case final author?) ...[
                      const SizedBox(height: 4),
                      Text(author, style: muted),
                    ],
                    if (status != null) ...[
                      const SizedBox(height: 8),
                      AppChip(
                        label: Text(status),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                    if (detail.updatedAt case final updated?) ...[
                      const SizedBox(height: 4),
                      Text('更新于 $updated', style: muted),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (detail.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in detail.tags)
                  AppChip(label: Text(t), visualDensity: VisualDensity.compact),
              ],
            ),
          ],
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: 12),
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Text(
                description,
                maxLines: _expanded ? null : 4,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
          ],
          if (detail.links.isNotEmpty) _links(),
          const SizedBox(height: 12),
          widget.actions,
        ],
      ),
    );
  }

  Widget _links() =>
      _DetailLinks(sourceId: widget.sourceId, detail: widget.detail);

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

String? _statusLabel(SeriesStatus status) => switch (status) {
  SeriesStatus.ongoing => '连载中',
  SeriesStatus.completed => '已完结',
  SeriesStatus.unknown => null,
};

/// 指向源应用内其他页面的链接。
class _DetailLinks extends ConsumerWidget {
  const _DetailLinks({required this.sourceId, required this.detail});

  final String sourceId;
  final Detail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedSourcesProvider()).value;
    if (installed == null) return const SizedBox.shrink();
    final source = findInstalledSource(installed, sourceId);
    if (source == null) return const SizedBox.shrink();
    final links = detail.links
        .where((item) => canFollowSourceAppLink(source, item.link))
        .toList();
    if (links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final item in links)
            AppActionChip(
              label: Text(item.title),
              onPressed: () => followSourceAppLink(context, source, item.link),
            ),
        ],
      ),
    );
  }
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

  Future<void> _download(BuildContext context) async {
    final n = await showDownloadDialog(context, item: _item, detail: detail);
    if (n == null || !context.mounted) return;
    showAppMessage(
      context,
      replace: true,
      content: Text(
        mediaType == MediaType.video
            ? (n == 0 ? '所选剧集都已下载或已在队列中' : '已加入下载队列（$n 集）')
            : (n == 0 ? '所选章节都已下载或已在队列中' : '已加入下载队列（$n 章）'),
      ),
    );
  }

  Future<void> _toggleLibrary(
    BuildContext context,
    WidgetRef ref,
    bool inLibrary,
  ) async {
    final repo = ref.read(libraryRepositoryProvider);
    if (inLibrary &&
        AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final undo = await repo.removeWithUndo(sourceId, itemId);
      if (undo == null || !context.mounted) return;
      showAppMessage(
        context,
        replace: true,
        content: Text('已取消收藏「${detail.title}」'),
        action: (label: '撤销', onPressed: undo),
      );
    } else if (inLibrary) {
      await repo.remove(sourceId, itemId);
    } else {
      await repo.add(_item);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inLibraryAsync = ref.watch(isInLibraryProvider(sourceId, itemId));
    final inLibrary = inLibraryAsync.value ?? false;
    final progress = ref.watch(itemProgressProvider(sourceId, itemId)).value;
    final first = readingOrder(detail).firstOrNull;
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

    final VoidCallback? read = switch ((progress, first)) {
      (final p?, _) => () => context.push(readerLocation(p.unitId, p)),
      (null, final u?) => () => context.push(readerLocation(u.id, null)),
      _ => null,
    };

    final play = mediaType == MediaType.video;
    final canDownload = unitGroupsOf(detail).any((g) => g.units.isNotEmpty);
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
                      _materialProgress(progress),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              child: Text(
                '${progress == null ? '开始' : '继续'}${play ? '播放' : '阅读'}',
              ),
            ),
          ),
          AppIconButton(
            variant: AppIconButtonVariant.tonalSquare,
            label: inLibrary ? '取消收藏' : '收藏',
            icon: Icon(inLibrary ? Icons.bookmark : Icons.bookmark_border),
            onPressed: inLibraryAsync.hasValue
                ? () => _toggleLibrary(context, ref, inLibrary)
                : null,
          ),
          AppIconButton(
            variant: AppIconButtonVariant.tonalSquare,
            label: '下载',
            icon: const Icon(Icons.download_outlined),
            onPressed: canDownload ? () => _download(context) : null,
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

    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return Wrap(
        key: const ValueKey('detail-fluent-actions'),
        spacing: 8,
        runSpacing: 8,
        children: [
          AppButton(
            onPressed: read,
            child: Text(
              progress == null
                  ? (play ? '开始播放' : '开始阅读')
                  : '${play ? '继续播放' : '继续阅读'} · ${progress.unitTitle}',
            ),
          ),
          AppButton(
            variant: AppButtonVariant.secondary,
            icon: Icon(inLibrary ? Icons.bookmark : Icons.bookmark_border),
            onPressed: inLibraryAsync.hasValue
                ? () => _toggleLibrary(context, ref, inLibrary)
                : null,
            child: Text(inLibrary ? '已收藏' : '收藏'),
          ),
          AppButton(
            variant: AppButtonVariant.secondary,
            icon: const Icon(Icons.download_outlined),
            onPressed: canDownload ? () => _download(context) : null,
            child: const Text('下载'),
          ),
          ...extra,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            AppButton(
              variant: AppButtonVariant.secondary,
              icon: Icon(
                AppIcons.of(
                  context,
                  inLibrary ? Icons.bookmark : Icons.bookmark_border,
                ),
              ),
              onPressed: inLibraryAsync.hasValue
                  ? () => _toggleLibrary(context, ref, inLibrary)
                  : null,
              child: Text(inLibrary ? '取消收藏' : '收藏'),
            ),
            AppButton(
              icon: Icon(
                mediaType == MediaType.video
                    ? Icons.play_arrow
                    : Icons.menu_book,
              ),
              onPressed: read,
              child: Text(switch ((mediaType, progress != null)) {
                (MediaType.video, true) => '继续播放',
                (MediaType.video, false) => '开始播放',
                (_, true) => '继续阅读',
                (_, false) => '开始阅读',
              }),
            ),
            if (mediaType == MediaType.comic ||
                mediaType == MediaType.novel ||
                mediaType == MediaType.video)
              AppButton(
                variant: AppButtonVariant.secondary,
                icon: const Icon(Icons.download_outlined),
                onPressed: canDownload ? () => _download(context) : null,
                child: const Text('下载'),
              ),
            ...extra,
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: 6),
          Text(
            progressLabel(progress),
            style: muted,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }
}
