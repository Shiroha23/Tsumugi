/// SwiftUI 页面的积木（docs/design/ios.md §13）。`bloom_native_ui` 只在这个目录引用，
/// 其他地方从这里取用。
library;

import 'dart:math' as math;

import 'package:bloom_native_ui/bloom_native_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Theme;

import '../../../sources/model/common.dart';
import '../adaptive/adaptive.dart';
import '../platform_style.dart';
import 'native_covers.dart';

export 'package:bloom_native_ui/bloom_native_ui.dart'
    show
        BloomNativeAlert,
        BloomNativeAlignment,
        BloomNativeAxis,
        BloomNativeButton,
        BloomNativeButtonRole,
        BloomNativeButtonShape,
        BloomNativeButtonSizing,
        BloomNativeButtonStyle,
        BloomNativeCollectionRow,
        BloomNativeCanvas,
        BloomNativeCanvasCommand,
        BloomNativeCanvasGroup,
        BloomNativeCanvasRectCommand,
        BloomNativeCanvasTextAnchor,
        BloomNativeCanvasTextCommand,
        BloomNativeColorScheme,
        BloomNativeColumn,
        BloomNativeContentUnavailable,
        BloomNativeContextAction,
        BloomNativeContextMenu,
        BloomNativeControlSize,
        BloomNativeDivider,
        BloomNativeDisclosureGroup,
        BloomNativeKeyboard,
        BloomNativeLabeledContent,
        BloomNativeSwipeActions,
        BloomNativeTextCapitalization,
        BloomNativeTextField,
        BloomNativeTextInputContentType,
        BloomNativeEditableList,
        BloomNativeEffects,
        BloomNativeGestureMode,
        BloomNativeGlass,
        BloomNativeGlassMaterial,
        BloomNativeGlassShape,
        BloomNativeLayout,
        BloomNativeLazyGrid,
        BloomNativeLazyHStack,
        BloomNativeLazyVStack,
        BloomNativeList,
        BloomNativeMenu,
        BloomNativeNavigation,
        BloomNativeNavigationLink,
        BloomNativeNavigationSplitView,
        BloomNativeNavigationSplitVisibility,
        BloomNativeNavigationStack,
        BloomNativeNode,
        BloomNativePage,
        BloomNativePageView,
        BloomNativePresentation,
        BloomNativePicker,
        BloomNativePickerStyle,
        BloomNativeProgress,
        BloomNativeRefreshable,
        BloomNativeRichTextEditor,
        BloomNativeRichTextRun,
        BloomNativeRow,
        BloomNativeScrollAnchor,
        BloomNativeScrollTarget,
        BloomNativeScrollView,
        BloomNativeSection,
        BloomNativeSlider,
        BloomNativeSpacer,
        BloomNativeStack,
        BloomNativeSymbol,
        BloomNativeTab,
        BloomNativeTabs,
        BloomNativeText,
        BloomNativeTextStyle,
        BloomNativeToggle,
        BloomNativeToolbarGroup,
        BloomNativeToolbarPlacement,
        BloomNativeTree,
        BloomNativeView;

/// 界面是否用 SwiftUI：iOS 26 起的 iPhone 与 iPad。测试可覆盖。更早的系统仍用 Flutter 页面。
final nativeShellProvider = Provider<bool>(
  (ref) =>
      ref.watch(routerPlatformStyleProvider) == AppPlatformStyle.cupertino &&
      !kIsWeb &&
      AppNativeControls.supported,
);

/// 同 [nativeShellProvider]，供拿不到 `ref` 的控件用。
bool nativeShellOf(BuildContext context) =>
    context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
        null &&
    ProviderScope.containerOf(context, listen: false).read(nativeShellProvider);

/// 系统的加载指示；不用 SwiftUI 的平台显示 [child]。
class NativeSpinner extends StatelessWidget {
  const NativeSpinner({super.key, this.dark = false, required this.child});

  /// 固定为深色背景上的颜色，否则随主题。
  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) => !nativeShellOf(context)
      ? child
      : SizedBox.square(
          dimension: 44,
          child: IgnorePointer(
            child: BloomNativeView(
              child: BloomNativeProgress().colorScheme(
                dark || Theme.of(context).brightness == Brightness.dark
                    ? BloomNativeColorScheme.dark
                    : BloomNativeColorScheme.light,
              ),
            ),
          ),
        );
}

/// SwiftUI 树里的一页。状态存在这里，[build] 只描述页面。
abstract class NativePage {
  /// 由外壳设置，状态变化后重建整棵树。
  VoidCallback onChanged = () {};

  @protected
  void update(VoidCallback change) {
    change();
    onChanged();
  }

  BloomNativeNode build(BuildContext context, WidgetRef ref);

  void dispose() {}
}

/// 标签页里用系统导航换页的一页。
abstract class NativeStackPage extends NativePage {
  List<String> _path = const [];
  final _visited = <String>{};

  List<String> get path => _path;

  /// 换到 [value]，系统按推入或返回播放动画。
  void go(List<String> value) => update(() {
    _visited.addAll(value);
    _path = value;
  });

  /// 在当前页上推入 [route]。
  void push(String route) => go([..._path, route]);

  /// [destinations] 为各页的标题与内容。内容在第一次打开时才描述，之后一直保留：
  /// 返回动画期间页面还看得见。
  BloomNativeNode stack({
    required BloomNativeNode root,
    required Map<String, (String, BloomNativeNode Function())> destinations,
    ValueChanged<List<String>>? onPath,
  }) => BloomNativeNavigationStack(
    path: _path,
    onPathChanged: (value) {
      go(value);
      onPath?.call(value);
    },
    root: root,
    destinations: {
      for (final MapEntry(:key, value: (title, build)) in destinations.entries)
        key: (_visited.contains(key) ? build() : BloomNativeSpacer())
            .navigationTitle(title, largeTitle: false),
    },
  );
}

/// 系统表单里的内容宽度。iPad 的表单在窗口中间，宽 540（UIKit `formSheet`）。
double nativeSheetWidth(BuildContext context) =>
    math.min(MediaQuery.sizeOf(context).width, 540) - 2 * nativePageInset;

/// 页面左右边距，与系统列表、大标题的左边对齐。
const nativePageInset = 16.0;

/// 列表行：左侧图标、标题、右侧的值。[chevron] 只给打开 Flutter 页面的行；
/// 系统的导航行自带箭头。
BloomNativeNode nativeRowLabel(
  BuildContext context, {
  IconData? icon,
  required String title,
  String? subtitle,
  String? value,
  bool chevron = false,
  bool checked = false,
}) => BloomNativeRow(
  children: [
    if (icon != null)
      BloomNativeSymbol(
        sfSymbolName(icon) ?? 'circle',
        size: 18,
        color: CupertinoColors.systemBlue.resolveFrom(context),
      ).frame(width: 28),
    if (subtitle == null)
      BloomNativeText(title)
    else
      BloomNativeColumn(
        spacing: 2,
        children: [
          BloomNativeText(title, maxLines: 1),
          BloomNativeText(
            subtitle,
            style: BloomNativeTextStyle.footnote,
            secondary: true,
            maxLines: 1,
          ),
        ],
      ),
    BloomNativeSpacer(),
    if (value != null) BloomNativeText(value, secondary: true, maxLines: 1),
    if (checked)
      BloomNativeSymbol(
        'checkmark',
        size: 17,
        color: CupertinoColors.systemBlue.resolveFrom(context),
      ),
    if (chevron) nativeChevron(context),
  ],
);

/// 行尾的箭头，给由应用推入的行；系统的导航行自带。
BloomNativeNode nativeChevron(BuildContext context) => BloomNativeSymbol(
  'chevron.forward',
  size: 14,
  color: CupertinoColors.tertiaryLabel.resolveFrom(context),
);

/// 点按执行 [onTap] 的列表行。
BloomNativeNode nativeActionRow({
  required String title,
  required BloomNativeNode label,
  required VoidCallback onTap,
}) => BloomNativeButton(
  label: title,
  style: BloomNativeButtonStyle.automatic,
  onPressed: onTap,
  child: label,
);

/// 进入 `BloomNativeNavigationStack` 里 [route] 那一页的行，箭头由系统画。
BloomNativeNode nativeLinkRow({
  required String route,
  required BloomNativeNode label,
}) => BloomNativeNavigationLink(
  routeId: route,
  label: label,
  // 目的页由 `BloomNativeNavigationStack.destinations` 提供。
  destination: BloomNativeSpacer(),
);

/// 每行一个选项、选中的打勾。
BloomNativeNode nativeChoices<T>(
  BuildContext context, {
  required Iterable<(T, String)> options,
  required T selected,
  required ValueChanged<T> onSelected,
  String? footer,
}) => BloomNativeSection(
  footer: footer,
  children: [
    for (final (value, label) in options)
      nativeActionRow(
        title: label,
        label: nativeRowLabel(
          context,
          title: label,
          checked: value == selected,
        ),
        onTap: () => onSelected(value),
      ),
  ],
);

/// 分段控件；[options] 为值与文字。
BloomNativeNode nativeSegments<T>({
  required String label,
  required List<(T, String)> options,
  required T selected,
  required ValueChanged<T> onSelected,
}) => BloomNativePicker(
  label: label,
  style: BloomNativePickerStyle.segmented,
  options: [for (final (_, text) in options) text],
  selectedIndex: options.indexWhere((option) => option.$1 == selected),
  onSelected: (index) => onSelected(options[index].$1),
);

/// 固定尺寸的封面。还没准备好、没有封面或加载失败时为灰底。
BloomNativeNode nativeCover(
  BuildContext context,
  WidgetRef ref, {
  required String sourceId,
  required String? url,
  Headers? headers,
  required double width,
  required double height,
  double radius = 8,
}) {
  final scale = MediaQuery.devicePixelRatioOf(context);
  final (w, h) = ((width * scale).round(), (height * scale).round());
  Uri? file;
  if (url != null && url.isNotEmpty) {
    ref
        .read(nativeCoversProvider.notifier)
        .request(
          sourceId: sourceId,
          url: url,
          headers: headers,
          width: w,
          height: h,
        );
    final key = NativeCovers.keyOf(sourceId, url, w, h);
    file = ref.watch(nativeCoversProvider.select((covers) => covers[key]));
  }
  final empty = BloomNativeSpacer().frame(width: width, height: height);
  return (file == null
          ? empty
          // 包里的 `BloomNativeImage` 只收 http(s) 地址，系统组件本身能读本地文件。
          : BloomNativeNode(
              type: 'asyncImage',
              props: {
                'url': file.toString(),
                'width': width,
                'height': height,
                'resizable': true,
              },
              slots: {'loading': empty, 'error': empty},
            ))
      .background(CupertinoColors.tertiarySystemFill.resolveFrom(context))
      .clip(cornerRadius: radius);
}

/// 封面下面带标题的格子。标题占两行的高度，同一行的封面才会对齐。
BloomNativeNode nativeCoverCell(
  BuildContext context,
  WidgetRef ref, {
  required String key,
  required String sourceId,
  required String title,
  required String? cover,
  Headers? headers,
  required double width,
  required double ratio,
  required VoidCallback onTap,
}) {
  final titleHeight = MediaQuery.textScalerOf(context).scale(36);
  return BloomNativeButton(
    key: key,
    label: title,
    style: BloomNativeButtonStyle.plain,
    onPressed: onTap,
    child: BloomNativeColumn(
      spacing: 6,
      children: [
        nativeCover(
          context,
          ref,
          sourceId: sourceId,
          url: cover,
          headers: headers,
          width: width,
          height: width / ratio,
        ),
        BloomNativeColumn(
          spacing: 0,
          children: [
            BloomNativeText(
              title,
              style: BloomNativeTextStyle.footnote,
              maxLines: 2,
            ),
            BloomNativeSpacer(minLength: 0),
          ],
        ).frame(
          width: width,
          height: titleHeight,
          alignment: BloomNativeAlignment.leading,
        ),
      ],
    ),
  );
}

/// 分组标题，右侧可带一个文字按钮。
BloomNativeNode nativeSectionHeader({
  required String title,
  String? actionLabel,
  VoidCallback? onAction,
}) => BloomNativeRow(
  children: [
    BloomNativeText(title, style: BloomNativeTextStyle.title3, bold: true),
    BloomNativeSpacer(),
    if (actionLabel != null && onAction != null)
      BloomNativeButton(
        label: actionLabel,
        style: BloomNativeButtonStyle.automatic,
        onPressed: onAction,
      ),
  ],
);

/// 横滑的一行，两端留出页面边距。
BloomNativeNode nativeShelf({
  required double spacing,
  required List<BloomNativeNode> children,
}) => BloomNativeScrollView(
  axis: BloomNativeAxis.horizontal,
  showsIndicators: false,
  child: BloomNativeLazyHStack(
    spacing: spacing,
    children: [_edge(spacing), ...children, _edge(spacing)],
  ),
);

/// 与旁边一项的间距加起来正好是页面边距。
BloomNativeNode _edge(double spacing) =>
    BloomNativeSpacer(minLength: 0)
        .frame(width: nativePageInset - spacing, height: 1);

/// 滚进画面时执行 [onVisible]。[id] 换了就算新的一项，看得见时会再执行一次。
/// 高度为 0 的内容系统不报告。
BloomNativeNode nativeOnVisible({
  required String id,
  required VoidCallback onVisible,
  VoidCallback? onHidden,
  required BloomNativeNode child,
}) => BloomNativeScrollTarget(
  key: id,
  id: id,
  visibilityThreshold: 0.01,
  onVisibilityChanged: (visible) => visible ? onVisible() : onHidden?.call(),
  child: child,
);

/// 纵向滚动的页面，[children] 占满宽度；需要边距的用 [nativeInset]。
BloomNativeNode nativeScrollPage(List<BloomNativeNode> children) =>
    BloomNativeScrollView(
      child: BloomNativeColumn(
        spacing: 16,
        alignment: BloomNativeAlignment.center,
        children: children,
      ).frame(expandWidth: true),
    );

/// 占满去掉左右边距后的宽度。
BloomNativeNode nativeInset(double contentWidth, BloomNativeNode child) =>
    child.frame(width: contentWidth, alignment: BloomNativeAlignment.leading);

/// 导航栏之间的内容宽度：横屏时让出刘海两侧。
double nativeContentWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width -
    MediaQuery.paddingOf(context).horizontal -
    2 * nativePageInset;

/// 带方形封面的列表行：作品名、一行说明，右侧可有值；[progress] 为进度条。
BloomNativeNode nativeItemLabel(
  BuildContext context,
  WidgetRef ref, {
  required String sourceId,
  required String? cover,
  Headers? headers,
  required String title,
  required String subtitle,
  String? value,
  double? progress,
  bool chevron = false,
  bool? selected,
  int? rank,
}) => BloomNativeRow(
  children: [
    if (rank != null)
      BloomNativeText(
        '$rank',
        style: BloomNativeTextStyle.headline,
        secondary: rank > 3,
      ).frame(width: rank < 100 ? 24 : 36),
    if (selected != null)
      BloomNativeSymbol(
        selected ? 'checkmark.circle.fill' : 'circle',
        size: 22,
        color:
            (selected
                    ? CupertinoColors.systemBlue
                    : CupertinoColors.tertiaryLabel)
                .resolveFrom(context),
      ),
    nativeCover(
      context,
      ref,
      sourceId: sourceId,
      url: cover,
      headers: headers,
      width: 56,
      height: 56,
      radius: 6,
    ),
    BloomNativeColumn(
      spacing: 3,
      children: [
        BloomNativeText(title, maxLines: 1),
        BloomNativeText(
          subtitle,
          style: BloomNativeTextStyle.footnote,
          secondary: true,
          maxLines: 2,
        ),
        if (progress != null)
          BloomNativeProgress(value: progress.clamp(0.0, 1.0)),
      ],
    ),
    BloomNativeSpacer(),
    if (value != null)
      BloomNativeText(
        value,
        style: BloomNativeTextStyle.subheadline,
        secondary: true,
        maxLines: 1,
      ),
    if (chevron) nativeChevron(context),
  ],
);

/// 表单里的输入行：左侧为名称，右侧输入。
BloomNativeNode nativeFieldRow({
  required String label,
  required String value,
  required ValueChanged<String>? onChanged,
  String placeholder = '',
  bool secure = false,
  BloomNativeKeyboard keyboard = BloomNativeKeyboard.text,
  BloomNativeTextInputContentType? contentType,
}) => BloomNativeLabeledContent(
  title: label,
  child: BloomNativeTextField(
    placeholder: placeholder,
    value: value,
    onChanged: onChanged,
    secure: secure,
    autocorrect: false,
    keyboard: keyboard,
    capitalization: BloomNativeTextCapitalization.none,
    contentType: contentType,
  ),
);
