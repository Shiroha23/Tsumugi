part of 'adaptive.dart';

/// 当前子树是否用 iOS 26 的系统控件（architecture §4.8.4）；为 false 时用 Flutter 绘制的 Cupertino 控件。
abstract final class AppNativeControls {
  static bool of(BuildContext context) =>
      AppPlatformStyle.of(context) == AppPlatformStyle.cupertino &&
      (context
              .dependOnInheritedWidgetOfExactType<AppNativeControlsScope>()
              ?.enabled ??
          n.PlatformVersion.isIOS26OrLater);

  /// 让原生视图在 Flutter 的弹出层打开时让位，加在根导航器上。
  static List<NavigatorObserver> navigatorObservers(AppPlatformStyle style) => [
    if (style == AppPlatformStyle.cupertino) n.CNTabBarRouteObserver(),
  ];
}

/// 覆盖 [AppNativeControls.of]，供测试分别走两条路径。
class AppNativeControlsScope extends InheritedWidget {
  const AppNativeControlsScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  @override
  bool updateShouldNotify(AppNativeControlsScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// 列表里的系统控件：手指按在控件上滚动页面时，不让控件跟着切换。
///
/// 控件直接收到触摸（见 `AppBinding`），不知道页面已经开始滚动，松手时仍会报告新值；
/// UIKit 的滚动视图会取消这次触摸，这里改为忽略新值，并让控件回到原来的状态。
class _NativeInput extends StatefulWidget {
  const _NativeInput({required this.builder});

  /// `guard` 包住控件的回调。
  final Widget Function(
    BuildContext context,
    void Function(VoidCallback change) guard,
  )
  builder;

  @override
  State<_NativeInput> createState() => _NativeInputState();
}

class _NativeInputState extends State<_NativeInput> {
  ScrollPosition? _position;
  bool _pressed = false;
  bool _scrolled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.isScrollingNotifier.removeListener(_onScroll);
    _position = Scrollable.maybeOf(context)?.position;
    _position?.isScrollingNotifier.addListener(_onScroll);
  }

  @override
  void dispose() {
    _position?.isScrollingNotifier.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (_pressed && _position!.isScrollingNotifier.value) _scrolled = true;
  }

  void _guard(VoidCallback change) {
    if (!_scrolled) return change();
    // 控件包在回调之后记下新值，下一帧重建时再把原值发回去。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) {
      _pressed = true;
      _scrolled = _position?.isScrollingNotifier.value ?? false;
    },
    onPointerUp: (_) => _pressed = false,
    onPointerCancel: (_) => _pressed = false,
    child: widget.builder(context, _guard),
  );
}

/// 图标对应的 SF Symbol；没有对应的返回 null，由控件包把原图标画成图片。
@visibleForTesting
String? sfSymbolName(IconData icon) => switch (icon) {
  Icons.add || Icons.add_rounded => 'plus',
  Icons.apps || Icons.apps_outlined => 'square.grid.2x2',
  Icons.arrow_back || Icons.arrow_back_rounded => 'chevron.backward',
  Icons.bookmark || Icons.bookmark_rounded => 'bookmark.fill',
  Icons.bookmark_border || Icons.bookmark_border_rounded => 'bookmark',
  Icons.category => 'square.grid.2x2.fill',
  Icons.category_outlined ||
  Icons.grid_view_outlined ||
  Icons.grid_view_rounded => 'square.grid.2x2',
  Icons.close || Icons.close_rounded => 'xmark',
  Icons.cookie_outlined => 'eraser',
  Icons.content_paste => 'doc.on.clipboard',
  Icons.copy => 'doc.on.doc',
  Icons.delete_outline || Icons.delete_outline_rounded => 'trash',
  Icons.download_outlined ||
  Icons.download_rounded ||
  Icons.download => 'arrow.down.circle',
  Icons.extension => 'square.stack.3d.up.fill',
  Icons.extension_outlined => 'square.stack.3d.up',
  Icons.file_open_outlined => 'doc.text',
  Icons.filter_list ||
  Icons.filter_list_rounded => 'line.3.horizontal.decrease',
  Icons.history || Icons.history_rounded => 'clock.arrow.circlepath',
  Icons.home || Icons.home_rounded => 'house.fill',
  Icons.home_outlined => 'house',
  Icons.info_outline || Icons.info_outline_rounded => 'info.circle',
  Icons.inventory_2_outlined => 'shippingbox',
  Icons.leaderboard || Icons.leaderboard_rounded => 'chart.bar.fill',
  Icons.leaderboard_outlined => 'chart.bar',
  Icons.list || Icons.list_rounded => 'list.bullet',
  Icons.login ||
  Icons.public ||
  Icons.language ||
  Icons.language_rounded => 'globe',
  Icons.menu_book || Icons.menu_book_rounded => 'book.fill',
  Icons.menu_book_outlined => 'book',
  Icons.more_horiz || Icons.more_vert || Icons.more_vert_rounded => 'ellipsis',
  Icons.music_note => 'music.note',
  Icons.music_note_outlined => 'music.note',
  Icons.ondemand_video => 'play.rectangle',
  Icons.open_in_new || Icons.open_in_new_rounded => 'arrow.up.forward.app',
  Icons.pause || Icons.pause_rounded => 'pause',
  Icons.person || Icons.person_rounded => 'person.fill',
  Icons.person_outline || Icons.person_outline_rounded => 'person',
  Icons.play_arrow ||
  Icons.play_arrow_outlined ||
  Icons.play_arrow_rounded => 'play',
  Icons.refresh || Icons.refresh_rounded => 'arrow.clockwise',
  Icons.save_alt => 'square.and.arrow.up.on.square',
  Icons.search || Icons.search_rounded => 'magnifyingglass',
  Icons.sell => 'tag.fill',
  Icons.sell_outlined => 'tag',
  Icons.settings_outlined ||
  Icons.tune ||
  Icons.tune_rounded => 'slider.horizontal.3',
  Icons.share || Icons.share_rounded => 'square.and.arrow.up',
  Icons.system_update_alt => 'arrow.down.to.line',
  Icons.update || Icons.update_rounded => 'clock.arrow.2.circlepath',
  _ => null,
};

n.CNSymbol? _symbol(IconData? icon, {double size = 17}) => switch (icon) {
  null => null,
  final icon => switch (sfSymbolName(icon)) {
    null => null,
    final name => n.CNSymbol(name, size: size),
  },
};

/// 没有对应 SF Symbol 的图标。
IconData? _glyph(IconData? icon) =>
    icon == null || sfSymbolName(icon) != null ? null : icon;

IconData? _iconOf(Widget? widget) => switch (widget) {
  Icon(:final icon) => icon,
  AppIcon(:final icon) => icon,
  _ => null,
};
