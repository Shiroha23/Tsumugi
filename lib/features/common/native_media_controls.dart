import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/native/native_sheet.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../sources/model/common.dart';
import 'cupertino_media_controls.dart';

// iPhone 阅读器与播放器共用的 SwiftUI 控件（docs/design/ios.md §13）。

/// 浮在画面上的一条系统控件，随 [CupertinoControlsFade] 淡入淡出。
/// 它占的矩形会挡住下面的手势，所以只包住控件本身。
class NativeControlStrip extends StatelessWidget {
  const NativeControlStrip({
    super.key,
    required this.dark,
    this.width,
    this.height = 44,
    required this.child,
  });

  /// 控件的深浅跟着后面的画面，不跟应用。
  final bool dark;
  final double? width;
  final double height;
  final BloomNativeNode child;

  @override
  Widget build(BuildContext context) => CupertinoControlsOpacity(
    child: SizedBox(
      width: width,
      height: height,
      child: BloomNativeView(
        child: child.colorScheme(
          dark ? BloomNativeColorScheme.dark : BloomNativeColorScheme.light,
        ),
      ),
    ),
  );
}

/// 几乎看不见的底色：系统按钮只有画了东西的地方点得到，用它撑满触控区。
const _touchable = Color(0x05808080);

/// 一个图标的触控区，44 见方。
BloomNativeNode _icon(String symbol, double size, {double box = 44}) =>
    BloomNativeSymbol(
      symbol,
      size: size,
    ).frame(width: box, height: box).background(_touchable);

/// 玻璃里的图标按钮。
BloomNativeNode nativeControlIcon({
  required String label,
  required String symbol,
  double size = 19,
  double box = 44,
  required VoidCallback? onPressed,
}) => BloomNativeButton(
  key: symbol,
  label: label,
  style: BloomNativeButtonStyle.plain,
  onPressed: onPressed,
  child: _icon(symbol, size, box: box).accessibility(label: label),
);

/// 玻璃里的菜单：[symbol] 为空时显示 [text]。
BloomNativeNode nativeControlMenu({
  required String label,
  String? symbol,
  String text = '',
  required List<AppMenuItem<VoidCallback>> items,
  VoidCallback? onPicked,
}) =>
    BloomNativeMenu(
          key: label,
          label: symbol == null ? text : '',
          icon: symbol,
          children: [
            for (final (i, item) in items.indexed) ...[
              if (item.dividerBefore) BloomNativeDivider(key: 'divider-$i'),
              BloomNativeButton(
                key: '$i/${item.label}',
                label: item.label,
                icon: item.selected
                    ? 'checkmark'
                    : item.icon == null
                    ? null
                    : sfSymbolName(item.icon!),
                style: BloomNativeButtonStyle.automatic,
                onPressed: () {
                  item.value();
                  onPicked?.call();
                },
              ),
            ],
          ],
        )
        .frame(width: symbol == null ? null : 44, height: 44)
        .accessibility(label: symbol == null ? '$label $text' : label);

/// 胶囊形的系统玻璃。[clear] 用在视频画面上，与压暗一起用（HIG「Materials」）。
BloomNativeNode nativeGlass(BloomNativeNode child, {bool clear = false}) =>
    BloomNativeGlass(
      shape: BloomNativeGlassShape.capsule,
      material: clear
          ? BloomNativeGlassMaterial.clear
          : BloomNativeGlassMaterial.regular,
      interactive: true,
      child: child,
    );

/// 同一块玻璃里相邻的按钮。
BloomNativeNode nativeGlassGroup(
  List<BloomNativeNode> children, {
  bool clear = false,
}) => nativeGlass(BloomNativeRow(spacing: 0, children: children), clear: clear);

/// 章末的提示与「下一章」。左右翻页的手势仍归阅读器，只有点按交给按钮。
class NativeEndOfChapter extends StatelessWidget {
  const NativeEndOfChapter({
    super.key,
    required this.message,
    this.hint,
    this.action,
    required this.dark,
  });

  final String message;
  final String? hint;
  final ({String label, VoidCallback onPressed})? action;
  final bool dark;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.textScalerOf(context).scale(150),
    child: BloomNativeView(
      gestureMode: BloomNativeGestureMode.cooperative,
      child:
          BloomNativeColumn(
            alignment: BloomNativeAlignment.center,
            children: [
              BloomNativeText(message, key: 'message', secondary: true),
              if (hint case final hint?)
                BloomNativeText(
                  hint,
                  key: 'hint',
                  style: BloomNativeTextStyle.subheadline,
                  secondary: true,
                ),
              if (action case final action?)
                BloomNativeButton(
                  label: action.label,
                  style: BloomNativeButtonStyle.bordered,
                  shape: BloomNativeButtonShape.capsule,
                  size: BloomNativeControlSize.large,
                  onPressed: action.onPressed,
                ),
            ],
          ).colorScheme(
            dark ? BloomNativeColorScheme.dark : BloomNativeColorScheme.light,
          ),
    ),
  );
}

/// 目录表单，打开时停在当前章节；返回选中的章节。
Future<Unit?> showNativeContents(
  BuildContext context, {
  required List<Unit> chapters,
  required int current,
}) => showAppForm<Unit>(
  context: context,
  builder: (_) => _NativeContents(chapters: chapters, current: current),
);

class _NativeContents extends StatefulWidget {
  const _NativeContents({required this.chapters, required this.current});

  final List<Unit> chapters;
  final int current;

  @override
  State<_NativeContents> createState() => _NativeContentsState();
}

/// 只描述当前章节前后的一段，滚到头再接着加：每次滚动都会重发整棵树，几千章会卡。
class _NativeContentsState extends State<_NativeContents> {
  static const _batch = 100;

  late final int _current = widget.current.clamp(
    0,
    math.max(0, widget.chapters.length - 1),
  );
  late int _start = math.max(0, _current - _batch);
  late int _end = math.min(widget.chapters.length, _current + _batch);

  /// 要滚到的章节；系统报告滚动后清掉，否则会一直被拉回来。
  late String? _target = 'chapter-$_current';
  BloomNativeScrollAnchor _anchor = BloomNativeScrollAnchor.center;

  /// 往前加时，停在原来的第一章。
  void _earlier() => setState(() {
    _target = 'chapter-$_start';
    _anchor = BloomNativeScrollAnchor.top;
    _start = math.max(0, _start - _batch);
  });

  void _later() =>
      setState(() => _end = math.min(widget.chapters.length, _end + _batch));

  BloomNativeNode _more(String id, VoidCallback onVisible) => nativeOnVisible(
    id: id,
    onVisible: onVisible,
    child: BloomNativeProgress().padding(12),
  );

  @override
  Widget build(BuildContext context) => NativeSheet(
    title: context.l10n.contentsCount(widget.chapters.length),
    cancelLabel: context.l10n.close,
    body: BloomNativeScrollView(
      targetId: widget.chapters.isEmpty ? null : _target,
      anchor: _anchor,
      onTargetChanged: (_) => _target = null,
      child: BloomNativeLazyVStack(
        spacing: 0,
        children: [
          if (_start > 0) _more('before-$_start', _earlier),
          for (var i = _start; i < _end; i++) _chapter(i),
          if (_end < widget.chapters.length) _more('after-$_end', _later),
        ],
      ),
    ),
  );

  BloomNativeNode _chapter(int i) {
    final chapter = widget.chapters[i];
    return BloomNativeScrollTarget(
      key: 'chapter-$i',
      id: 'chapter-$i',
      child: BloomNativeColumn(
        spacing: 0,
        children: [
          BloomNativeButton(
            label: chapter.title,
            style: BloomNativeButtonStyle.plain,
            onPressed: () => Navigator.of(context).pop(chapter),
            child: nativeRowLabel(
              context,
              title: chapter.title,
              checked: i == _current,
            ).padding(12).background(_touchable),
          ),
          BloomNativeDivider(),
        ],
      ),
    );
  }
}
