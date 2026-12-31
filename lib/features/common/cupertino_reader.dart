import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme/app_tokens.dart';
import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/model/common.dart';
import 'cupertino_media_controls.dart';
import 'native_media_controls.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../l10n/l10n.dart';

// iOS 漫画与小说阅读器共用的部分（docs/design/ios.md §5.21、§5.22）。

/// 不知道当前章节名时写在它的位置：章节列表还没取到，或取不到。
String readerChapterStatus(
  AsyncValue<Object?> chapters,
  AppLocalizations l10n,
) => switch (chapters) {
  AsyncData() => '',
  AsyncError() => l10n.chapterListFailedHint,
  _ => l10n.chapterListLoadingEllipsis,
};

/// 几行像素（RGBA）的平均亮度是否偏亮。[before] 是上次的结果，在分界附近不来回变。
@visibleForTesting
bool readerPictureIsBright(
  ByteData pixels, {
  required int width,
  required int fromRow,
  required int toRow,
  bool? before,
}) {
  final (start, end) = (fromRow * width * 4, toRow * width * 4);
  var sum = 0.0;
  for (var i = start; i < end; i += 4) {
    sum +=
        .2126 * pixels.getUint8(i) +
        .7152 * pixels.getUint8(i + 1) +
        .0722 * pixels.getUint8(i + 2);
  }
  final luma = sum / ((end - start) / 4) / 255;
  return luma > (before == null ? .5 : (before ? .45 : .55));
}

/// 阅读器的骨架：正文铺满，控件显示时上方三个、下方一条浮动控件，状态栏一起变化。
class CupertinoReaderFrame extends StatefulWidget {
  const CupertinoReaderFrame({
    super.key,
    required this.background,
    required this.pageTheme,
    this.glass,
    required this.focusNode,
    required this.onKeyEvent,
    required this.body,
    required this.showControls,
    required this.title,
    required this.subtitle,
    required this.settingsIcon,
    required this.onContents,
    this.onSettings,
    this.settings,
    required this.controls,
    this.badge,
  });

  final Color background;

  /// 正文与状态栏按它的明暗配色。
  final ThemeData pageTheme;

  /// 控件的深浅。正文是图片时为 null：iOS 26 起跟着控件后面的画面，更早的系统
  /// 跟着系统外观（ios.md §5.21「材质」）。
  final CupertinoGlassStyle? glass;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final Widget body;
  final bool showControls;
  final String title;
  final String subtitle;
  final IconData settingsIcon;
  final VoidCallback onContents;
  final VoidCallback? onSettings;

  /// 设置只有几项时从按钮处弹出菜单，不用表单；非空时不用 [onSettings]。
  final List<AppMenuItem<VoidCallback>>? settings;
  final Widget Function(CupertinoGlassStyle glass) controls;

  /// 控件隐藏时右下角的页码。
  final Widget? badge;

  @override
  State<CupertinoReaderFrame> createState() => _CupertinoReaderFrameState();
}

class _CupertinoReaderFrameState extends State<CupertinoReaderFrame> {
  Size? _size;
  double _top = 0;

  final _body = GlobalKey();
  Timer? _watch;
  bool _measuring = false;

  /// 上方与下方控件后面的画面是否偏亮；还没量过时为 null。
  bool? _topBright;
  bool? _bottomBright;

  bool get _followsPicture =>
      widget.glass == null && AppNativeControls.of(context);

  @override
  void initState() {
    super.initState();
    if (!widget.showControls) _setStatusBar(false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateWatch();
  }

  /// 系统的玻璃会随后面的画面变浅或变深，但不告诉 Flutter；图标是 Flutter 画的，
  /// 只好自己量画面的亮度，让玻璃与图标用同一个结果。
  void _updateWatch() {
    if (!_followsPicture || !widget.showControls) {
      _watch?.cancel();
      _watch = null;
    } else if (_watch == null) {
      _watch = Timer.periodic(
        const Duration(milliseconds: 400),
        (_) => _measure(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  Future<void> _measure() async {
    if (!mounted || _measuring || _watch == null) return;
    final body = _body.currentContext?.findRenderObject();
    if (body is! RenderRepaintBoundary || !body.hasSize) return;
    if (kDebugMode && body.debugNeedsPaint) return;
    _measuring = true;
    try {
      final media = MediaQuery.of(context);
      final size = body.size;
      final scale = 32 / size.shortestSide;
      final image = await body.toImage(pixelRatio: scale);
      final data = await image.toByteData();
      final (width, height) = (image.width, image.height);
      image.dispose();
      if (!mounted || data == null) return;
      bool bright(double from, double to, bool? before) =>
          readerPictureIsBright(
            data,
            width: width,
            fromRow: (from * scale).floor().clamp(0, height - 1),
            toRow: (to * scale).ceil().clamp(1, height),
            before: before,
          );
      final bottom = size.height - math.max(16, media.padding.bottom);
      final top = bright(_top + 4, _top + 48, _topBright);
      final low = bright(bottom - 56, bottom, _bottomBright);
      if (top != _topBright || low != _bottomBright) {
        setState(() {
          _topBright = top;
          _bottomBright = low;
        });
      }
    } finally {
      _measuring = false;
    }
  }

  CupertinoGlassStyle _glass(BuildContext context, bool? bright) =>
      widget.glass ??
      ((_followsPicture ? bright : null) ??
              Theme.of(context).brightness == Brightness.light
          ? CupertinoGlassStyle.light
          : CupertinoGlassStyle.dark);

  @override
  void didUpdateWidget(CupertinoReaderFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showControls != widget.showControls) {
      _setStatusBar(widget.showControls);
    }
    _updateWatch();
  }

  @override
  void dispose() {
    _watch?.cancel();
    if (!widget.showControls) _setStatusBar(true);
    super.dispose();
  }

  void _setStatusBar(bool visible) => SystemChrome.setEnabledSystemUIMode(
    visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 有主屏幕按钮的机型隐藏状态栏后上方安全区变为 0；保留原来的高度，
    // 否则正文会跟着移动，小说还会重新分页。
    if (_size != media.size) {
      _size = media.size;
      _top = 0;
    }
    _top = math.max(_top, media.padding.top);
    final padding = media.padding.copyWith(top: _top);
    final left = math.max(16.0, padding.left);
    final right = math.max(16.0, padding.right);
    final topGlass = _glass(context, _topBright);
    final bottomGlass = _glass(context, _bottomBright);
    // 状态栏与上方的控件浮在同一处，深浅一致。
    final brightness = topGlass == CupertinoGlassStyle.light
        ? Brightness.light
        : Brightness.dark;
    final app = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: MediaQuery(
        data: media.copyWith(padding: padding),
        child: Scaffold(
          backgroundColor: widget.background,
          body: Focus(
            focusNode: widget.focusNode,
            autofocus: true,
            onKeyEvent: widget.onKeyEvent,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    key: _body,
                    child: Theme(data: widget.pageTheme, child: widget.body),
                  ),
                ),
                if (widget.badge case final badge?)
                  Positioned(
                    key: const ValueKey('reader-badge'),
                    right: 12,
                    bottom: 8,
                    child: CupertinoControlsFade(
                      visible: !widget.showControls,
                      child: CupertinoControlsOpacity(
                        child: SafeArea(child: badge),
                      ),
                    ),
                  ),
                Positioned(
                  key: const ValueKey('reader-controls'),
                  left: left,
                  right: right,
                  top: padding.top + 4,
                  bottom: math.max(16, padding.bottom),
                  child: CupertinoControlsFade(
                    visible: widget.showControls,
                    // 系统的玻璃是原生视图，隐藏时留着。
                    keepAlive: AppNativeControls.of(context),
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Theme(
                        data: widget.pageTheme,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _topBar(context, topGlass, app),
                            widget.controls(bottomGlass),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _settingsButton(BuildContext context, VoidCallback? onPressed) =>
      CupertinoControlIcon(
        label: context.l10n.readingSettings,
        icon: widget.settingsIcon,
        onPressed: onPressed,
      );

  /// 标题在屏幕正中，两侧各让出较宽一侧（目录与设置，104）的位置。
  Widget _topBar(
    BuildContext context,
    CupertinoGlassStyle glass,
    ThemeData app,
  ) => nativeShellOf(context)
      ? _nativeTopBar(context, glass)
      : _flutterTopBar(context, glass, app);

  Widget _nativeTopBar(BuildContext context, CupertinoGlassStyle glass) {
    final l10n = context.l10n;
    final settings = widget.settings;
    final symbol = sfSymbolName(widget.settingsIcon)!;
    final media = MediaQuery.of(context);
    final width =
        media.size.width -
        math.max(16, media.padding.left) -
        math.max(16, media.padding.right);
    return NativeControlStrip(
      dark: glass != CupertinoGlassStyle.light,
      height: 52,
      child: BloomNativeStack(
        children: [
          BloomNativeRow(
            key: 'buttons',
            children: [
              nativeGlass(
                nativeControlIcon(
                  label: l10n.back,
                  symbol: 'chevron.backward',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              BloomNativeSpacer(),
              nativeGlassGroup([
                nativeControlIcon(
                  label: l10n.contents,
                  symbol: 'list.bullet',
                  onPressed: widget.onContents,
                ),
                if (settings != null)
                  nativeControlMenu(
                    label: l10n.readingSettings,
                    symbol: symbol,
                    items: settings,
                  )
                else
                  nativeControlIcon(
                    label: l10n.readingSettings,
                    symbol: symbol,
                    onPressed: widget.onSettings,
                  ),
              ]),
            ],
          ),
          if (widget.title.isNotEmpty || widget.subtitle.isNotEmpty)
            nativeGlass(
              BloomNativeColumn(
                spacing: 0,
                alignment: BloomNativeAlignment.center,
                children: [
                  if (widget.title.isNotEmpty)
                    BloomNativeText(
                      widget.title,
                      style: BloomNativeTextStyle.subheadline,
                      bold: true,
                      maxLines: 1,
                    ),
                  if (widget.subtitle.isNotEmpty)
                    BloomNativeText(
                      widget.subtitle,
                      style: BloomNativeTextStyle.caption,
                      secondary: true,
                      maxLines: 1,
                    ),
                ],
                // 两侧各让出目录与设置的宽度。
              ).padding(8).frame(width: width - 2 * 100, height: 44),
            ),
        ],
      ),
    );
  }

  Widget _flutterTopBar(
    BuildContext context,
    CupertinoGlassStyle glass,
    ThemeData app,
  ) => Stack(
    alignment: Alignment.center,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          CupertinoGlass(
            style: glass,
            child: CupertinoControlIcon(
              label: context.l10n.back,
              icon: Icons.arrow_back_ios_new_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          CupertinoGlass(
            style: glass,
            child: CupertinoControlIconGroup(
              children: [
                CupertinoControlIcon(
                  label: context.l10n.contents,
                  icon: Icons.format_list_bulleted_rounded,
                  onPressed: widget.onContents,
                ),
                if (widget.settings case final items?)
                  // 菜单跟着应用的外观，不跟着正文。
                  Theme(
                    data: app,
                    child: AppMenuButton<VoidCallback>(
                      tooltip: context.l10n.readingSettings,
                      items: items,
                      onSelected: (choose) => choose(),
                      triggerBuilder: (open) => IconTheme(
                        data: IconThemeData(color: glass.foreground),
                        child: _settingsButton(context, open),
                      ),
                    ),
                  )
                else
                  _settingsButton(context, widget.onSettings),
              ],
            ),
          ),
        ],
      ),
      if (widget.title.isNotEmpty || widget.subtitle.isNotEmpty)
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: CupertinoControlIconGroup.width(2) + 8,
          ),
          child: CupertinoGlass(
            style: glass,
            child: _ReaderTitle(
              widget.title,
              widget.subtitle,
              secondary: glass == CupertinoGlassStyle.light
                  ? CupertinoColors.systemGrey
                  : Colors.white.withValues(alpha: .8),
            ),
          ),
        ),
    ],
  );
}

class _ReaderTitle extends StatelessWidget {
  const _ReaderTitle(this.title, this.subtitle, {required this.secondary});

  final String title;
  final String subtitle;
  final Color secondary;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 44),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (title.isNotEmpty)
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              letterSpacing: appleTracking(context, 15),
              height: 20 / 15,
              fontWeight: systemWeight(context, FontWeight.w600),
            ),
          ),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 16 / 12,
              fontWeight: systemWeight(context, FontWeight.w500),
              color: secondary,
            ),
          ),
      ],
    ),
  );
}

/// 底部控件：上一章、当前位置、滑块、终点、下一章。拖动时只更新当前位置，松手后才跳转。
class CupertinoReaderBar extends StatefulWidget {
  const CupertinoReaderBar({
    super.key,
    required this.glass,
    required this.value,
    required this.max,
    this.divisions,
    this.rtl = false,
    this.tinted = false,
    required this.sliderLabel,
    required this.start,
    required this.startOf,
    required this.end,
    required this.widest,
    required this.captionOf,
    required this.onSeek,
    required this.onPrevious,
    required this.onNext,
  });

  final CupertinoGlassStyle glass;
  final double value;

  /// 不大于 0 时没有可拖的范围，只显示两端的文字。
  final double max;
  final int? divisions;

  /// 从右往左翻页：起点在右。
  final bool rtl;

  /// 滑块用系统蓝（小说）；否则与图标同色，为黑或白（漫画，后面是图片）。
  final bool tinted;
  final String sliderLabel;

  /// 当前位置与拖到某处时的文字。
  final String start;
  final String Function(double) startOf;
  final String end;

  /// 当前位置可能出现的最长文字，按它留宽，滑块不会跟着数字变长变短。
  final String widest;

  /// 读屏读的位置。
  final String Function(double) captionOf;
  final ValueChanged<double> onSeek;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  State<CupertinoReaderBar> createState() => _CupertinoReaderBarState();
}

class _CupertinoReaderBarState extends State<CupertinoReaderBar> {
  double? _dragging;

  Widget _native(BuildContext context) {
    final l10n = context.l10n;
    final light = widget.glass == CupertinoGlassStyle.light;
    final dragging = _dragging;
    final max = widget.max;
    final divisions = widget.divisions;
    BloomNativeNode text(String value, String key) => BloomNativeText(
      value,
      key: key,
      style: BloomNativeTextStyle.footnote,
      secondary: true,
      maxLines: 1,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: NativeControlStrip(
        dark: !light,
        height: 56,
        child: nativeGlass(
          BloomNativeRow(
            spacing: 6,
            children: [
              nativeControlIcon(
                label: l10n.previousChapter,
                symbol: 'backward.end.fill',
                onPressed: widget.onPrevious,
              ),
              // 从右往左翻页时起点在右。
              BloomNativeRow(
                key: 'track',
                spacing: 12,
                children: [
                  if (widget.start.isNotEmpty)
                    text(
                      dragging == null
                          ? widget.start
                          : widget.startOf(dragging),
                      'start',
                    ),
                  if (max > 0)
                    BloomNativeSlider(
                      key: 'slider',
                      label: widget.sliderLabel,
                      value: (dragging ?? widget.value).clamp(0, max),
                      max: max,
                      step: divisions == null ? null : max / divisions,
                      onChanged: (value) => setState(() => _dragging = value),
                      onEditingChanged: (editing) {
                        final value = _dragging;
                        if (editing || value == null) return;
                        setState(() => _dragging = null);
                        widget.onSeek(value);
                      },
                    ).tint(
                      widget.tinted
                          ? _blue(context, light)
                          : light
                          ? Colors.black
                          : Colors.white,
                    )
                  else
                    BloomNativeSpacer(),
                  if (widget.end.isNotEmpty) text(widget.end, 'end'),
                ],
              ).direction(widget.rtl ? TextDirection.rtl : TextDirection.ltr),
              nativeControlIcon(
                label: l10n.nextChapter,
                symbol: 'forward.end.fill',
                onPressed: widget.onNext,
              ),
            ],
          ).frame(height: 56),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (nativeShellOf(context)) return _native(context);
    final light = widget.glass == CupertinoGlassStyle.light;
    final dragging = _dragging;
    final style = TextStyle(
      fontSize: 13,
      height: 18 / 13,
      color: light ? CupertinoColors.systemGrey : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // 位置已由滑块读出。
    Widget text(String value) =>
        ExcludeSemantics(child: Text(value, maxLines: 1, style: style));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: CupertinoGlass(
        style: widget.glass,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                CupertinoControlIcon(
                  label: context.l10n.previousChapter,
                  icon: Icons.skip_previous_rounded,
                  onPressed: widget.onPrevious,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Directionality(
                    textDirection: widget.rtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    child: Row(
                      spacing: 12,
                      children: [
                        if (widget.start.isNotEmpty)
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              Opacity(opacity: 0, child: text(widget.widest)),
                              text(
                                dragging == null
                                    ? widget.start
                                    : widget.startOf(dragging),
                              ),
                            ],
                          ),
                        Expanded(
                          child: widget.max > 0
                              ? _slider(light)
                              : const SizedBox.shrink(),
                        ),
                        if (widget.end.isNotEmpty) text(widget.end),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                CupertinoControlIcon(
                  label: context.l10n.nextChapter,
                  icon: Icons.skip_next_rounded,
                  onPressed: widget.onNext,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 深浅跟着阅读背景，不跟应用。
  static Color _blue(BuildContext context, bool light) {
    const blue = AppleColors.blue;
    return MediaQuery.highContrastOf(context)
        ? (light ? blue.highContrastColor : blue.darkHighContrastColor)
        : (light ? blue.color : blue.darkColor);
  }

  Widget _slider(bool light) => CupertinoTrackSlider(
    label: widget.sliderLabel,
    value: _dragging ?? widget.value,
    max: widget.max,
    divisions: widget.divisions,
    color: widget.tinted
        ? _blue(context, light)
        : light
        ? Colors.black
        : Colors.white,
    // 阅读背景与应用的深浅可以不同；系统滑块的默认轨道跟着应用，会看不见。
    trackColor: light
        ? CupertinoColors.systemFill.color
        : Colors.white.withValues(alpha: .3),
    format: widget.captionOf,
    onChanged: (value) {
      // 有刻度时只在跨页时回调。
      if (widget.divisions != null && value != (_dragging ?? widget.value)) {
        HapticFeedback.selectionClick();
      }
      setState(() => _dragging = value);
    },
    onChangeEnd: (value) {
      setState(() => _dragging = null);
      widget.onSeek(value);
    },
  );
}

/// 目录表单，返回选中的章节。
Future<Unit?> showCupertinoReaderContents(
  BuildContext context, {
  required List<Unit> chapters,
  required int current,
}) => nativeShellOf(context)
    ? showNativeContents(context, chapters: chapters, current: current)
    : showCupertinoGroupedSheet<Unit>(
        context,
        builder: (context) => _Contents(chapters: chapters, current: current),
      );

class _Contents extends StatefulWidget {
  const _Contents({required this.chapters, required this.current});

  final List<Unit> chapters;
  final int current;

  @override
  State<_Contents> createState() => _ContentsState();
}

class _ContentsState extends State<_Contents> {
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chapters = widget.chapters;
    // 固定行高，章节很多时也能直接从当前章节附近开始排版。
    final extent = math.max(
      CupertinoGroup.rowHeight,
      // 排版时行高向上取整，这里也取整，否则会溢出不到 1。
      (MediaQuery.textScalerOf(context).scale(17) * 22 / 17).ceilToDouble() +
          CupertinoGroup.rowHeight -
          22,
    );
    final surface = CupertinoColors.secondarySystemGroupedBackground
        .resolveFrom(context);
    const corner = CupertinoGroup.radius;
    final bottom = MediaQuery.paddingOf(context).bottom + 24;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          CupertinoSheetHeader(
            title: context.l10n.contentsCount(chapters.length),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRSuperellipse(
                borderRadius: const BorderRadius.vertical(top: corner),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final end =
                        chapters.length * extent + bottom - box.maxHeight;
                    _controller ??= ScrollController(
                      initialScrollOffset:
                          (math.max(0, widget.current - 3) * extent).clamp(
                            0,
                            math.max(0, end),
                          ),
                    );
                    return ListView.builder(
                      controller: _controller,
                      padding: EdgeInsets.only(bottom: bottom),
                      itemExtent: extent,
                      itemCount: chapters.length,
                      itemBuilder: (context, i) {
                        final last = i == chapters.length - 1;
                        return ClipRSuperellipse(
                          borderRadius: BorderRadius.vertical(
                            bottom: last ? corner : Radius.zero,
                          ),
                          child: ColoredBox(
                            color: surface,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                CupertinoGroupRow(
                                  title: Text(
                                    chapters[i].title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  checked: i == widget.current,
                                  onTap: () =>
                                      Navigator.of(context).pop(chapters[i]),
                                ),
                                if (!last)
                                  Positioned(
                                    left: CupertinoGroup.inset,
                                    right: CupertinoGroup.inset,
                                    bottom: 0,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border(
                                          bottom: BorderSide(
                                            color: AppColors.of(context)
                                                .divider,
                                            width: 0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 章末的「下一章」与「重试获取章节」。
class ReaderEndButton extends StatelessWidget {
  const ReaderEndButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino
      ? CupertinoActionButton(
          style: CupertinoActionStyle.tinted,
          label: label,
          onPressed: onPressed,
        )
      : AppButton(
          variant: AppButtonVariant.secondary,
          onPressed: onPressed,
          child: Text(label),
        );
}
