import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'native_ui.dart';

/// 系统视图里固定位置的一块内容，单位为逻辑像素；[width] 为 null 时到视图右边。
typedef NativePiece = ({
  double top,
  double left,
  double? width,
  double height,
  BloomNativeNode node,
});

/// 把 [span] 按 [width] 排成行，每行是一段由系统画的文字（docs/design/ios.md §13）。
///
/// 包里的系统文字能指定字号、字体、字重与颜色，但不能指定行距，所以换行与行距由应用算，
/// 每行单独放到算好的位置。[family] 为系统之外的字体名，系统字体为 null。
List<NativePiece> nativeTextLines(
  TextSpan span, {
  required double width,
  required TextScaler textScaler,
  String? family,
  double top = 0,
  double left = 0,
}) {
  final painter = TextPainter(
    text: span,
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout(maxWidth: math.max(1, width));
  final runs = nativeTextRuns(span);
  final pieces = <NativePiece>[];
  final base = span.style ?? const TextStyle();
  // 行高里均分到上方的空白；系统文字从自己的上沿开始画。
  final plain = TextPainter(
    text: TextSpan(
      text: '中',
      style: TextStyle(
        fontFamily: base.fontFamily,
        fontFamilyFallback: base.fontFamilyFallback,
        fontSize: base.fontSize,
        fontWeight: base.fontWeight,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();
  final natural = plain.height;
  plain.dispose();
  for (final line in painter.computeLineMetrics()) {
    final lineTop = line.baseline - line.ascent;
    final range = painter.getLineBoundary(
      painter.getPositionForOffset(Offset(0, lineTop + line.height / 2)),
    );
    final text = [
      for (final run in _slice(runs, range.start, range.end))
        _run(run, textScaler, family),
    ];
    if (text.isEmpty) continue;
    final lead = math.max(0.0, (line.height - natural) / 2);
    pieces.add((
      top: top + lineTop + lead,
      left: left + line.left,
      // 留到页边，系统与应用量的字宽差一点时不会被截断。
      width: null,
      height: line.height - lead,
      node: BloomNativeRichTextEditor(
        runs: text,
        readOnly: true,
        selectable: false,
      ),
    ));
  }
  painter.dispose();
  return pieces;
}

/// [span] 展开成的连续片段，样式已合并。
List<(String, TextStyle)> nativeTextRuns(TextSpan span) {
  final runs = <(String, TextStyle)>[];
  void visit(InlineSpan span, TextStyle parent) {
    if (span is! TextSpan) return;
    final style = parent.merge(span.style);
    if (span.text case final text? when text.isNotEmpty) {
      runs.add((text, style));
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  visit(span, const TextStyle());
  return runs;
}

Iterable<(String, TextStyle)> _slice(
  List<(String, TextStyle)> runs,
  int start,
  int end,
) sync* {
  var at = 0;
  for (final (text, style) in runs) {
    final from = math.max(start, at) - at;
    final to = math.min(end, at + text.length) - at;
    at += text.length;
    if (from >= to) continue;
    final part = text.substring(from, to).replaceAll('\n', '');
    if (part.isNotEmpty) yield (part, style);
  }
}

BloomNativeRichTextRun _run(
  (String, TextStyle) run,
  TextScaler scaler,
  String? family,
) {
  final (text, style) = run;
  final size = style.fontSize ?? 14;
  final decoration = style.decoration;
  return BloomNativeRichTextRun(
    text: text,
    // SwiftUI 的自定义字体会自己跟随系统字号缩放，系统字体不会。
    fontSize: family == null ? scaler.scale(size) : size,
    fontFamily: family,
    fontWeight: (style.fontWeight ?? FontWeight.normal).value,
    italic: style.fontStyle == FontStyle.italic,
    underline: decoration?.contains(TextDecoration.underline) ?? false,
    strikethrough: decoration?.contains(TextDecoration.lineThrough) ?? false,
    color: style.color,
  );
}

/// 把 [pieces] 画在固定位置的系统视图。只负责显示：触摸与读屏由下面的 Flutter 排版处理。
class NativePieces extends StatelessWidget {
  const NativePieces(this.pieces, {super.key, this.origin = 0});

  /// 按 `top` 从小到大。
  final List<NativePiece> pieces;

  /// 视图上沿对应的 `top`。
  final double origin;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final rows = <BloomNativeNode>[];
          var y = origin;
          for (final piece in pieces) {
            if (piece.top - y > 0.01) {
              rows.add(
                BloomNativeSpacer(minLength: 0).frame(height: piece.top - y),
              );
              y = piece.top;
            }
            rows.add(
              BloomNativeRow(
                spacing: 0,
                children: [
                  BloomNativeSpacer(minLength: 0)
                      .frame(width: piece.left, height: 1),
                  piece.node.frame(
                    width:
                        piece.width ?? math.max(1, box.maxWidth - piece.left),
                    height: piece.height,
                  ),
                  BloomNativeSpacer(minLength: 0),
                ],
              ),
            );
            y += piece.height;
          }
          return BloomNativeView(
            child: BloomNativeColumn(
              spacing: 0,
              children: [...rows, BloomNativeSpacer(minLength: 0)],
            ).safeArea(),
          );
        },
      ),
    ),
  );
}

/// 只排版、不画出来的文字：位置计算、触摸与读屏仍用它，画面由 [NativePieces] 负责。
class NativeTextGhost extends StatelessWidget {
  const NativeTextGhost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: 0, alwaysIncludeSemantics: true, child: child);
}

/// 可滚动的长文字：[child] 里的文字只排版（见 [NativeTextGhost]），画面切成一屏高的几块，
/// 只为视口附近的几块建系统视图。
class NativeScrollPieces extends StatefulWidget {
  const NativeScrollPieces({
    super.key,
    required this.controller,
    required this.blocks,
    required this.piecesOf,
    required this.child,
  });

  final ScrollController controller;

  /// 各段的键，指向 [child] 里排好版的渲染对象；没有画面的段为 null。
  final List<GlobalKey?> blocks;

  /// 第几段的内容；位置相对该段左上角，宽度为该段排好版的宽度。
  final List<NativePiece> Function(int block, double width) piecesOf;
  final Widget child;

  @override
  State<NativeScrollPieces> createState() => _NativeScrollPiecesState();
}

class _NativeScrollPiecesState extends State<NativeScrollPieces> {
  final _pieces = <int, (double, List<NativePiece>)>{};

  /// 各段相对 [NativeScrollPieces.child] 的位置。
  List<(int, Rect)> _layout = const [];
  Map<int, List<NativePiece>> _tiles = const {};
  double _tile = 0;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
  }

  @override
  void didUpdateWidget(NativeScrollPieces old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_update);
      widget.controller.addListener(_update);
    }
    // 样式可能变了，行要重排。
    _pieces.clear();
    _schedule();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  /// 排版完成后重新取各段的位置；图片加载完也会让后面的段下移。
  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted) return;
        final content = context.findRenderObject();
        if (content is! RenderBox) return;
        _layout = [
          for (final (i, key) in widget.blocks.indexed)
            if (key?.currentContext?.findRenderObject() case final RenderBox box
                when box.hasSize)
              (i, box.localToGlobal(Offset.zero, ancestor: content) & box.size),
        ];
        _tiles = const {};
        _update();
      })
      ..ensureVisualUpdate();
  }

  void _update() {
    final controller = widget.controller;
    if (!mounted ||
        !controller.hasClients ||
        !controller.position.hasViewportDimension) {
      return;
    }
    final view = controller.position.viewportDimension;
    if (view <= 0) return;
    if (view != _tile) {
      _tile = view;
      _tiles = const {};
    }
    // 前后各多准备一屏，滚到时已经画好。
    final offset = controller.offset;
    final first = math.max(0, ((offset - view) / view).floor());
    final last = ((offset + 2 * view) / view).floor();
    if (_tiles.length == last - first + 1 &&
        _tiles.containsKey(first) &&
        _tiles.containsKey(last)) {
      return;
    }
    setState(
      () => _tiles = {
        for (var i = first; i <= last; i++) i: _tiles[i] ?? _tileOf(i),
      },
    );
  }

  /// 上沿落在第 [index] 块里的行。
  List<NativePiece> _tileOf(int index) {
    final (from, to) = (index * _tile, (index + 1) * _tile);
    return [
      for (final (i, rect) in _layout)
        if (rect.bottom > from && rect.top < to)
          for (final piece in _piecesOf(i, rect.width))
            if (rect.top + piece.top >= from && rect.top + piece.top < to)
              (
                top: rect.top + piece.top,
                left: rect.left + piece.left,
                width: piece.width,
                height: piece.height,
                node: piece.node,
              ),
    ];
  }

  List<NativePiece> _piecesOf(int block, double width) {
    if (_pieces[block] case (final w, final pieces) when w == width) {
      return pieces;
    }
    final pieces = widget.piecesOf(block, width);
    _pieces[block] = (width, pieces);
    return pieces;
  }

  @override
  Widget build(BuildContext context) => _LayoutReporter(
    onLayout: _schedule,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        for (final MapEntry(key: index, value: pieces) in _tiles.entries)
          if (pieces.isNotEmpty)
            Positioned(
              key: ValueKey(index),
              left: 0,
              right: 0,
              top: pieces.first.top,
              height: pieces.last.top + pieces.last.height - pieces.first.top,
              child: NativePieces(pieces, origin: pieces.first.top),
            ),
      ],
    ),
  );
}

/// 大小变化时回调（在布局阶段，回调里不能直接改状态）。
class _LayoutReporter extends SingleChildRenderObjectWidget {
  const _LayoutReporter({required this.onLayout, required super.child});

  final VoidCallback onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLayoutReporter(onLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLayoutReporter renderObject,
  ) => renderObject.onLayout = onLayout;
}

class _RenderLayoutReporter extends RenderProxyBox {
  _RenderLayoutReporter(this.onLayout);

  VoidCallback onLayout;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    onLayout();
  }
}
