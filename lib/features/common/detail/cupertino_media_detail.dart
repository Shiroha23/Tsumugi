part of 'media_detail_page.dart';

// iOS 的详情页（docs/design/ios.md §5.3、§5.24，画板 iOS-Final-1 第 3 页、
// iOS-Final-5 第 3 页）。

/// 封面宽按类别固定，手机与 iPad 各一组（ios.md §5.3）。
Size _cupertinoCoverSize(
  double? aspectRatio,
  CoverShape declared, {
  required bool pad,
}) => _coverSizeFor(
  aspectRatio,
  declared,
  (shape) => switch (shape) {
    CoverShape.portrait => pad ? 160 : 132,
    CoverShape.square => pad ? 213 : 176,
    CoverShape.landscape => pad ? 320 : 256,
  },
);

/// 主按钮与两个圆钮。手机上主按钮占满剩余宽，iPad 上按文字取宽。
Widget _cupertinoActionRow(
  BuildContext context, {
  required Widget primary,
  required List<Widget> others,
}) {
  final row = Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: others);
  if (cupertinoLargeText(context)) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [primary, row],
    );
  }
  final compact = WindowClass.of(context) == WindowClass.compact;
  return Row(
    spacing: 8,
    children: [
      if (compact) Expanded(child: primary) else Flexible(child: primary),
      row,
    ],
  );
}

/// 页面框架，加载中与加载后共用：手机上封面居中、信息在下；iPad 上封面在左、
/// 信息在右，操作行与封面底边对齐，封面更矮时跟在信息后面。
class _CupertinoDetailFrame extends StatelessWidget {
  const _CupertinoDetailFrame({
    this.menu = const [],
    required this.cover,
    required this.title,
    required this.meta,
    required this.actions,
    this.about = const [],
    required this.heading,
    this.groups,
    required this.unitCount,
    required this.unitBuilder,
  });

  final List<DetailAction> menu;
  final Widget cover;
  final Widget title;
  final List<Widget> meta;
  final Widget actions;

  /// 简介、标签与链接。
  final List<Widget> about;
  final Widget heading;
  final Widget? groups;
  final int unitCount;

  /// [grid] 为 iPad 上的一格，否则是列表里的一行。
  final Widget Function(BuildContext context, int index, {required bool grid})
  unitBuilder;

  @override
  Widget build(BuildContext context) {
    final compact = WindowClass.of(context) == WindowClass.compact;
    final insets = cupertinoPageInsets(context);
    final type = AppTypography.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final width =
        MediaQuery.sizeOf(context).width -
        (CupertinoPadScope.of(context)?.inset ?? 0);
    // 字号放大后减少章节的列数（§8）。
    final columns = cupertinoLargeText(context) ? math.max(1, width ~/ 400) : 3;
    final noteLines = Localizations.localeOf(context).languageCode == 'zh'
        ? 1
        : 2;
    final info = DefaultTextStyle.merge(
      style: type.body.copyWith(color: AppColors.of(context).textSecondary),
      textAlign: compact ? TextAlign.center : null,
      child: Column(
        crossAxisAlignment: compact
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        // 信息行自带上下各 4 的触控区（AppTextLink.linkInset）。
        spacing: compact ? 0 : 4,
        children: [
          DefaultTextStyle.merge(
            style: compact
                ? type.pageTitle
                : type.pageTitle.copyWith(fontSize: 28, height: 34 / 28),
            child: title,
          ),
          ...meta,
        ],
      ),
    );
    final head = compact
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: cover),
              const SizedBox(height: 14),
              info,
              const SizedBox(height: 6),
              actions,
              for (final child in about) ...[const SizedBox(height: 10), child],
            ],
          )
        : _CoverBeside(
            gap: 24,
            cover: cover,
            // 高度不小于封面，多出的空隙留在操作行上方。
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info,
                      for (final (i, child) in about.indexed) ...[
                        SizedBox(height: i == 0 ? 4 : 8),
                        child,
                      ],
                    ],
                  ),
                ),
                actions,
              ],
            ),
          );
    return AppPage.sliver(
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
          padding: insets.copyWith(top: 8),
          sliver: SliverToBoxAdapter(child: head),
        ),
        // 标题行的触控区高 44，比文字高出的部分算在间距里。
        SliverPadding(
          padding: insets.copyWith(top: compact ? 4 : 14, bottom: 2),
          sliver: SliverToBoxAdapter(child: heading),
        ),
        if (groups case final groups?)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 10),
            sliver: SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: insets,
                child: groups,
              ),
            ),
          ),
        if (unitCount == 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 24),
              child: CupertinoStatusView(
                icon: Icons.list,
                title: context.l10n.noChapters,
              ),
            ),
          )
        else
          SliverPadding(
            padding: insets,
            sliver: compact
                ? CupertinoSliverGroup.card(
                    itemCount: unitCount,
                    itemBuilder: (context, i) =>
                        unitBuilder(context, i, grid: false),
                  )
                : SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      // 一行标题加上下各 13；大字号时右侧的文字在标题下一行，
                      // 英文的「读到第几页」一行放不下，留两行。
                      mainAxisExtent:
                          26 +
                          scaler.scale(17) * 22 / 17 +
                          (cupertinoLargeText(context)
                              ? 2 + scaler.scale(13) * 22 / 17 * noteLines
                              : 0),
                    ),
                    itemCount: unitCount,
                    itemBuilder: (context, i) =>
                        unitBuilder(context, i, grid: true),
                  ),
          ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }
}

/// 封面在左，[child] 占满右侧，高度不小于封面。封面的尺寸由图片决定，
/// 所以要先排封面；不用 IntrinsicHeight，因为简介要按实际宽度判断是否截断，
/// 展开时还要逐帧变高。
class _CoverBeside extends MultiChildRenderObjectWidget {
  _CoverBeside({
    required this.gap,
    required Widget cover,
    required Widget child,
  }) : super(children: [cover, child]);

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCoverBeside(gap, Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCoverBeside renderObject,
  ) => renderObject.update(gap, Directionality.of(context));
}

class _CoverBesideData extends ContainerBoxParentData<RenderBox> {}

class _RenderCoverBeside extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CoverBesideData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CoverBesideData> {
  _RenderCoverBeside(this._gap, this._direction);

  double _gap;
  TextDirection _direction;

  void update(double gap, TextDirection direction) {
    if (gap == _gap && direction == _direction) return;
    _gap = gap;
    _direction = direction;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CoverBesideData) {
      child.parentData = _CoverBesideData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final cover = firstChild!
      ..layout(const BoxConstraints(), parentUsesSize: true);
    final child = lastChild!
      ..layout(
        BoxConstraints(
          minWidth: math.max(0, width - cover.size.width - _gap),
          maxWidth: math.max(0, width - cover.size.width - _gap),
          minHeight: cover.size.height,
        ),
        parentUsesSize: true,
      );
    final ltr = _direction == TextDirection.ltr;
    (cover.parentData! as _CoverBesideData).offset = Offset(
      ltr ? 0 : width - cover.size.width,
      0,
    );
    (child.parentData! as _CoverBesideData).offset = Offset(
      ltr ? cover.size.width + _gap : 0,
      0,
    );
    size = constraints.constrain(Size(width, child.size.height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// 封面的阴影：0 8 20，18%。
class _CupertinoCoverShadow extends StatelessWidget {
  const _CupertinoCoverShadow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      // 占位底色是半透明的，垫一层页面底色，免得透出阴影。
      color: Theme.of(context).scaffoldBackgroundColor,
      borderRadius: BorderRadius.circular(AppTokens.coverRadius(context)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2E000000),
          offset: Offset(0, 8),
          blurRadius: 20,
        ),
      ],
    ),
    child: child,
  );
}

/// 最多 3 行的简介；放不下时行尾显示「更多」，点一下展开或收起。
class _CupertinoDescription extends StatefulWidget {
  const _CupertinoDescription(this.text);

  final String text;

  @override
  State<_CupertinoDescription> createState() => _CupertinoDescriptionState();
}

class _CupertinoDescriptionState extends State<_CupertinoDescription> {
  static const _lines = 3;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.of(context).body.copyWith(
      height: 1.45,
      // 画板为 #3C3C43，即 secondaryLabel 去掉透明度。
      color: CupertinoColors.secondaryLabel
          .resolveFrom(context)
          .withValues(alpha: 1),
    );
    final background = Theme.of(context).scaffoldBackgroundColor;
    final text = Text(
      widget.text,
      style: style,
      maxLines: _expanded ? null : _lines,
      overflow: _expanded ? null : TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: boldAwareStyle(
              context,
              DefaultTextStyle.of(context).style.merge(style),
            ),
          ),
          maxLines: _lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: box.maxWidth);
        final clipped = painter.didExceedMaxLines;
        painter.dispose();
        if (!clipped) return text;
        final content = Stack(
          alignment: AlignmentDirectional.bottomEnd,
          children: [
            SizedBox(width: double.infinity, child: text),
            if (!_expanded)
              // 读屏读到的已经是全文。
              ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [background.withValues(alpha: 0), background],
                      stops: const [0, .4],
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: MediaQuery.textScalerOf(context).scale(32),
                    ),
                    child: Text(
                      context.l10n.more,
                      style: style.copyWith(
                        color: AppColors.of(context).accent,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = !_expanded),
          child: MediaQuery.disableAnimationsOf(context)
              ? content
              : AnimatedSize(
                  duration: CupertinoMotion.settle,
                  curve: CupertinoMotion.curve,
                  alignment: Alignment.topCenter,
                  child: content,
                ),
        );
      },
    );
  }
}

class _CupertinoDetail extends ConsumerWidget {
  const _CupertinoDetail({
    required this.sourceId,
    required this.detail,
    required this.coverHeaders,
    required this.coverShape,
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
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = WindowClass.of(context) != WindowClass.compact;
    final type = AppTypography.of(context);
    final sourceName = ref.watch(
      installedSourcesProvider().select(
        (sources) =>
            findInstalledSource(sources.value ?? const [], sourceId)?.name,
      ),
    );
    final facts = <Widget>[
      if (detail.author case final author?) Text(author),
      if (sourceName != null)
        AppTextLink(
          sourceName,
          onTap: () => context.push(SourceHomeRoutes.path(sourceId)),
        ),
      if (_statusLabel(detail.status, context.l10n) case final status?)
        Text(status),
    ];
    final description = detail.description?.trim() ?? '';
    return _CupertinoDetailFrame(
      menu: menu,
      cover: _CupertinoCoverShadow(
        child: CoverImage(
          sourceId: sourceId,
          url: detail.cover,
          headers: coverHeaders,
          sizeOf: (aspectRatio) =>
              _cupertinoCoverSize(aspectRatio, coverShape, pad: pad),
        ),
      ),
      title: AppSelectableText(detail.title),
      meta: [
        if (facts.isNotEmpty)
          Wrap(
            alignment: pad ? WrapAlignment.start : WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (i, fact) in facts.indexed) ...[
                if (i > 0)
                  // 居中时行尾的空格会被去掉，用边距代替。
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: ExcludeSemantics(child: Text('·')),
                  ),
                fact,
              ],
            ],
          ),
        if (detail.updatedAt case final updated?)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              context.l10n.updatedAt(updated),
              style: type.supporting,
            ),
          ),
      ],
      actions: actions,
      about: [
        if (description.isNotEmpty) _CupertinoDescription(description),
        if (detail.tags.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in detail.tags) AppChip(label: Text(tag)),
            ],
          ),
        if (detail.links.isNotEmpty)
          _DetailLinks(sourceId: sourceId, detail: detail),
      ],
      // 一行放不下（放大字号、英文）时，排序换到下一行。
      heading: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: context.l10n.chapters,
                  style: type.groupTitle,
                  children: [
                    TextSpan(
                      text: '  ${units.length}',
                      style: type.body.copyWith(
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            CupertinoActionButton(
              label: descending
                  ? context.l10n.descending
                  : context.l10n.ascending,
              alignment: AlignmentDirectional.centerEnd,
              onPressed: onToggleOrder,
            ),
          ],
        ),
      ),
      groups: groups.length < 2
          ? null
          : Row(
              spacing: 8,
              children: [
                for (final (i, item) in groups.indexed)
                  AppChoiceChip(
                    label: Text(item.name),
                    selected: i == group,
                    onSelected: (_) => onGroup(i),
                  ),
              ],
            ),
      unitCount: units.length,
      unitBuilder: _unit,
    );
  }

  Widget _unit(BuildContext context, int index, {required bool grid}) {
    final colors = AppColors.of(context);
    final unit = units[index];
    final current = progress?.unitId == unit.id;
    final seen = !current && read.contains(unit.id);
    final row = CupertinoGroupRow(
      title: Text(
        unit.title,
        semanticsLabel: seen ? context.l10n.unitReadLabel(unit.title) : null,
        maxLines: grid ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: current
              ? colors.accent
              : seen
              ? colors.textSecondary
              : null,
          fontWeight: current && grid
              ? systemWeight(context, FontWeight.w600)
              : null,
        ),
      ),
      value: _note(context.l10n, unit, current: current, grid: grid),
      valueSize: grid ? 13 : 17,
      onTap: () => onOpen(unit),
    );
    return grid ? CupertinoCard(child: row) : row;
  }

  /// 右侧的说明：读到的位置、下载状态，其余为更新时间（iPad 的格子里放不下，不显示）。
  String? _note(
    AppLocalizations l10n,
    Unit unit, {
    required bool current,
    required bool grid,
  }) {
    if (current) {
      final position = _progressPosition(progress!, l10n);
      return [
        progress!.item.mediaType == MediaType.video
            ? (position == null
                  ? l10n.lastWatchedHere
                  : l10n.watchedTo(position))
            : (position == null ? l10n.lastReadHere : l10n.readTo(position)),
        // 加入下载后没有别的提示。
        if (!grid &&
            const {
              DownloadStatus.queued,
              DownloadStatus.running,
            }.contains(downloads[unit.id]))
          l10n.downloading,
      ].join(' · ');
    }
    return switch (downloads[unit.id]) {
      DownloadStatus.done => l10n.downloaded,
      DownloadStatus.queued || DownloadStatus.running => l10n.downloading,
      _ => grid ? null : unit.updatedAt,
    };
  }
}

/// 加载中的详情：各部分的位置与加载后相同；从网格进入时先显示标题。
class _CupertinoDetailSkeleton extends StatelessWidget {
  const _CupertinoDetailSkeleton({required this.title, required this.cover});

  final String title;
  final Size cover;

  @override
  Widget build(BuildContext context) => _CupertinoDetailFrame(
    cover: SkeletonCover(width: cover.width, aspectRatio: cover.aspectRatio),
    title: title.isEmpty ? _line(144) : Text(title),
    meta: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTextLink.linkInset),
        child: _line(180),
      ),
    ],
    actions: _cupertinoActionRow(
      context,
      primary: const SkeletonBox(width: 190, height: 50, radius: 25),
      others: const [
        SkeletonBox(width: 50, height: 50, radius: 25),
        SkeletonBox(width: 50, height: 50, radius: 25),
      ],
    ),
    about: [
      DefaultTextStyle.merge(
        style: AppTypography.of(context).body.copyWith(height: 1.45),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonLine(width: double.infinity),
            SkeletonLine(width: 160),
          ],
        ),
      ),
    ],
    heading: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: DefaultTextStyle.merge(
          style: AppTypography.of(context).groupTitle,
          child: _line(80),
        ),
      ),
    ),
    unitCount: 12,
    unitBuilder: (context, _, {required grid}) => grid
        ? const SkeletonBox(radius: 12, card: true)
        : CupertinoGroupRow(
            title: Container(
              width: 96,
              height: 12,
              margin: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
  );

  /// 骨架行靠左画；包一层使它在居中的手机布局里也居中。
  static Widget _line(double width) => SizedBox(
    width: width,
    child: SkeletonLine(width: width),
  );
}
