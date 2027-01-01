import 'dart:math' as math;
import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/me/me_routes.dart';
import '../features/sources/import_source_dialog.dart';
import '../features/sources/sources_routes.dart';
import '../shared/ui/fluent_layout.dart';
import '../shared/ui/window_fullscreen.dart';
import '../shared/ui/window_pip.dart';
import '../shared/ui/platform_style.dart';
import 'fluent_global_search_box.dart';
import 'window_buttons.dart';
import 'theme.dart' show buildFluentTheme;
import '../l10n/l10n.dart';

// 标题栏内容由页面提供；shared 层的页面（如验证页）也要用，所以定义在 shared/ui。
export '../shared/ui/platform_style.dart' show WindowCaptionContent;

abstract final class WindowChrome {
  static const _channel = OptionalMethodChannel('tsumugi/window');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  /// 接收原生侧的消息：拖入的文件，以及窗口按钮的状态。[open] 为 null 时停止接收。
  static void listen(
    Future<void> Function(String)? open, {
    ValueChanged<WindowButtonsState>? onButtons,
  }) {
    if (open == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    Future<void> queue = Future.value();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'windowButtons') {
        final state = call.arguments as Map<Object?, Object?>;
        onButtons?.call((
          hover: WindowButton.fromHit(state['hover']),
          pressed: WindowButton.fromHit(state['pressed']),
          maximized: state['maximized'] == true,
        ));
        return;
      }
      if (call.method != 'dropFiles') throw MissingPluginException();
      if (call.arguments case final List<Object?> paths) {
        for (final path in paths.whereType<String>()) {
          if (path.toLowerCase().endsWith('.json')) {
            // Keep confirmation dialogs sequential, including separate drops.
            queue = queue.then((_) => open(path)).catchError((
              Object error,
              StackTrace stack,
            ) {
              FlutterError.reportError(
                FlutterErrorDetails(exception: error, stack: stack),
              );
            });
          }
        }
        await queue;
      }
    });
  }

  static Future<String> backdrop() async {
    if (!supported) return 'legacy';
    return await _channel.invokeMethod<String>('backdrop') ?? 'legacy';
  }

  static Future<void> setDark(bool dark) async {
    if (supported) await _channel.invokeMethod<void>('setDark', dark);
  }

  static Future<void> pressButton(WindowButton button) async {
    if (supported) await _channel.invokeMethod<void>('pressButton', button.hit);
  }

  static Future<void> setCaption(
    double height,
    List<Rect> interactiveRects,
  ) async {
    if (!supported) return;
    await _channel.invokeMethod<void>('setCaption', {
      'height': height,
      'interactiveRects': [
        for (final r in interactiveRects) [r.left, r.top, r.right, r.bottom],
      ],
    });
  }
}

class WindowFrame extends StatefulWidget {
  const WindowFrame({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> with WidgetsBindingObserver {
  WindowButtonsState _buttons = (hover: null, pressed: null, maximized: false);

  // WinUI TitleBar：有内容时高 48，否则 32；内容右侧至少留 48 供拖动。
  // 搜索框最宽 580 照 WinUI Gallery，位置见 docs/design/windows.md §3。
  static const _searchMaxWidth = 580.0;
  static const _searchMinCenteredWidth = 200.0;
  static const _minDragWidth = 48.0;
  final _searchBox = GlobalKey();
  final _search = WindowSearchController();
  double _captionHeight = 32;

  /// 阅读器、播放页等占满窗口的页面会提供自己的标题，那时不显示全局搜索。
  bool get _showSearch => _search.value != null && _caption.value == null;
  double get height => _showSearch ? 48 : 32;

  // WinUI TitleBar：左边留 2，按钮宽 40、四周外边距 2。
  Rect get back => Rect.fromLTWH(4, 2, 40, height - 4);
  static const _escape = SingleActivator(
    LogicalKeyboardKey.escape,
    includeRepeats: false,
  );
  final _settingsButton = GlobalKey();
  final _detailButton = GlobalKey();
  final _caption = WindowCaptionController();
  final _paneToggle = WindowPaneToggleController();
  double _windowWidth = 0;
  List<Rect> _captionRects = const [];
  String? backdrop;
  bool captionRegistered = false;
  bool canPop = false;
  bool? dark;
  bool _windowFocused = true;

  /// 阅读器、播放页等没有导航窗格，那时窗格还在它们下面。
  bool get _showPaneToggle =>
      _paneToggle.value != null && _caption.value == null;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    binding.deferFirstFrame();
    _prepare().whenComplete(binding.allowFirstFrame);
    widget.router.routerDelegate.addListener(_syncBack);
    _caption.addListener(_onCaption);
    _search.addListener(_onCaption);
    _paneToggle.addListener(_syncBack);
    windowFullscreen.addListener(_onFullscreen);
    windowPip.addListener(_onFullscreen);
    WindowChrome.listen(
      (path) async {
        if (!mounted || windowPip.value) return;
        final overlay =
            widget.router.routerDelegate.navigatorKey.currentState?.overlay;
        if (overlay != null) {
          await showImportSourceDialog(overlay.context, droppedPath: path);
        }
      },
      onButtons: (state) {
        if (mounted && state != _buttons) setState(() => _buttons = state);
      },
    );
    _syncBack();
  }

  Future<void> _prepare() async {
    // Probe native caption support before changing the non-client area.
    if (await WindowChrome.backdrop() == 'legacy') {
      if (mounted) setState(() => backdrop = 'legacy');
      return;
    }
    if (!mounted) return;
    captionRegistered = true;
    await WindowChrome.setCaption(height, const []);
    final actual = await WindowChrome.backdrop();
    if (!mounted) return;
    captionRegistered = actual != 'legacy';
    setState(() => backdrop = actual);
    _syncBack();
  }

  /// 全屏与画中画小窗都不显示标题栏。
  bool get _captionHidden => windowFullscreen.value || windowPip.value;

  void _onCaption() {
    setState(() {});
    _syncBack();
  }

  void _onFullscreen() {
    setState(() {});
    _syncBack();
  }

  void _syncBack() {
    // go_router 更新配置后，等分支 Navigator 完成布局再查询返回栈。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !captionRegistered || backdrop == null) return;
      final uri = widget.router.state.uri;
      final segments = uri.pathSegments;
      // 验证 / 登录等任务页直接推入根 Navigator，路由地址不变；它们会声明标题栏内容，
      // 此时看到的不是源主页面，仍要显示返回。
      final sourceRoot =
          _caption.value == null &&
          segments.length == 2 &&
          segments.first == 'source' &&
          segments.last.isNotEmpty;
      final enabled =
          !sourceRoot &&
          (widget.router.canPop() || _captionBackTarget(uri.path) != null);
      if (enabled != canPop) {
        setState(() => canPop = enabled);
        _syncBack();
      }
      // 全屏时标题栏不显示，整条都当客户区，不能拖动窗口。
      final rects = _captionHidden
          ? [Rect.fromLTWH(0, 0, _windowWidth, height)]
          : [
              if (enabled) back,
              if (_showPaneToggle) _hamburgerRect(enabled),
              for (final key in [_detailButton, _settingsButton, _searchBox])
                if (key.currentContext?.findRenderObject()
                    case final RenderBox button when button.hasSize)
                  button.localToGlobal(Offset.zero) & button.size,
            ];
      if (_captionHeight == height && listEquals(_captionRects, rects)) return;
      _captionHeight = height;
      _captionRects = rects;
      WindowChrome.setCaption(height, rects);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WindowChrome.listen(null);
    widget.router.routerDelegate.removeListener(_syncBack);
    windowFullscreen.removeListener(_onFullscreen);
    windowPip.removeListener(_onFullscreen);
    _caption.dispose();
    _paneToggle.dispose();
    _search.dispose();
    if (captionRegistered) WindowChrome.setCaption(0, const []);
    super.dispose();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.viewId != View.of(context).viewId) return;
    final focused = event.state == ViewFocusState.focused;
    if (_windowFocused != focused) setState(() => _windowFocused = focused);
  }

  String? _captionBackTarget(String path) =>
      path.startsWith('${MeRoutes.licenses}/')
      ? MeRoutes.licenses
      : const {
          '/me/appearance': '/me',
          '/me/sync': '/me',
          '/me/about': '/me',
          MeRoutes.licenses: MeRoutes.about,
          SourcesRoutes.repositories: SourcesRoutes.manage,
          SourcesRoutes.repositoryBrowse: SourcesRoutes.repositories,
        }[path];

  void _goBack() {
    if (_captionBackTarget(widget.router.state.uri.path) case final target?) {
      widget.router.go(target);
    } else {
      widget.router.routerDelegate.popRoute();
    }
  }

  Rect _hamburgerRect(bool hasBack) => hasBack ? back.translate(44, 0) : back;

  /// 搜索框的左边与宽度，以及是否还放得下应用标志和名称。
  ///
  /// 优先相对窗口居中；两侧放不下时照 WinUI TitleBar 的紧凑状态收起标志和名称，改为靠左。
  ({double left, double width, bool compact}) _searchLayout(
    double width,
    double titleLeft,
    double titleWidth,
  ) {
    final right = width - WindowButtons.width - _minDragWidth;
    final titleEnd = titleLeft + 16 + 16 + titleWidth + 16;
    final centered = math.min<double>(
      _searchMaxWidth,
      2 * math.min(width / 2 - titleEnd, right - width / 2),
    );
    if (centered >= _searchMinCenteredWidth) {
      return (left: (width - centered) / 2, width: centered, compact: false);
    }
    return (
      left: titleLeft,
      width: (right - titleLeft).clamp(0.0, _searchMaxWidth),
      compact: true,
    );
  }

  /// WinUI TitleBar 失焦时返回与导航切换按钮为 `TitleBarDeactivatedForegroundBrush`。
  f.ButtonStyle? _captionButtonStyle(f.ResourceDictionary resources) =>
      _windowFocused
      ? null
      : f.ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(
            resources.textFillColorTertiary,
          ),
        );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    if (dark != isDark) {
      dark = isDark;
      WindowChrome.setDark(isDark);
    }
    final highContrast = MediaQuery.highContrastOf(context);
    final showMica = backdrop == 'mica' && !highContrast;
    final fluent =
        f.FluentTheme.maybeOf(context) ??
        buildFluentTheme(theme.brightness, null, highContrast);
    final base = fluent.resources.solidBackgroundFillColorBase;
    Widget captionElement(Widget child) =>
        _windowFocused ? child : Opacity(opacity: .5, child: child);
    if (backdrop == 'legacy') {
      return ColoredBox(color: base, child: widget.child);
    }
    final width = MediaQuery.sizeOf(context).width;
    if (width != _windowWidth) {
      _windowWidth = width;
      _syncBack();
    }
    return WindowCaptionScope(
      hasBack: canPop,
      caption: _caption,
      paneToggle: _paneToggle,
      search: _search,
      mica: showMica,
      // 搜索框的右键菜单与提示需要 Overlay；标题栏在 Navigator 之外，没有现成的。
      child: Overlay.wrap(
        child: ColoredBox(
          color: showMica ? Colors.transparent : base,
          child: Column(
            children: [
              if (!_captionHidden)
                SizedBox(
                  height: height,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          right: 0,
                          bottom: 0,
                          child: WindowButtons(
                            state: _buttons,
                            active: _windowFocused,
                            resources: fluent.resources,
                            onPressed: WindowChrome.pressButton,
                          ),
                        ),
                        if (canPop)
                          Positioned.fromRect(
                            rect: back,
                            child: captionElement(
                              f.IconButton(
                                style: _captionButtonStyle(fluent.resources),
                                onPressed: _goBack,
                                icon: Icon(
                                  f.WindowsIcons.back,
                                  size: 16,
                                  semanticLabel: context.l10n.back,
                                ),
                              ),
                            ),
                          ),
                        ValueListenableBuilder(
                          valueListenable: _paneToggle,
                          builder: (context, paneActions, _) {
                            final showToggle =
                                paneActions != null && _showPaneToggle;
                            final togglePane = paneActions?.enabled == true
                                ? paneActions!.toggle
                                : null;
                            final titleLeft =
                                16.0 +
                                (canPop ? 44 : 0) +
                                (showToggle ? 44 : 0);
                            final search = _showSearch ? _search.value : null;
                            // 与下面的标题文字同一样式，量出来的宽度才放得下整个名称。
                            final titleStyle = DefaultTextStyle.of(context)
                                .style
                                .merge(fluent.typography.caption);
                            final searchLayout = search == null
                                ? null
                                : _searchLayout(
                                    width,
                                    titleLeft,
                                    TextPainter.computeWidth(
                                      text: TextSpan(
                                        text: 'Tsumugi',
                                        style: titleStyle,
                                      ),
                                      textDirection: TextDirection.ltr,
                                      textScaler: MediaQuery.textScalerOf(
                                        context,
                                      ),
                                    ),
                                  );
                            return Stack(
                              children: [
                                if (search != null && searchLayout!.width >= 72)
                                  Positioned(
                                    key: _searchBox,
                                    left: searchLayout.left,
                                    width: searchLayout.width,
                                    top: 8,
                                    height: 32,
                                    child: captionElement(
                                      Opacity(
                                        opacity: _windowFocused ? 1 : .5,
                                        child: FluentGlobalSearchBox(
                                          data: search,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (showToggle)
                                  Positioned.fromRect(
                                    rect: _hamburgerRect(canPop),
                                    child: Focus(
                                      canRequestFocus: false,
                                      onKeyEvent: (_, event) =>
                                          _escape.accepts(
                                                event,
                                                HardwareKeyboard.instance,
                                              ) &&
                                              paneActions.dismiss()
                                          ? KeyEventResult.handled
                                          : KeyEventResult.ignored,
                                      // 与窗格内的切换按钮相同的访问键 Alt+Z。
                                      child: Builder(
                                        builder: (context) {
                                          final button = captionElement(
                                            f.IconButton(
                                              style: _captionButtonStyle(
                                                fluent.resources,
                                              ),
                                              onPressed: togglePane,
                                              icon: Icon(
                                                f
                                                    .WindowsIcons
                                                    .global_nav_button,
                                                size: 16,
                                                semanticLabel:
                                                    context.l10n.navigationMenu,
                                              ),
                                            ),
                                          );
                                          return togglePane == null
                                              ? button
                                              : KeyTipScope.wrap(
                                                  context,
                                                  'Z',
                                                  togglePane,
                                                  button,
                                                );
                                        },
                                      ),
                                    ),
                                  ),
                                if (searchLayout?.compact != true)
                                  Positioned.fill(
                                    left: titleLeft,
                                    right: searchLayout == null
                                        ? WindowButtons.width
                                        : width - searchLayout.left + 16,
                                    child: ValueListenableBuilder(
                                      valueListenable: _caption,
                                      builder: (context, caption, _) {
                                        final showDetail =
                                            width >= windowDetailMinWidth &&
                                            caption?.onDetail != null;
                                        final showSettings =
                                            caption?.onSettings != null;
                                        final title = Text(
                                          caption?.title ?? 'Tsumugi',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: fluent.typography.caption
                                              ?.copyWith(
                                                color: _windowFocused
                                                    ? fluent
                                                          .resources
                                                          .textFillColorPrimary
                                                    : fluent
                                                          .resources
                                                          .textFillColorTertiary,
                                              ),
                                        );
                                        return Row(
                                          spacing: 16,
                                          children: [
                                            Expanded(
                                              child: LayoutBuilder(
                                                builder: (context, constraints) =>
                                                    constraints.maxWidth < 48
                                                    ? title
                                                    : Row(
                                                        spacing: 16,
                                                        children: [
                                                          captionElement(
                                                            f.FluentTheme(
                                                              data: fluent,
                                                              child: Opacity(
                                                                opacity:
                                                                    _windowFocused
                                                                    ? 1
                                                                    : .5,
                                                                child:
                                                                    const FluentAppMark(
                                                                      compact:
                                                                          true,
                                                                    ),
                                                              ),
                                                            ),
                                                          ),
                                                          Expanded(
                                                            child: title,
                                                          ),
                                                        ],
                                                      ),
                                              ),
                                            ),
                                            if (showDetail || showSettings)
                                              ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  maxWidth:
                                                      (width -
                                                              titleLeft -
                                                              WindowButtons
                                                                  .width -
                                                              16)
                                                          .clamp(
                                                            0.0,
                                                            double.infinity,
                                                          ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  spacing: 8,
                                                  children: [
                                                    if (showDetail)
                                                      if (caption?.onDetail
                                                          case final action?)
                                                        Flexible(
                                                          child: captionElement(
                                                            WindowCaptionButton(
                                                              key:
                                                                  _detailButton,
                                                              label: context
                                                                  .l10n
                                                                  .details,
                                                              onPressed: action,
                                                            ),
                                                          ),
                                                        ),
                                                    if (caption?.onSettings
                                                        case final action?)
                                                      Flexible(
                                                        flex: 2,
                                                        child: captionElement(
                                                          WindowReadingSettingsButton(
                                                            key:
                                                                _settingsButton,
                                                            onPressed: action,
                                                            selected: caption!
                                                                .settingsSelected,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                // 页面路由会让读屏忽略排在它前面的内容；自成一个节点，标题栏才读得到。
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: Theme(
                    data: theme.copyWith(
                      scaffoldBackgroundColor: Colors.transparent,
                      appBarTheme: theme.appBarTheme.copyWith(
                        backgroundColor: Colors.transparent,
                      ),
                    ),
                    child: widget.child,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WindowReadingSettingsButton extends StatelessWidget {
  const WindowReadingSettingsButton({
    super.key,
    required this.onPressed,
    required this.selected,
    this.foreground,
  });

  final VoidCallback onPressed;
  final bool selected;
  final Color? foreground;

  @override
  Widget build(BuildContext context) => WindowCaptionButton(
    label: context.l10n.readingSettingsAa,
    onPressed: onPressed,
    selected: selected,
    foreground: foreground,
  );
}

Color _windowBase(bool dark) =>
    dark ? const Color(0xff202020) : const Color(0xfff3f3f3);

class WindowLayer extends StatelessWidget {
  const WindowLayer({super.key, required this.child, this.showSurface = true});
  final Widget child;
  final bool showSurface;

  @override
  Widget build(BuildContext context) {
    final scope = WindowCaptionScope.maybeOf(context);
    if (scope == null &&
        AppPlatformStyle.of(context) != AppPlatformStyle.fluent) {
      return child;
    }
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final resources = fluent ? f.FluentTheme.maybeOf(context)?.resources : null;
    if (resources != null) {
      final minimal = fluentPaneMode(context) == f.PaneDisplayMode.minimal;
      final fill = resources.layerFillColorDefault;
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: _FluentLayerBorder(
          showSurface ? resources.cardStrokeColorDefault : Colors.transparent,
          minimal,
        ),
        child: Material(
          clipBehavior: Clip.antiAlias,
          color: !showSurface
              ? Colors.transparent
              : scope?.mica == true
              ? fill
              : Color.alphaBlend(fill, resources.solidBackgroundFillColorBase),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(minimal ? 0 : 8),
          ),
          child: scope != null
              ? child
              : Theme(
                  data: theme.copyWith(
                    scaffoldBackgroundColor: Colors.transparent,
                    appBarTheme: theme.appBarTheme.copyWith(
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                  child: child,
                ),
        ),
      );
    }
    final fill =
        resources?.layerFillColorDefault ??
        (dark ? const Color(0x4d3a3a3a) : const Color(0x80ffffff));
    return Material(
      clipBehavior: Clip.antiAlias,
      color: contrast
          ? Theme.of(context).colorScheme.surface
          : scope?.mica == true
          ? fill
          : Color.alphaBlend(
              fill,
              resources?.solidBackgroundFillColorBase ?? _windowBase(dark),
            ),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
        side: BorderSide(
          color: contrast
              ? Theme.of(context).colorScheme.onSurface
              : dark
              ? const Color(0x19000000)
              : const Color(0x0f000000),
        ),
      ),
      child: scope != null
          ? child
          : Theme(
              data: theme.copyWith(
                scaffoldBackgroundColor: Colors.transparent,
                appBarTheme: theme.appBarTheme.copyWith(
                  backgroundColor: Colors.transparent,
                ),
              ),
              child: child,
            ),
    );
  }
}

class _FluentLayerBorder extends Decoration {
  const _FluentLayerBorder(this.color, this.minimal);

  final Color color;
  final bool minimal;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _FluentLayerBorderPainter(color, minimal);
}

class _FluentLayerBorderPainter extends BoxPainter {
  _FluentLayerBorderPainter(this.color, this.minimal);

  final Color color;
  final bool minimal;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    final edge = Path()
      ..moveTo(offset.dx + size.width, offset.dy + .5)
      ..lineTo(offset.dx + (minimal ? 0 : 8), offset.dy + .5);
    if (!minimal) {
      edge
        ..arcToPoint(
          offset + const Offset(.5, 8),
          radius: const Radius.circular(7.5),
          clockwise: false,
        )
        ..lineTo(offset.dx + .5, offset.dy + size.height);
    }
    canvas.drawPath(
      edge,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }
}
