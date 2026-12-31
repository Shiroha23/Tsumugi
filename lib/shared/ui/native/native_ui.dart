/// SwiftUI 页面的积木（docs/design/ios.md §13）。`bloom_native_ui` 只在这个目录引用，
/// 其他地方从这里取用。
library;

import 'dart:math' as math;

import 'package:bloom_native_ui/bloom_native_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoDynamicColor;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Theme;

import '../../../sources/model/common.dart';
import '../../theme/app_tokens.dart';
import '../adaptive/adaptive.dart';
import '../platform_style.dart';
import 'native_bar.dart';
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
        BloomNativeSafeAreaBarVertical,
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

  /// 导航栏右侧的按钮，每组共用一块玻璃。
  List<List<NativeBarItem>> bar(BuildContext context, WidgetRef ref) =>
      const [];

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
  Color? iconColor,
  required String title,
  String? subtitle,
  String? value,
  bool chevron = false,
  bool external = false,
  bool checked = false,
}) => BloomNativeRow(
  children: [
    if (icon != null)
      nativeIconTile(context, icon, iconColor ?? CupertinoColors.systemBlue),
    if (subtitle == null)
      BloomNativeText(title)
    else
      BloomNativeColumn(
        spacing: 2,
        children: [
          BloomNativeText(title, maxLines: 1),
          BloomNativeText(
            subtitle,
            style: BloomNativeTextStyle.subheadline,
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
    if (external)
      BloomNativeSymbol(
        'arrow.up.right',
        size: 14,
        color: CupertinoColors.tertiaryLabel.resolveFrom(context),
      ),
    if (chevron) nativeChevron(context),
  ],
);

/// 列表行前的彩色图标块，28 见方（ios.md §4.2）。
BloomNativeNode nativeIconTile(
  BuildContext context,
  IconData icon,
  Color color,
) =>
    BloomNativeSymbol(
          sfSymbolName(icon) ?? 'circle',
          size: 15.75,
          color: CupertinoColors.white,
        )
        .frame(width: 28, height: 28)
        .background(CupertinoDynamicColor.resolve(color, context))
        .clip(cornerRadius: 8);

/// 源的首字块：列表行 32，源页的图块 64（ios.md §5.7、§5.8）。
BloomNativeNode nativeMonogram(
  BuildContext context,
  String name,
  double size,
) =>
    BloomNativeText(
          name.trim().isEmpty ? '?' : name.trim().characters.first,
          style: size > 48
              ? BloomNativeTextStyle.title
              : BloomNativeTextStyle.subheadline,
          bold: true,
          color: AppColors.of(context).accent,
        )
        .frame(width: size, height: size)
        // 列表行在分组卡片上，深色时要比卡片再亮一级。
        .background(
          size > 48
              ? AppColors.of(context).card
              : CupertinoColors.tertiarySystemGroupedBackground.resolveFrom(
                  context,
                ),
        )
        .clip(cornerRadius: size / 4);

/// 点 [face] 弹出的系统菜单。包里的 `BloomNativeMenu` 只能写文字与图标，
/// 系统组件本身能用任意内容作标签。
BloomNativeNode nativeMenu({
  String? key,
  required String label,
  required BloomNativeNode face,
  required List<BloomNativeNode> children,
}) => BloomNativeNode(
  type: 'menu',
  key: key,
  props: {'label': label},
  slots: {'label': face.accessibility(label: label)},
  children: children,
);

/// 列表底部筛选本页内容的搜索框（ios.md §4.5）。包里的输入框自带圆角方框，
/// 去不掉，所以不再垫玻璃；后面的模糊由系统的底栏效果提供。
BloomNativeNode nativeListSearch(
  BloomNativeNode list, {
  required String placeholder,
  required String value,
  required ValueChanged<String> onChanged,
}) => list.safeAreaBarVertical(
  BloomNativeTextField(
    key: 'filter',
    placeholder: placeholder,
    value: value,
    autocorrect: false,
    capitalization: BloomNativeTextCapitalization.none,
    submitLabel: BloomNativeSubmitLabel.search,
    onChanged: onChanged,
  ).padding(nativePageInset),
  edge: BloomNativeSafeAreaBarVertical.bottom,
);

/// 行尾的开关。放在一个内容恰好放得下的横向滚动视图里：开关自带一个空标题，系统会把
/// 行间的分隔线对齐到它，只剩开关下面一小段；滚动视图不把里面的对齐位置报给外面。
BloomNativeNode nativeRowSwitch({
  required String label,
  required bool value,
  required ValueChanged<bool>? onChanged,
}) => BloomNativeScrollView(
  axis: BloomNativeAxis.horizontal,
  showsIndicators: false,
  child: BloomNativeToggle(
    label: '',
    value: value,
    onChanged: onChanged,
  ).frame(width: 76, height: 34).accessibility(label: label),
).frame(width: 76, height: 34);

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
  double radius = 10,
  bool shade = false,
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
          shade: shade ? scale : null,
        );
    final key = NativeCovers.keyOf(
      sourceId,
      url,
      w,
      h,
      shade: shade ? scale : null,
    );
    file = ref.watch(nativeCoversProvider.select((covers) => covers[key]));
  }
  final loading = BloomNativeSpacer().frame(width: width, height: height);
  final missing = BloomNativeSymbol(
    'photo',
    size: math.min(width, height) / 4,
    color: CupertinoColors.tertiaryLabel.resolveFrom(context),
  ).frame(width: width, height: height);
  // 包里的 `BloomNativeImage` 只收 http(s) 地址，系统组件本身能读本地文件。
  BloomNativeNode image(BloomNativeNode error) => BloomNativeNode(
    type: 'asyncImage',
    props: {
      'url': file.toString(),
      'width': width,
      'height': height,
      'resizable': true,
    },
    slots: {'loading': loading, 'error': error},
  );
  return (url == null || url.isEmpty
          ? missing
          : file == null
          ? loading
          // `AsyncImage` 在加载途中滚出画面会算作失败，而且不再重试；
          // 出错时换一个新的再读，最多两次。
          : image(image(image(missing))))
      .background(CupertinoColors.tertiarySystemFill.resolveFrom(context))
      .clip(cornerRadius: radius);
}

/// 封面下面带标题的格子。标题占满 [titleLines] 行的高度，同一行的封面才会对齐；
/// [rank] 为名次，写在标题前（ios.md §5.17）。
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
  int titleLines = 2,
  int? rank,
}) {
  final titleHeight = MediaQuery.textScalerOf(context)
      .scale(rank == null ? 18.0 * titleLines : 22);
  final text = BloomNativeText(
    title,
    style: BloomNativeTextStyle.footnote,
    maxLines: titleLines,
  );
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
        _leading(
          BloomNativeColumn(
            spacing: 0,
            children: [
              if (rank == null)
                text
              else
                BloomNativeRow(
                  spacing: 6,
                  children: [_rank(context, rank), text],
                ),
              BloomNativeSpacer(minLength: 0),
            ],
          ),
        ).frame(width: width, height: titleHeight),
      ],
    ),
  );
}

/// 名次：前三名系统蓝，其余次要色。
BloomNativeNode _rank(BuildContext context, int rank) => BloomNativeText(
  '$rank',
  bold: true,
  color: rank > 3 ? null : AppColors.of(context).accent,
  secondary: rank > 3,
  maxLines: 1,
);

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
        size: BloomNativeControlSize.small,
        onPressed: onAction,
        child: BloomNativeText(
          actionLabel,
          style: BloomNativeTextStyle.subheadline,
          color: CupertinoColors.systemBlue,
        ),
      ),
  ],
);

/// 横滑的一行，两端留出页面边距。不用 `LazyHStack`：它按第一项估算整行的高度，
/// 真机上整行被压成一条线。每行的项目数由调用处限制。
BloomNativeNode nativeShelf({
  required double spacing,
  required List<BloomNativeNode> children,
}) => BloomNativeScrollView(
  axis: BloomNativeAxis.horizontal,
  showsIndicators: false,
  child: BloomNativeRow(
    spacing: spacing,
    children: [_edge(spacing), ...children, _edge(spacing)],
  ),
);

/// 与旁边一项的间距加起来正好是页面边距。
BloomNativeNode _edge(double spacing) =>
    BloomNativeSpacer(minLength: 0)
        .frame(width: nativePageInset - spacing, height: 0);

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

/// 占满去掉左右边距后的宽度，不满时靠左。
BloomNativeNode nativeInset(double contentWidth, BloomNativeNode child) =>
    _leading(child).frame(width: contentWidth);

/// 包里的 `frame` 给固定宽度时总是居中，[BloomNativeAlignment] 只管撑满的那一层，
/// 所以先撑满并靠左，再定宽。
BloomNativeNode _leading(BloomNativeNode child) =>
    child.frame(expandWidth: true, alignment: BloomNativeAlignment.leading);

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
  int subtitleLines = 2,
  String? value,
  double? progress,
  bool chevron = false,
  bool? selected,
  int? rank,
  BloomNativeNode? trailing,
}) => BloomNativeRow(
  children: [
    if (rank != null) _rank(context, rank).frame(width: rank < 100 ? 20 : 32),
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
        if (subtitle.isNotEmpty)
          BloomNativeText(
            subtitle,
            style: BloomNativeTextStyle.subheadline,
            secondary: true,
            maxLines: subtitleLines,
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
    ?trailing,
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
