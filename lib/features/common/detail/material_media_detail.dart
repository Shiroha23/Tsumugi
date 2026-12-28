part of 'media_detail_page.dart';

// 安卓的详情页（docs/design/android.md §5.3、画板 A1-3、A4-3）。

const _materialCoverRadius = BorderRadius.all(Radius.circular(12));

/// 章节行的高度。
const _materialUnitHeight = 52.0;

/// 标签多于这个数时放到封面下方，避免头部右侧被拉得很长。
const _tagsBesideCover = 4;

/// 主按钮第二行：「第 12 话 · 第 9 页」「第 3 集 · 12:34」。
String _materialProgress(ItemProgress p, AppLocalizations l10n) =>
    [p.unitTitle, ?_progressPosition(p, l10n)].join(' · ');

TextStyle _materialTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.headlineSmall!.copyWith(height: 30 / 24);

/// 章节部分的排法：[insets] 为左右边距，[columns] 为网格列数，null 时是列表。
typedef _UnitsBuilder = List<Widget> Function(EdgeInsets insets, int? columns);

/// 窄屏为一列；≥ 840 时左栏为作品信息、右栏为章节网格，各自滚动。
class _MaterialDetailFrame extends StatelessWidget {
  const _MaterialDetailFrame({
    required this.leading,
    this.menu = const [],
    required this.info,
    required this.units,
  });

  final Widget? leading;
  final List<DetailAction> menu;
  final List<Widget> info;
  final _UnitsBuilder units;

  static const _gap = 24.0;

  /// 左栏的按钮比内容向外多出的距离，使图标与内容对齐。
  static const _barOutset = 12.0;

  /// 两栏所需的内容宽度：左栏 360，右栏至少放两列章节。
  /// 导航轨展开时窗口要到 1040，更窄时排成一列。
  static const _twoColumnMinWidth = 760.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        WindowClass.of(context) == WindowClass.expanded &&
            constraints.maxWidth >= _twoColumnMinWidth
        ? _twoColumns(context, constraints.maxWidth)
        : _oneColumn(context),
  );

  Widget _infoColumn() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: info);

  static const _end = SliverPadding(padding: EdgeInsets.only(bottom: 24));

  Widget _oneColumn(BuildContext context) {
    final insets = materialPageInsets(context, besideRail: false);
    return AppPage.sliver(
      leading: leading,
      actions: [
        for (final action in menu)
          AppPageAction(
            label: action.label,
            icon: action.icon,
            overflow: true,
            onPressed: action.onPressed,
          ),
      ],
      slivers: [
        SliverPadding(
          padding: insets,
          sliver: SliverToBoxAdapter(child: _infoColumn()),
        ),
        ...units(insets, null),
        _end,
      ],
    );
  }

  Widget _twoColumns(BuildContext context, double width) {
    final insets = materialPageInsets(context, besideRail: false);
    const infoWidth = 360.0;
    // 画板 568 宽放 3 列。
    final unitsWidth = width - insets.horizontal - infoWidth - _gap;
    final columns = ((unitsWidth + 8) / (160 + 8)).floor();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: insets.left - _barOutset),
            SizedBox(
              key: const ValueKey('detail-info-column'),
              width: infoWidth + 2 * _barOutset,
              child: Column(
                children: [
                  _bar(context),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        _barOutset,
                        14,
                        _barOutset,
                        24,
                      ),
                      child: _infoColumn(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: _gap - _barOutset),
            Expanded(
              child: CustomScrollView(
                key: const ValueKey('detail-units-column'),
                slivers: [
                  const SliverPadding(padding: EdgeInsets.only(top: 4)),
                  ...units(EdgeInsets.only(right: insets.right), columns),
                  _end,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(BuildContext context) => SizedBox(
    height: 64,
    child: Row(
      children: [
        leading ??
            AppIconButton(
              label: context.l10n.back,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
        const Spacer(),
        if (menu.isNotEmpty)
          AppMenuButton<DetailAction>(
            tooltip: context.l10n.more,
            items: [
              for (final action in menu)
                AppMenuItem(
                  value: action,
                  label: action.label,
                  icon: action.icon,
                ),
            ],
            onSelected: (action) => action.onPressed?.call(),
          ),
      ],
    ),
  );
}

/// 封面在左、文字在右。
Widget _materialHead(Widget cover, List<Widget> info) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: 16,
  children: [
    cover,
    Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: info,
        ),
      ),
    ),
  ],
);

/// 「章节（16）」与右侧的正序 / 倒序，高 48。
Widget _materialUnitsHeading(
  EdgeInsets insets, {
  required Widget title,
  Widget? action,
}) => SliverPadding(
  padding: insets.copyWith(left: insets.left + 4, right: insets.right - 8),
  sliver: SliverToBoxAdapter(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(child: title),
          ?action,
        ],
      ),
    ),
  ),
);

SliverGridDelegate _materialUnitGrid(BuildContext context, int columns) =>
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      mainAxisExtent: AppGridCell.heightOf(context),
    );

class _MaterialDetail extends ConsumerStatefulWidget {
  const _MaterialDetail({
    required this.sourceId,
    required this.detail,
    required this.coverHeaders,
    required this.coverShape,
    required this.leading,
    required this.actions,
    required this.menu,
    required this.groups,
    required this.group,
    required this.onGroup,
    required this.units,
    required this.descending,
    required this.onToggleOrder,
    required this.progress,
    required this.read,
    required this.downloads,
    required this.onOpen,
  });

  final String sourceId;
  final Detail detail;
  final Headers? coverHeaders;
  final CoverShape coverShape;
  final Widget? leading;
  final Widget actions;
  final List<DetailAction> menu;
  final List<UnitGroup> groups;
  final int group;
  final ValueChanged<int> onGroup;

  /// 当前线路的章节，已按 [descending] 排好。
  final List<Unit> units;
  final bool descending;
  final VoidCallback onToggleOrder;
  final ItemProgress? progress;
  final Set<String> read;
  final Map<String, DownloadStatus> downloads;
  final ValueChanged<Unit> onOpen;

  @override
  ConsumerState<_MaterialDetail> createState() => _MaterialDetailState();
}

class _MaterialDetailState extends ConsumerState<_MaterialDetail> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => _MaterialDetailFrame(
    leading: widget.leading,
    menu: widget.menu,
    info: _info(context),
    units: _units,
  );

  List<Widget> _info(BuildContext context) {
    final detail = widget.detail;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final body = theme.textTheme.bodyMedium!.copyWith(color: muted);
    final sourceName = ref.watch(
      installedSourcesProvider().select(
        (sources) => findInstalledSource(
          sources.value ?? const [],
          widget.sourceId,
        )?.name,
      ),
    );
    final status = [
      ?_statusLabel(detail.status, context.l10n),
      if (detail.updatedAt case final updated?) context.l10n.updatedAt(updated),
    ].join(' · ');
    final tags = detail.tags.isEmpty
        ? null
        : Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in detail.tags) AppChip(label: Text(tag)),
            ],
          );
    final tagsBeside = detail.tags.length <= _tagsBesideCover;
    final description = detail.description?.trim() ?? '';
    return [
      _materialHead(
        CoverImage(
          sourceId: widget.sourceId,
          url: detail.cover,
          headers: widget.coverHeaders,
          borderRadius: _materialCoverRadius,
          sizeOf: (aspectRatio) => _coverSize(aspectRatio, widget.coverShape),
        ),
        [
          AppSelectableText(detail.title, style: _materialTitleStyle(context)),
          // 源名的触控区会盖到上下两行文字上。
          if (detail.author case final author?)
            IgnorePointer(child: Text(author, style: body)),
          if (sourceName != null)
            AppTextLink(
              '$sourceName ›',
              semanticLabel: sourceName,
              onTap: () => context.push(SourceHomeRoutes.path(widget.sourceId)),
            ),
          if (status.isNotEmpty)
            IgnorePointer(
              child: Text(status, style: AppTypography.of(context).supporting),
            ),
          if (tags != null && tagsBeside)
            Padding(padding: const EdgeInsets.only(top: 2), child: tags),
        ],
      ),
      const SizedBox(height: 14),
      if (tags != null && !tagsBeside) ...[tags, const SizedBox(height: 14)],
      widget.actions,
      if (description.isNotEmpty) ...[
        const SizedBox(height: 14),
        AppFocusRing(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Text(
              description,
              maxLines: _expanded ? null : 3,
              overflow: _expanded ? null : TextOverflow.ellipsis,
              style: body.copyWith(height: 21 / 14),
            ),
          ),
        ),
      ],
      if (detail.links.isNotEmpty)
        _DetailLinks(sourceId: widget.sourceId, detail: detail),
      const SizedBox(height: 6),
    ];
  }

  List<Widget> _units(EdgeInsets insets, int? columns) {
    final units = widget.units;
    return [
      _materialUnitsHeading(
        insets,
        title: Semantics(
          header: true,
          child: Text(
            context.l10n.chaptersCount(units.length),
            style: AppTypography.of(context).groupTitle,
          ),
        ),
        action: AppButton(
          variant: AppButtonVariant.text,
          icon: columns == null ? const Icon(Icons.swap_vert) : null,
          onPressed: widget.onToggleOrder,
          child: Text(
            widget.descending
                ? context.l10n.descending
                : context.l10n.ascending,
          ),
        ),
      ),
      if (widget.groups.length > 1)
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: insets.copyWith(bottom: columns == null ? 0 : 8),
            child: Row(
              spacing: 8,
              children: [
                for (final (i, group) in widget.groups.indexed)
                  AppChoiceChip(
                    label: Text(groupText(context.l10n, group.name)),
                    selected: i == widget.group,
                    onSelected: (_) => widget.onGroup(i),
                  ),
              ],
            ),
          ),
        ),
      if (units.isEmpty)
        SliverToBoxAdapter(
          child: MaterialStatusView(
            icon: Icons.list,
            title: context.l10n.noChapters,
            top: 24,
          ),
        )
      else if (columns == null)
        SliverList.builder(
          itemCount: units.length,
          itemBuilder: (context, i) => _row(context, units[i], insets),
        )
      else
        SliverPadding(
          padding: insets,
          sliver: SliverGrid.builder(
            gridDelegate: _materialUnitGrid(context, columns),
            itemCount: units.length,
            itemBuilder: (context, i) => _cell(context, units[i]),
          ),
        ),
    ];
  }

  bool _isCurrent(Unit unit) => widget.progress?.unitId == unit.id;

  TextStyle _titleStyle(BuildContext context, Unit unit) {
    final scheme = Theme.of(context).colorScheme;
    return _isCurrent(unit)
        ? TextStyle(
            fontWeight: FontWeight.w600,
            color: scheme.onSecondaryContainer,
          )
        : TextStyle(color: _isRead(unit) ? scheme.onSurfaceVariant : null);
  }

  bool _isRead(Unit unit) => widget.read.contains(unit.id);

  String? _titleLabel(Unit unit) => _isRead(unit) && !_isCurrent(unit)
      ? context.l10n.unitReadLabel(unit.title)
      : null;

  /// 当前章节的「读到第 9 页」。
  String? _position(Unit unit) {
    if (!_isCurrent(unit)) return null;
    final progress = widget.progress!;
    final position = _progressPosition(progress, context.l10n);
    if (progress.item.mediaType == MediaType.video) {
      return position == null
          ? context.l10n.lastWatchedHere
          : context.l10n.watchedTo(position);
    }
    return position == null
        ? context.l10n.lastReadHere
        : context.l10n.readTo(position);
  }

  Widget? _downloadMark(Unit unit) => switch (widget.downloads[unit.id]) {
    DownloadStatus.done => AppIcon(
      Icons.download_outlined,
      size: 18,
      semanticLabel: context.l10n.downloaded,
    ),
    DownloadStatus.queued || DownloadStatus.running => AppIcon(
      Icons.downloading,
      size: 18,
      semanticLabel: context.l10n.downloading,
    ),
    _ => null,
  };

  Widget _row(BuildContext context, Unit unit, EdgeInsets insets) {
    final scheme = Theme.of(context).colorScheme;
    final note = _position(unit) ?? unit.updatedAt;
    final mark = _downloadMark(unit);
    return AppListTile(
      minTileHeight: _materialUnitHeight,
      padding: EdgeInsets.symmetric(horizontal: insets.left + 4),
      selected: _isCurrent(unit),
      selectedTileColor: scheme.secondaryContainer,
      selectedColor: scheme.onSecondaryContainer,
      title: Text(
        unit.title,
        semanticsLabel: _titleLabel(unit),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _titleStyle(context, unit),
      ),
      trailing: note == null && mark == null
          ? null
          : IconTheme.merge(
              data: IconThemeData(color: scheme.onSurfaceVariant),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (note != null)
                    // 源返回的更新时间可能很长，不能挤掉标题。
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .4,
                      ),
                      child: Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.of(context).supporting,
                      ),
                    ),
                  ?mark,
                ],
              ),
            ),
      onTap: () => widget.onOpen(unit),
    );
  }

  Widget _cell(BuildContext context, Unit unit) => AppGridCell(
    selected: _isCurrent(unit),
    title: unit.title,
    semanticLabel: _titleLabel(unit),
    titleStyle: _titleStyle(context, unit).copyWith(fontSize: 15),
    note: _position(unit),
    trailing: _downloadMark(unit),
    onTap: () => widget.onOpen(unit),
  );
}

/// 加载中的详情：各部分的位置与加载后相同；从网格进入时先显示标题。
class _MaterialDetailSkeleton extends StatelessWidget {
  const _MaterialDetailSkeleton({
    required this.title,
    required this.leading,
    required this.cover,
  });

  final String title;
  final Widget? leading;
  final Size cover;

  @override
  Widget build(BuildContext context) => _MaterialDetailFrame(
    leading: leading,
    info: [
      _materialHead(
        SkeletonCover(width: cover.width, aspectRatio: cover.aspectRatio),
        [
          DefaultTextStyle.merge(
            style: _materialTitleStyle(context),
            child: title.isEmpty ? const SkeletonLine(width: 144) : Text(title),
          ),
          DefaultTextStyle.merge(
            style: Theme.of(context).textTheme.bodyMedium,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [SkeletonLine(width: 72), SkeletonLine(width: 96)],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      const Row(
        spacing: 8,
        children: [
          Expanded(child: SkeletonBox(height: 56, radius: 28)),
          SkeletonBox(width: 56, height: 56, radius: 16),
          SkeletonBox(width: 56, height: 56, radius: 16),
        ],
      ),
      const SizedBox(height: 14),
      DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyMedium,
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonLine(width: double.infinity),
            SkeletonLine(width: double.infinity),
            SkeletonLine(width: 160),
          ],
        ),
      ),
      const SizedBox(height: 6),
    ],
    units: (insets, columns) => [
      _materialUnitsHeading(
        insets,
        title: DefaultTextStyle.merge(
          style: AppTypography.of(context).groupTitle,
          child: const SkeletonLine(width: 92),
        ),
      ),
      if (columns == null)
        SliverList.builder(
          itemCount: 12,
          itemBuilder: (_, _) => Container(
            height: _materialUnitHeight,
            alignment: AlignmentDirectional.centerStart,
            padding: EdgeInsets.symmetric(horizontal: insets.left + 4),
            child: const SkeletonLine(width: 96),
          ),
        )
      else
        SliverPadding(
          padding: insets,
          sliver: SliverGrid.builder(
            gridDelegate: _materialUnitGrid(context, columns),
            itemCount: 12,
            itemBuilder: (_, _) => const SkeletonBox(radius: 12, card: true),
          ),
        ),
    ],
  );
}
