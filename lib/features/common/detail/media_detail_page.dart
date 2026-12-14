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
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../shared/widgets/source_error_view.dart';
import '../../../shared/widgets/window_class.dart';
import '../../../sources/model/common.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/runtime/source_runtime.dart';
import '../../downloads/download_dialog.dart';
import '../reading_order.dart';
import '../source_app_link.dart';
import '../source_session.dart';
import 'media_detail_provider.dart';

/// 详情页改为左右两栏的最小内容宽度（窗口 ≥ 960 且带侧栏时，architecture §4.7）。
const detailTwoColumnMinWidth = 720.0;

/// 由章节 id 得到阅读器地址。[resume] 为该章节的最新进度（从“上次读到”的章节继续时），否则为 null。
typedef ReaderLocationBuilder = String Function(
  String unitId,
  ItemProgress? resume,
);

/// 各媒体额外的操作按钮（如小说的“导出”），显示在“开始阅读”之后。
typedef DetailActionsBuilder = List<Widget> Function(
  BuildContext context,
  Detail detail,
  Headers? coverHeaders,
);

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
        Navigator.canPop(context) ||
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
    return switch (async) {
      AsyncData(:final value) => _buildDetail(context, value),
      AsyncError(:final error) => AppPage(
        inlineBar: true,
        leading: _fallbackBack(context),
        title: title,
        body: SourceErrorView(
          error: error,
          sourceId: widget.sourceId,
          onRetry: _retry,
        ),
      ),
      _ => _layout(
        appBarTitle: title.isEmpty
            ? const SkeletonLine(width: 144)
            : Text(title),
        header: _loadingHeader(context),
        unitsHeader: _unitsHeading(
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
    final groups = _groupsOf(detail);
    final index = _group.clamp(0, groups.length - 1);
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

    final header = _Header(
      sourceId: widget.sourceId,
      itemId: widget.itemId,
      detail: detail,
      coverHeaders: coverHeaders,
      actions: _Actions(
        sourceId: widget.sourceId,
        itemId: widget.itemId,
        detail: detail,
        coverHeaders: coverHeaders,
        mediaType: widget.mediaType,
        readerLocation: widget.readerLocation,
        progressLabel: widget.progressLabel,
        extraActions: widget.extraActions,
      ),
    );
    final unitsHeader = _unitsHeading(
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
          ? const Icon(Icons.bookmark, semanticLabel: '上次读到')
          : read
          ? Icon(Icons.check, color: muted, semanticLabel: '已读')
          : null;
      final download = _downloadMark(downloaded[unit.id], muted);
      return ListTile(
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

  Widget _unitsHeading(Widget title, Widget action) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(children: [title, const Spacer(), action]),
    ),
  );

  Widget _loadingHeader(BuildContext context) => Padding(
    padding: _Header.padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonCover(
              width: _Header.coverWidth,
              aspectRatio: _Header.coverAspectRatio,
            ),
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

  Widget _layout({
    required Widget appBarTitle,
    required Widget header,
    required Widget unitsHeader,
    Widget? groupChips,
    required int unitCount,
    required IndexedWidgetBuilder unitTile,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final material =
            AppPlatformStyle.of(context) == AppPlatformStyle.material;
        final twoColumns = material
            ? WindowClass.of(context) == WindowClass.expanded
            : constraints.maxWidth >= detailTwoColumnMinWidth;
        final unitList = unitCount == 0
            ? const SliverToBoxAdapter(child: ListTile(title: Text('没有章节')))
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
            leading: _fallbackBack(context),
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
          leading: _fallbackBack(context),
          titleWidget: appBarTitle,
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                key: const ValueKey('detail-info-column'),
                width: material
                    ? (constraints.maxWidth * .45).clamp(0.0, 360.0)
                    : 360,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: header,
                ),
              ),
              const VerticalDivider(width: 1),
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
        DownloadStatus.done => Icon(
          Icons.download_done,
          color: muted,
          semanticLabel: '已下载',
        ),
        DownloadStatus.queued || DownloadStatus.running => Icon(
          Icons.downloading,
          color: muted,
          semanticLabel: '下载中',
        ),
        _ => null,
      };
}

class _Header extends StatefulWidget {
  static const padding = EdgeInsets.fromLTRB(16, 8, 16, 0);
  static const coverWidth = 112.0;
  static const coverAspectRatio = coverWidth / 156;

  const _Header({
    required this.sourceId,
    required this.itemId,
    required this.detail,
    required this.coverHeaders,
    required this.actions,
  });

  final String sourceId;
  final String itemId;
  final Detail detail;
  final Headers? coverHeaders;
  final Widget actions;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final status = switch (detail.status) {
      SeriesStatus.ongoing => '连载中',
      SeriesStatus.completed => '已完结',
      SeriesStatus.unknown => null,
    };
    final description = detail.description?.trim();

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
                width: _Header.coverWidth,
                aspectRatio: _Header.coverAspectRatio,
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
                      Chip(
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
                  Chip(label: Text(t), visualDensity: VisualDensity.compact),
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
          if (detail.links.isNotEmpty)
            Consumer(
              builder: (context, ref, _) {
                final installed = ref.watch(installedSourcesProvider()).value;
                if (installed == null) return const SizedBox.shrink();
                final source = findInstalledSource(installed, widget.sourceId);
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
                        ActionChip(
                          label: Text(item.title),
                          onPressed: () =>
                              followSourceAppLink(context, source, item.link),
                        ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 12),
          widget.actions,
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            mediaType == MediaType.video
                ? (n == 0 ? '所选剧集都已下载或已在队列中' : '已加入下载队列（$n 集）')
                : (n == 0 ? '所选章节都已下载或已在队列中' : '已加入下载队列（$n 章）'),
          ),
        ),
      );
  }

  Future<void> _toggleLibrary(WidgetRef ref, bool inLibrary) async {
    final repo = ref.read(libraryRepositoryProvider);
    if (inLibrary) {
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
                  ? () => _toggleLibrary(ref, inLibrary)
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
                onPressed: unitGroupsOf(detail).every((g) => g.units.isEmpty)
                    ? null
                    : () => _download(context),
                child: const Text('下载'),
              ),
            ...?extraActions?.call(context, detail, coverHeaders),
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
