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
import '../cupertino_pad.dart';
import '../cupertino_search_bar.dart' show cupertinoSearchHeight;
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
        BloomNativeSectionMargins,
        BloomNativeSlider,
        BloomNativeSpacer,
        BloomNativeStack,
        BloomNativeSymbol,
        BloomNativeTab,
        BloomNativeTabs,
        BloomNativeText,
        BloomNativeTextSpan,
        BloomNativeTextStyle,
        BloomNativeToggle,
        BloomNativeToolbarGroup,
        BloomNativeToolbarPlacement,
        BloomNativeVerticalAlignment,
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

  /// 与右侧按钮同一行、由外壳画的大标题；没有时为 null。
  String? barTitle(BuildContext context) => null;

  /// 叠在列表底部、筛选本页内容的搜索框；没有时为 null。
  NativeListSearch? search(BuildContext context, WidgetRef ref) => null;

  void dispose() {}
}

/// 底部搜索框的提示、文字与变化。
typedef NativeListSearch = ({
  String placeholder,
  TextEditingController controller,
  ValueChanged<String> onChanged,
});

/// 标签页里用系统导航换页的一页。
abstract class NativeStackPage extends NativePage {
  List<String> _path = const [];
  final _visited = <String>{};

  List<String> get path => _path;

  /// 页面里的大标题已经滚出画面。
  bool _titleGone = false;

  /// 根页上由外壳画在导航栏那一行的大标题。会推入下级页的根页用它：从下级页返回后，
  /// 系统给根页留出导航栏的一行，页面自己画的标题会被挤下去。
  String? rootBarTitle(BuildContext context, String title) =>
      _path.isEmpty && !_titleGone && nativeTitleInPage(context) ? title : null;

  /// 根页：大标题与内容。[children] 随标题一起滚动；没有时 [fixed] 自己处理滚动。
  /// [barRow] 时标题由 [barTitle] 画在导航栏那一行。
  BloomNativeNode titled(
    BuildContext context,
    String title, {
    List<BloomNativeNode>? children,
    BloomNativeNode? fixed,
    bool barRow = false,
    BloomNativeNode Function(BloomNativeNode page)? wrap,
  }) {
    BloomNativeNode wrapped(BloomNativeNode page) => wrap?.call(page) ?? page;
    if (!nativeTitleInPage(context)) {
      return wrapped(fixed ?? nativeScrollPage(children!))
          .navigationTitle(title);
    }
    void visible(bool value) {
      if (_titleGone == value) update(() => _titleGone = !value);
    }

    if (barRow) {
      return wrapped(
        fixed ??
            BloomNativeScrollView(
              child: BloomNativeColumn(
                spacing: 0,
                alignment: BloomNativeAlignment.center,
                children: [
                  nativeOnVisible(
                    id: 'title/$title',
                    onVisible: () => visible(true),
                    onHidden: () => visible(false),
                    child: BloomNativeSpacer(minLength: 0)
                        .frame(height: 13)
                        .frame(expandWidth: true),
                  ),
                  _pageColumn(children!),
                ],
              ).frame(expandWidth: true),
            ),
        // 看不见的字让系统一直留着导航栏那一行；只有空格时系统会显示一对引号。
      ).navigationTitle(_titleGone ? title : '\u2800', largeTitle: false);
    }
    final height = math.max(41.0, MediaQuery.textScalerOf(context).scale(41));
    final large = BloomNativeColumn(
      key: 'large-title',
      spacing: 0,
      children: [
        nativeInset(
          nativeContentWidth(context),
          BloomNativeText(
            title,
            style: BloomNativeTextStyle.largeTitle,
            bold: true,
            maxLines: 1,
          ),
        ).frame(height: height),
        BloomNativeSpacer(minLength: 0).frame(height: 8),
      ],
    );
    if (fixed != null) {
      return wrapped(fixed).safeAreaBarVertical(
        large,
        edge: BloomNativeSafeAreaBarVertical.top,
        spacing: 0,
      );
    }
    return wrapped(
      BloomNativeScrollView(
        child: BloomNativeColumn(
          spacing: 0,
          alignment: BloomNativeAlignment.center,
          children: [
            nativeOnVisible(
              id: 'title/$title',
              onVisible: () => visible(true),
              onHidden: () => visible(false),
              child: large,
            ),
            _pageColumn(children!),
          ],
        ).frame(expandWidth: true),
      ),
    ).safeAreaBarVertical(
      // 外层的组件不能增减，否则系统会重建滚动视图，回到顶部。
      _titleGone
          ? BloomNativeText(
              title,
              style: BloomNativeTextStyle.headline,
              maxLines: 1,
            ).frame(height: 44).frame(expandWidth: true)
          : BloomNativeSpacer(minLength: 0).frame(height: 0),
      edge: BloomNativeSafeAreaBarVertical.top,
      spacing: 0,
    );
  }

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

/// 根页的大标题由页面自己画：系统导航栏在大标题上面总要空出一行（用户要求四个标签页
/// 都不留）。iPad 那一行有侧边栏按钮，横屏手机只有小标题，仍用系统的（ios.md §3.2）。
bool nativeTitleInPage(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.height >= 480 && !CupertinoPadScope.fits(size);
}

/// 文字的宽度，按应用当前的字号设置。
double nativeTextWidth(
  BuildContext context,
  String text, {
  double size = 17,
  FontWeight weight = FontWeight.w400,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style
          .copyWith(fontSize: size, fontWeight: weight),
    ),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

/// [text] 按宽 [width] 排成 [maxLines] 行放得下的部分，后面还要接 [more]；全放得下时为 null。
/// 多留两个字：系统的换行与这里算的可能差一点。
String? nativeClippedText(
  BuildContext context,
  String text, {
  required String more,
  required double width,
  required double size,
  required int maxLines,
}) {
  final base = DefaultTextStyle.of(context).style.copyWith(fontSize: size);
  final painter = TextPainter(
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    maxLines: maxLines,
  );
  bool fits(String value) {
    painter
      ..text = TextSpan(text: value, style: base)
      ..layout(maxWidth: width);
    return !painter.didExceedMaxLines;
  }

  String? result;
  if (!fits(text)) {
    final chars = text.characters;
    var (low, high) = (0, chars.length);
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (fits('${chars.take(middle)}… $more\u3000\u3000|')) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    result = chars.take(low).string.trimRight();
  }
  painter.dispose();
  return result;
}

/// 一段文字，宽 [width]，最多 [maxLines] 行（null 为不限）。系统把按钮与菜单里的多行文字
/// 居中，包里不能改，所以按应用算的换行每行各放一段。[tail] 接在最后一行后面。
BloomNativeNode nativeLines(
  BuildContext context,
  String text, {
  required double width,
  required double size,
  required BloomNativeTextStyle style,
  int? maxLines,
  double spacing = 0,
  bool secondary = false,
  Color? color,
  BloomNativeTextSpan? tail,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.copyWith(fontSize: size),
    ),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
    // 系统的字距可能差一点，留些余地。
  )..layout(maxWidth: width * .985);
  final lines = <String>[];
  var at = 0;
  while (at < text.length) {
    if (maxLines != null && lines.length == maxLines - 1) {
      lines.add(text.substring(at).replaceAll('\n', ' '));
      break;
    }
    final range = painter.getLineBoundary(TextPosition(offset: at));
    final end = range.end > at ? range.end : at + 1;
    lines.add(text.substring(at, end).trimRight());
    // 换行符不算在行里。
    at = end < text.length && text[end] == '\n' ? end + 1 : end;
  }
  painter.dispose();
  BloomNativeNode line(int i) => i == lines.length - 1 && tail != null
      ? BloomNativeText.rich(
          [BloomNativeTextSpan(text: lines[i]), tail],
          key: '$i',
          style: style,
          secondary: secondary,
          color: color,
          maxLines: 1,
        )
      : BloomNativeText(
          lines[i].isEmpty ? ' ' : lines[i],
          key: '$i',
          style: style,
          secondary: secondary,
          color: color,
          maxLines: 1,
        );
  return lines.length < 2
      ? BloomNativeText(
          text,
          style: style,
          secondary: secondary,
          color: color,
          maxLines: maxLines,
        )
      : BloomNativeColumn(
          spacing: spacing,
          children: [for (var i = 0; i < lines.length; i++) line(i)],
        );
}

/// 行内的小胶囊按钮：强调色文字与 14% 的强调色底（ios.md §3.5）。
/// 系统的 `bordered` 在列表里是灰底。
BloomNativeNode nativeTintedButton(
  BuildContext context, {
  String? key,
  required String label,
  required VoidCallback onPressed,
}) {
  final accent = AppColors.of(context).accent;
  return BloomNativeButton(
    key: key,
    label: label,
    style: BloomNativeButtonStyle.plain,
    onPressed: onPressed,
    child:
        BloomNativeText(
              label,
              style: BloomNativeTextStyle.subheadline,
              color: accent,
              maxLines: 1,
            )
            .frame(
              width: math.max(
                58,
                nativeTextWidth(context, label, size: 15) + 28,
              ),
              height: MediaQuery.textScalerOf(context).scale(34),
            )
            .background(accent.withValues(alpha: 0.14))
            .clip(cornerRadius: MediaQuery.textScalerOf(context).scale(17)),
  );
}

/// 横条进度。系统的进度条会占满给它的高度，固定为 4。
BloomNativeNode nativeProgressBar(double value) =>
    BloomNativeProgress(value: value.clamp(0.0, 1.0)).frame(height: 4);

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
  // 图标块到文字 14（ios.md §4.2）。
  spacing: icon == null ? 12 : 14,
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

/// 列表行前的彩色图标块，28 见方（ios.md §4.2）。只占 22 高，行高由文字决定：
/// 系统列表行的高是内容加上下各 15。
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
        .clip(cornerRadius: 8)
        .frame(width: 28, height: 22);

/// 源的首字块：列表行 32，源页的图块 64（ios.md §5.7、§5.8）。
BloomNativeNode nativeMonogram(
  BuildContext context,
  String name,
  double size,
) =>
    // 画在画布上：系统会把列表的分隔线对齐到行里第一段文字，首字不能算。
    BloomNativeCanvas(
          width: size,
          height: size,
          commands: [
            BloomNativeCanvasTextCommand(
              text: name.trim().isEmpty ? '?' : name.trim().characters.first,
              x: size / 2,
              y: size / 2,
              // 32 的字号 15，64 的 26（ios.md §5.7、§5.8）。
              fontSize: size > 48 ? 26 : 15,
              weight: 'semibold',
              anchor: BloomNativeCanvasTextAnchor.center,
              color: AppColors.of(context).accent,
            ),
          ],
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

/// 给叠在列表底部的搜索框（[NativePage.search]）留出位置，最后一行能完整滚出来。
BloomNativeNode nativeListSearchSpace(
  BuildContext context,
  BloomNativeNode list,
) => list.safeAreaBarVertical(
  BloomNativeSpacer(minLength: 0)
      .frame(height: cupertinoSearchHeight(context, bottom: true) + 8),
  edge: BloomNativeSafeAreaBarVertical.bottom,
  spacing: 0,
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
  // 系统画的开关右边比它的布局宽 2，里面收窄 4 才不会被滚动视图裁掉。
  child: BloomNativeToggle(
    label: '',
    value: value,
    onChanged: onChanged,
  ).frame(width: 72).frame(width: 76, height: 34).accessibility(label: label),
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
  bool shadow = false,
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
          shadow: shadow ? (scale: scale, radius: radius) : null,
        );
    final key = NativeCovers.keyOf(
      sourceId,
      url,
      w,
      h,
      shade: shade ? scale : null,
      shadow: shadow,
    );
    file = ref.watch(nativeCoversProvider.select((covers) => covers[key]));
  }
  final loading = BloomNativeSpacer().frame(width: width, height: height);
  final missing = BloomNativeSymbol(
    'photo',
    size: math.min(width, height) / 4,
    color: CupertinoColors.tertiaryLabel.resolveFrom(context),
  ).frame(width: width, height: height);
  // 阴影画在图片里，四周多出一圈透明边（包里没有阴影）。
  final margin = shadow ? 2 * nativeCoverShadowMargin : 0;
  // 包里的 `BloomNativeImage` 只收 http(s) 地址，系统组件本身能读本地文件。
  BloomNativeNode image(BloomNativeNode error) => BloomNativeNode(
    type: 'asyncImage',
    props: {
      'url': file.toString(),
      'width': width + margin,
      'height': height + margin,
      'resizable': true,
    },
    slots: {'loading': loading, 'error': error},
  );
  if (shadow && file != null) {
    return image(image(image(missing))).frame(width: width, height: height);
  }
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
      .scale(rank == null || titleLines > 1 ? 18.0 * titleLines : 22);
  final text = titleLines == 1
      ? BloomNativeText(
          title,
          style: BloomNativeTextStyle.footnote,
          maxLines: 1,
        )
      : nativeLines(
          context,
          title,
          width: width,
          size: 13,
          style: BloomNativeTextStyle.footnote,
          maxLines: titleLines,
          spacing: 2,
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
                  // 标题两行时名次与第一行对齐。
                  children: titleLines == 1
                      ? [_rank(context, rank), text]
                      : [
                          for (final child in [_rank(context, rank), text])
                            BloomNativeColumn(
                              spacing: 0,
                              children: [
                                child,
                                BloomNativeSpacer(minLength: 0),
                              ],
                            ),
                        ],
                ),
              BloomNativeSpacer(minLength: 0),
            ],
          ),
          // 网格的行距比列距多 4，包里的网格只能给一个间距。
        ).frame(width: width, height: titleHeight + (titleLines > 1 ? 4 : 0)),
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

/// 分组标题（Title 3 Semibold，[large] 为 Title 2 Bold），[count] 为后面次要色的数量，右侧可带一个文字按钮。
BloomNativeNode nativeSectionHeader({
  required String title,
  int? count,
  bool large = false,
  String? actionLabel,
  VoidCallback? onAction,
}) => BloomNativeRow(
  children: [
    // 富文本的加粗按系统的强调字重，Title 3 为 Semibold；普通文字的加粗是 Bold。
    BloomNativeText.rich([
      BloomNativeTextSpan(
        text: title,
        style: large
            ? BloomNativeTextStyle.title2
            : BloomNativeTextStyle.title3,
        bold: true,
      ),
      if (count != null)
        BloomNativeTextSpan(
          text: '  $count',
          style: BloomNativeTextStyle.subheadline,
          color: CupertinoColors.systemGrey,
        ),
    ]),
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
BloomNativeNode nativeScrollPage(
  List<BloomNativeNode> children, {
  double top = 0,
}) => BloomNativeScrollView(
  child: top == 0
      ? _pageColumn(children)
      : BloomNativeColumn(
          spacing: 0,
          children: [
            BloomNativeSpacer(minLength: 0).frame(height: top),
            _pageColumn(children),
          ],
        ),
);

BloomNativeNode _pageColumn(List<BloomNativeNode> children) =>
    BloomNativeColumn(
      spacing: 16,
      alignment: BloomNativeAlignment.center,
      children: children,
    ).frame(expandWidth: true);

/// 占满去掉左右边距后的宽度，不满时靠左。
/// [top] 为上面另外空出的高度。
BloomNativeNode nativeInset(
  double contentWidth,
  BloomNativeNode child, {
  double top = 0,
}) => _leading(
  top == 0
      ? child
      : BloomNativeColumn(
          spacing: 0,
          children: [
            BloomNativeSpacer(minLength: 0).frame(height: top),
            child,
          ],
        ),
).frame(width: contentWidth);

/// 包里的 `frame` 给固定宽度时总是居中，[BloomNativeAlignment] 只管撑满的那一层，
/// 所以先撑满并靠左，再定宽。
BloomNativeNode _leading(BloomNativeNode child) =>
    child.frame(expandWidth: true, alignment: BloomNativeAlignment.leading);

/// 导航栏之间的内容宽度：横屏时让出刘海两侧。
double nativeContentWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width -
    MediaQuery.paddingOf(context).horizontal -
    2 * nativePageInset;

/// 分组列表卡片的宽度：iPad 上最宽 648（ios.md §5.18「设置」）。
double nativeListWidth(BuildContext context) =>
    math.min(nativeContentWidth(context), 648);

/// 一页分组列表。卡片在宽的窗口里居中；第一组离导航栏的距离与 §4.3 相同：没有标题的
/// 卡片在 16 处，有标题的标题多让 19（系统自己的是 35 与 0）。
BloomNativeNode nativeListPage(
  BuildContext context,
  List<BloomNativeNode> children, {
  String? key,
}) {
  final free = nativeContentWidth(context) + 2 * nativePageInset - 648;
  final side = free >= 40 ? free / 2 : null;
  return BloomNativeList(
    key: key,
    children: [
      for (final (i, node) in children.indexed)
        if (node.type != 'section' || (side == null && i > 0))
          node
        else
          BloomNativeNode(
            type: node.type,
            key: node.key,
            props: {
              ...node.props,
              'margins': {
                'leading': side,
                'trailing': side,
                if (i == 0) 'top': node.props['title'] == null ? 16.0 : 19.0,
                if (node.props['margins'] case final Map<Object?, Object?> own)
                  for (final MapEntry(:key, :value) in own.entries)
                    '$key': ?value,
              },
            },
            children: node.children,
            slots: node.slots,
            events: node.events,
          ),
    ],
  );
}

/// 带方形封面的列表行：作品名、一行说明，右侧可有值；[progress] 为进度条。
/// [listRow] 为系统列表里的行：封面只占 42 高，加上系统的上下各 15，行高 72（ios.md §5.4）。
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
  bool listRow = false,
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
    ).frame(width: 56, height: listRow ? 42 : 56),
    BloomNativeColumn(
      spacing: 2,
      children: [
        BloomNativeText(title, maxLines: 1),
        if (subtitle.isNotEmpty)
          BloomNativeText(
            subtitle,
            style: BloomNativeTextStyle.subheadline,
            secondary: true,
            maxLines: subtitleLines,
          ),
        if (progress != null) nativeProgressBar(progress),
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

/// 表单里的输入行：左侧为名称，右侧输入。[width] 为表单的内容宽度，[labelWidth] 为名称
/// 一列的宽度，几行一起时各行的输入对齐。
///
/// 包里的输入框总带圆角方框：把它画大一圈，再裁掉边缘。
BloomNativeNode nativeFieldRow(
  BuildContext context, {
  required String label,
  required double width,
  double? labelWidth,
  required String value,
  required ValueChanged<String>? onChanged,
  String placeholder = '',
  bool secure = false,
  BloomNativeKeyboard keyboard = BloomNativeKeyboard.text,
  BloomNativeTextInputContentType? contentType,
}) {
  final name = labelWidth ?? nativeTextWidth(context, label);
  // 减去系统列表行的左右内边距（最多 20）与中间的 16。
  final field = math.max(80.0, width - 2 * 20 - name - 16);
  final height = MediaQuery.textScalerOf(context).scale(22);
  final input = BloomNativeTextField(
    placeholder: placeholder,
    value: value,
    onChanged: onChanged,
    secure: secure,
    autocorrect: false,
    keyboard: keyboard,
    capitalization: BloomNativeTextCapitalization.none,
    contentType: contentType,
  );
  // 深色时方框的底色与列表行不同，裁掉边缘反而露出一块黑：保留系统的整个方框。
  final dark = Theme.of(context).brightness == Brightness.dark;
  return _leading(
    BloomNativeRow(
      spacing: 0,
      children: [
        _leading(BloomNativeText(label, maxLines: 1)).frame(width: name),
        BloomNativeSpacer(minLength: 0).frame(width: 16, height: 0),
        dark
            ? input
                  .frame(width: field, height: height + 12)
                  .accessibility(label: label)
                  .frame(width: field, height: height)
            : input
                  .frame(width: field + 12, height: height + 12)
                  .accessibility(label: label)
                  .frame(width: field, height: height)
                  .clip(cornerRadius: 0),
      ],
    ),
  );
}
