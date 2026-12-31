import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/export/export_models.dart';
import '../../../shared/history/providers.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/bold_text.dart';
import '../../../shared/ui/cupertino_layout.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/widgets/skeleton.dart';
import '../../../sources/model/common.dart';
import '../../common/cupertino_media_controls.dart';
import 'video_playlist.dart';

/// 视频页的选集：标题、倒序、线路切换与当前线路的剧集。
class VideoEpisodePanel extends StatefulWidget {
  const VideoEpisodePanel({
    super.key,
    required this.playlist,
    required this.current,
    required this.readUnitIds,
    this.downloaded = const {},
    this.progress,
    required this.onOpen,
    required this.onSwitchLine,
    this.info,
    this.phone = false,
    this.horizontal = 16,
    this.fixedHeader = false,
    this.shrinkWrap = false,
    this.controller,
  });

  /// 为 null 时显示骨架。
  final VideoPlaylist? playlist;

  /// 正在播放的剧集；详情中找不到时为 null（只显示第一条线路，不高亮）。
  final EpisodeLocation? current;
  final Set<String> readUnitIds;
  final Set<String> downloaded;

  /// 作品最近的进度；Windows 在对应的剧集右侧写「看到 12:04」。
  final ItemProgress? progress;
  final ValueChanged<EpisodeLocation> onOpen;
  final ValueChanged<int> onSwitchLine;

  /// 放在选集上面的作品信息。
  final Widget? info;

  /// 手机：线路收进标题行的菜单，不单独占一行。
  final bool phone;

  /// 左右边距。
  final double horizontal;

  /// [info] 与标题固定，只滚动剧集。
  final bool fixedHeader;

  /// 安卓：放在底部面板里时按内容取高。
  final bool shrinkWrap;

  /// 代替面板自己的滚动控制器。
  final ScrollController? controller;

  @override
  State<VideoEpisodePanel> createState() => _VideoEpisodePanelState();
}

/// 剧集的排法：[columns] 列，每行高 [extent]，行距 [gap]。
typedef _Grid = ({int columns, double extent, double gap});

class _VideoEpisodePanelState extends State<VideoEpisodePanel> {
  final _scroll = ScrollController();
  bool _descending = false;
  bool _revealed = false;

  List<UnitGroup> get _lines => widget.playlist?.lines ?? const [];
  int get _line => _lines.isEmpty
      ? 0
      : (widget.current?.line ?? 0).clamp(0, _lines.length - 1);
  List<Unit> get _units => _lines.isEmpty ? const [] : _lines[_line].units;
  bool get _loading => widget.playlist == null;

  String _lineName(int i) => _lines[i].name.isEmpty
      ? context.l10n.routeNumber(i + 1)
      : groupText(context.l10n, _lines[i].name);

  void _switchTo(int i) {
    if (i != _line) widget.onSwitchLine(i);
  }

  void _toggleOrder() => setState(() => _descending = !_descending);
  String get _orderLabel =>
      _descending ? context.l10n.ascending : context.l10n.descending;

  /// 显示顺序里的第 [i] 格是这条线路的第几集。
  int _indexAt(int i) => _descending ? _units.length - 1 - i : i;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 打开时滚到正在播放的那一集；它上面的内容（作品信息）放得下时不动。
  void _reveal(double preceding, double viewport, _Grid grid) {
    final current = widget.current;
    if (_revealed || current == null || current.line != _line) return;
    _revealed = true;
    // 平板与窄窗口的信息和选集一起滚动：打开时先看到信息。
    if (!widget.phone && !widget.fixedHeader && widget.info != null) return;
    final row = _indexAt(current.index) ~/ grid.columns;
    final top = preceding + row * (grid.extent + grid.gap);
    if (top + grid.extent <= viewport) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(
        (top - (viewport - grid.extent) / 2).clamp(
          0,
          _scroll.position.maxScrollExtent,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = AppPlatformStyle.of(context);
    if (style == AppPlatformStyle.fluent) return _fluent(context);
    final material = style == AppPlatformStyle.material;
    final heading = material
        ? LayoutBuilder(
            builder: (context, box) => _materialHeading(context, box.maxWidth),
          )
        : LayoutBuilder(
            builder: (context, box) => _cupertinoHeading(context, box.maxWidth),
          );
    final bottom = MediaQuery.paddingOf(context).bottom;
    return _frame(
      context,
      heading: heading,
      bottom: (material ? 16 : 18) + bottom,
      grid: material ? _materialGrid : _cupertinoGrid,
      cell: material ? _materialCell : _cupertinoCell,
      skeletonRadius: material ? 12 : 10,
    );
  }

  double _textWidth(BuildContext context, String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// 标题、线路与排序在一行里放不下时，后两者另起一行。线路名至少留 64，不够才算放不下。
  /// [orderExtra]、[lineExtra] 为按钮里除文字以外的宽度与间距。
  bool _stackHeading(
    BuildContext context,
    double width, {
    required double title,
    required TextStyle? style,
    required double orderExtra,
    double? lineExtra,
  }) {
    var left = width - title;
    if (_units.length > 1) {
      left -= orderExtra + _textWidth(context, _orderLabel, style);
    }
    if (lineExtra != null) {
      left -=
          lineExtra +
          math.min(
            _textWidth(context, _lineName(_line), style),
            MediaQuery.textScalerOf(context).scale(64),
          );
    }
    return left < 0;
  }

  Widget _frame(
    BuildContext context, {
    required Widget heading,
    required double bottom,
    required _Grid Function(BuildContext context, double width) grid,
    required Widget Function(BuildContext context, int index) cell,
    required double skeletonRadius,
  }) => LayoutBuilder(
    builder: (context, box) {
      final info = widget.info;
      // 字号很大或窗口很矮时，固定的部分会把剧集挤没，改为一起滚动。
      final fixed =
          widget.fixedHeader &&
          !widget.shrinkWrap &&
          (info == null ||
              box.maxHeight >= 280 &&
                  MediaQuery.textScalerOf(context).scale(10) <= 13);
      final count = _loading ? 12 : _units.length;
      final list = CustomScrollView(
        controller: widget.controller ?? _scroll,
        shrinkWrap: widget.shrinkWrap,
        slivers: [
          if (!fixed) ...[
            if (info != null) SliverToBoxAdapter(child: info),
            if (widget.phone)
              PinnedHeaderSliver(
                child: ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: heading,
                ),
              )
            else
              SliverToBoxAdapter(child: heading),
          ],
          if (count == 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    context.l10n.noEpisodes,
                    style: TextStyle(
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                widget.horizontal,
                0,
                widget.horizontal,
                bottom,
              ),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final layout = grid(context, constraints.crossAxisExtent);
                  if (!_loading) {
                    _reveal(
                      constraints.precedingScrollExtent,
                      constraints.viewportMainAxisExtent,
                      layout,
                    );
                  }
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: layout.columns,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: layout.gap,
                      mainAxisExtent: layout.extent,
                    ),
                    itemCount: count,
                    itemBuilder: (context, i) => _loading
                        ? Padding(
                            // 与格子一样，占位比外观高的部分留空。
                            padding: EdgeInsets.symmetric(
                              vertical: (8 - layout.gap) / 2,
                            ),
                            child: SkeletonBox(radius: skeletonRadius),
                          )
                        : cell(context, _indexAt(i)),
                  );
                },
              ),
            ),
        ],
      );
      return fixed
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?info,
                heading,
                Expanded(child: list),
              ],
            )
          : list;
    },
  );

  bool _playing(int index) =>
      widget.current?.line == _line && widget.current?.index == index;

  bool _isDownloaded(Unit unit) => widget.downloaded.contains(unit.id);

  String? _semanticLabel(int index) {
    final unit = _units[index];
    final l10n = context.l10n;
    final label = _playing(index)
        ? l10n.unitPlayingLabel(unit.title)
        : widget.readUnitIds.contains(unit.id)
        ? l10n.unitWatchedLabel(unit.title)
        : null;
    return _isDownloaded(unit)
        ? l10n.unitDownloadedLabel(label ?? unit.title)
        : label;
  }

  /// 已下载的剧集：右上角 12 的图标，距格子外观的边 4。[inset] 为格子占位比外观多出的上边距。
  Widget _marked(Widget cell, int index, {required double inset}) {
    if (!_isDownloaded(_units[index])) return cell;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        cell,
        Positioned(
          top: 4 + inset,
          right: 4,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: AppIcon(
                Icons.download_outlined,
                size: 12,
                color:
                    _playing(index) &&
                        AppPlatformStyle.of(context) ==
                            AppPlatformStyle.material
                    ? Theme.of(context).colorScheme.onPrimary
                    : AppColors.of(context).textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 安卓（android.md §5.9）

  _Grid _materialGrid(BuildContext context, double width) => (
    columns: AppEpisodeCell.columnsFor(
      context,
      width,
      _units.map((unit) => unit.title),
    ),
    extent: AppEpisodeCell.extentOf(context),
    gap: 4,
  );

  Widget _materialCell(BuildContext context, int index) => _marked(
    AppEpisodeCell(
      title: _units[index].title,
      semanticLabel: _semanticLabel(index),
      muted: widget.readUnitIds.contains(_units[index].id),
      selected: _playing(index),
      onTap: _playing(index)
          ? null
          : () => widget.onOpen((line: _line, index: index)),
    ),
    index,
    inset: 2,
  );

  Widget _materialHeading(BuildContext context, double width) {
    final lines = _lines;
    final theme = Theme.of(context).textTheme;
    final stacked =
        !_loading &&
        _stackHeading(
          context,
          width - 2 * widget.horizontal + 8,
          title: _textWidth(
            context,
            context.l10n.selectEpisodeCount(_units.length),
            theme.titleMedium,
          ),
          style: theme.labelLarge,
          // 左右内边距 8、图标 18 与间距 4。
          orderExtra: 38,
          lineExtra: widget.phone && lines.length > 1 ? 38 : null,
        );
    final title = _loading
        ? const SkeletonBox(width: 72, height: 16)
        : Semantics(
            header: true,
            child: Text(
              context.l10n.selectEpisodeCount(_units.length),
              maxLines: 1,
              style: theme.titleMedium,
            ),
          );
    final actions = [
      if (_loading)
        const Padding(
          padding: EdgeInsets.only(right: 8),
          child: SkeletonBox(width: 56, height: 16),
        ),
      if (widget.phone && lines.length > 1)
        Flexible(
          child: _lineMenu(
            (open) => _MaterialHeaderButton(
              label: _lineName(_line),
              semanticLabel: context.l10n.routeNamed(_lineName(_line)),
              trailing: Icons.keyboard_arrow_down_rounded,
              onPressed: open,
            ),
          ),
        ),
      if (_units.length > 1)
        _MaterialHeaderButton(
          label: _orderLabel,
          leading: Icons.swap_vert_rounded,
          onPressed: _toggleOrder,
        ),
    ];
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        // 文字按钮左右各有 8 的点击区。
        padding: EdgeInsets.only(
          left: widget.horizontal,
          right: widget.horizontal - 8,
        ),
        child: stacked && actions.isNotEmpty
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  Transform.translate(
                    offset: const Offset(-8, 0),
                    child: Row(children: actions),
                  ),
                ],
              )
            : Row(
                children: [
                  title,
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: actions,
                    ),
                  ),
                ],
              ),
      ),
    );
    // 按钮组、芯片与剧集的占位都比外观高，间距相应减少。
    final Widget? picker = widget.phone || lines.length < 2
        ? null
        : lines.length <= 3
        ? Padding(
            padding: EdgeInsets.fromLTRB(
              widget.horizontal,
              0,
              widget.horizontal,
              6,
            ),
            child: AppSegmented<int>(
              expand: true,
              segments: [
                for (var i = 0; i < lines.length; i++)
                  AppSegment(value: i, label: Text(_lineName(i))),
              ],
              selected: _line,
              onChanged: _switchTo,
            ),
          )
        : Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: widget.horizontal),
              child: Row(
                spacing: 8,
                children: [
                  for (var i = 0; i < lines.length; i++)
                    AppChoiceChip(
                      label: Text(_lineName(i)),
                      selected: i == _line,
                      onSelected: (_) => _switchTo(i),
                    ),
                ],
              ),
            ),
          );
    return Padding(
      // 下边距 4 里有 2 在格子的占位中。
      padding: EdgeInsets.only(
        top: widget.shrinkWrap ? 0 : 4,
        bottom: picker == null ? 2 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [row, ?picker],
      ),
    );
  }

  Widget _lineMenu(Widget Function(VoidCallback? open) trigger) =>
      AppMenuButton<int>(
        tooltip: context.l10n.route,
        onSelected: _switchTo,
        items: [
          for (var i = 0; i < _lines.length; i++)
            AppMenuItem(value: i, selected: i == _line, label: _lineName(i)),
        ],
        triggerBuilder: trigger,
      );

  // ---------------------------------------------------------------------------
  // iOS（ios.md §5.20）

  _Grid _cupertinoGrid(BuildContext context, double width) => (
    columns: AppEpisodeCell.columnsFor(
      context,
      width,
      _units.map((unit) => unit.title),
      min: 82,
      // 带上主题的字体再量，与格子里实际显示的一致。
      style: DefaultTextStyle.of(context).style.merge(
        TextStyle(
          fontSize: 15,
          height: 20 / 15,
          letterSpacing: appleTracking(context, 15),
          fontWeight: systemWeight(context, FontWeight.w600),
        ),
      ),
    ),
    extent: math.max(
      44,
      MediaQuery.textScalerOf(context).scale(15) * 20 / 15 + 14,
    ),
    gap: 8,
  );

  Widget _cupertinoCell(BuildContext context, int index) => _marked(
    CupertinoEpisodeCell(
      title: _units[index].title,
      semanticLabel: _semanticLabel(index),
      muted: widget.readUnitIds.contains(_units[index].id),
      selected: _playing(index),
      onTap: _playing(index)
          ? null
          : () => widget.onOpen((line: _line, index: index)),
    ),
    index,
    inset: 0,
  );

  Widget _cupertinoHeading(BuildContext context, double width) {
    final colors = AppColors.of(context);
    final type = AppTypography.of(context);
    final lines = _lines;
    final titleStyle = type.groupTitle.copyWith(
      fontWeight: systemWeight(context, FontWeight.w600),
    );
    final stacked =
        !_loading &&
        (cupertinoLargeText(context) ||
            _stackHeading(
              context,
              width - 2 * widget.horizontal,
              title: _textWidth(
                context,
                '${context.l10n.episodes} ${_units.length}',
                titleStyle,
              ),
              style: TextStyle(
                fontSize: 17,
                letterSpacing: appleTracking(context, 17),
              ),
              orderExtra: 20,
              // 图标 16、间距 4 与左边的 20。
              lineExtra: widget.phone && lines.length > 1 ? 40 : null,
            ));
    final title = _loading
        ? const Align(
            alignment: AlignmentDirectional.centerStart,
            child: SkeletonBox(width: 72, height: 18, radius: 9),
          )
        : Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                text: context.l10n.episodes,
                style: titleStyle,
                children: [
                  TextSpan(
                    text: ' ${_units.length}',
                    style: TextStyle(
                      fontSize: widget.phone ? null : 15,
                      fontWeight: systemWeight(context, FontWeight.w400),
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
    final lineMenu = _lineMenu(
      (open) => CupertinoControlButton(
        label: context.l10n.routeNamed(lines.isEmpty ? '' : _lineName(_line)),
        onPressed: open,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Flexible(
              child: Text(
                lines.isEmpty ? '' : _lineName(_line),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  height: 20 / 15,
                  letterSpacing: appleTracking(context, 15),
                  color: colors.accent,
                ),
              ),
            ),
            AppIcon(Icons.unfold_more_rounded, size: 16, color: colors.accent),
          ],
        ),
      ),
    );
    final actions = [
      if (widget.phone && lines.length > 1) Flexible(child: lineMenu),
      if (_units.length > 1)
        CupertinoActionButton(
          label: _orderLabel,
          small: true,
          alignment: AlignmentDirectional.centerEnd,
          onPressed: _toggleOrder,
        ),
    ];
    final Widget? picker = widget.phone || lines.length < 2
        ? null
        : Padding(
            // 分段控件与按钮的触控区上下各多出 6–8。
            padding: const EdgeInsets.only(bottom: 4),
            child: lines.length <= 5
                ? AppSegmented<int>(
                    segments: [
                      for (var i = 0; i < lines.length; i++)
                        AppSegment(value: i, label: Text(_lineName(i))),
                    ],
                    selected: _line,
                    onChanged: _switchTo,
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: lineMenu,
                  ),
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.horizontal,
        4,
        widget.horizontal,
        picker == null ? 4 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: stacked && actions.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      Row(spacing: 20, children: actions),
                    ],
                  )
                : Row(
                    spacing: 20,
                    children: [
                      title,
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: 20,
                          children: [
                            ...actions,
                            if (_loading)
                              const SkeletonBox(
                                width: 56,
                                height: 18,
                                radius: 9,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          ?picker,
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Windows（windows.md §5.9）

  static const _fluentRow = 36.0;

  Widget _fluent(BuildContext context) {
    final lines = _lines;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(
        widget.horizontal,
        widget.info == null ? 16 : 0,
        widget.horizontal,
        10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final theme = f.FluentTheme.of(context).typography;
              final order = _units.length > 1
                  ? AppButton(
                      variant: AppButtonVariant.text,
                      onPressed: _toggleOrder,
                      child: Text(_orderLabel),
                    )
                  : null;
              final title = context.l10n.episodes;
              final stacked = _stackHeading(
                context,
                box.maxWidth,
                title: _textWidth(context, title, theme.subtitle),
                style: theme.body,
                // 按钮左右内边距 11、边框 1 与间距 8。
                orderExtra: 32,
              );
              if (!stacked || order == null) {
                return FluentSectionHeading(title, action: order);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [FluentSectionHeading(title), order],
              );
            },
          ),
          if (lines.isNotEmpty)
            AppDropdown<int>(
              value: _line,
              semanticLabel: context.l10n.route,
              isExpanded: true,
              items: [
                for (var i = 0; i < lines.length; i++)
                  AppDropdownItem(value: i, label: _lineName(i)),
              ],
              onChanged: (value) {
                if (value != null) _switchTo(value);
              },
            ),
        ],
      ),
    );
    // 没有底色和边线，与信息区连成一片。
    return _frame(
      context,
      heading: heading,
      bottom: 8,
      grid: (_, _) => (columns: 1, extent: _fluentRow, gap: 4),
      cell: _fluentCell,
      skeletonRadius: 4,
    );
  }

  Widget _fluentCell(BuildContext context, int index) {
    final theme = f.FluentTheme.of(context);
    final resources = theme.resources;
    final unit = _units[index];
    final playing = _playing(index);
    final progress = widget.progress;
    final position = progress?.unitId == unit.id ? progress!.position ?? 0 : 0;
    final status = position > 0
        ? context.l10n.watchedTo(
            formatPlaybackPosition(Duration(milliseconds: position)),
          )
        : _isDownloaded(unit)
        ? context.l10n.downloaded
        : null;
    return Semantics(
      selected: playing,
      child: f.HoverButton(
        onPressed: () {
          if (!playing) widget.onOpen((line: _line, index: index));
        },
        builder: (context, states) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: _fluentRow,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: playing || states.isHovered
                    ? resources.subtleFillColorSecondary
                    : null,
              ),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: TruncationTooltip(
                      message: unit.title,
                      child: Text(
                        unit.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: playing
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color:
                              !playing && widget.readUnitIds.contains(unit.id)
                              ? resources.textFillColorSecondary
                              : null,
                        ),
                      ),
                    ),
                  ),
                  if (status != null)
                    Text(
                      status,
                      style: theme.typography.caption?.copyWith(
                        color: resources.textFillColorSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (playing)
              Container(
                width: 3,
                height: 16,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 安卓标题行里的文字按钮：14 Medium、primary，图标 18，左右各 8 的点击区。
class _MaterialHeaderButton extends StatelessWidget {
  const _MaterialHeaderButton({
    required this.label,
    this.semanticLabel,
    this.leading,
    this.trailing,
    required this.onPressed,
  });

  final String label;
  final String? semanticLabel;
  final IconData? leading;
  final IconData? trailing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return AppFocusRing(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  if (leading != null) Icon(leading, size: 18, color: color),
                  Flexible(
                    child: Text(
                      label,
                      semanticsLabel: semanticLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                  if (trailing != null) Icon(trailing, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
