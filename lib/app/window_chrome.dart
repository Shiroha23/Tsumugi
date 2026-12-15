import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/sources/import_source_dialog.dart';
import '../shared/ui/platform_style.dart';

abstract final class WindowChrome {
  static const _channel = OptionalMethodChannel('tsumugi/window');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static void listenForDrops(Future<void> Function(String)? open) {
    if (open == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    Future<void> queue = Future.value();
    _channel.setMethodCallHandler((call) async {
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

class _WindowFrameState extends State<WindowFrame> {
  static const height = 32.0;
  static const back = Rect.fromLTWH(8, 0, 40, 32);
  static const _systemButtonsWidth = 138.0;
  static const _settingsWidth = 92.0;
  final _caption = WindowCaptionController();
  double _windowWidth = 0;
  List<Rect> _captionRects = const [];
  String? backdrop;
  bool captionRegistered = false;
  bool canPop = false;
  bool? dark;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    _prepare().whenComplete(binding.allowFirstFrame);
    widget.router.routerDelegate.addListener(_syncBack);
    _caption.addListener(_syncBack);
    WindowChrome.listenForDrops((path) async {
      if (!mounted) return;
      final overlay =
          widget.router.routerDelegate.navigatorKey.currentState?.overlay;
      if (overlay != null) {
        await showImportSourceDialog(overlay.context, droppedPath: path);
      }
    });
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

  void _syncBack() {
    // go_router 更新配置后，等分支 Navigator 完成布局再查询返回栈。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !captionRegistered || backdrop == null) return;
      final path = widget.router.state.uri.path;
      final enabled =
          widget.router.canPop() &&
          !const {
            '/me/appearance',
            '/me/video',
            '/me/sync',
            '/me/about',
          }.contains(path);
      if (enabled != canPop) setState(() => canPop = enabled);
      final rects = [
        if (enabled) back,
        if (_caption.value?.onSettings != null &&
            _windowWidth > _systemButtonsWidth + _settingsWidth)
          Rect.fromLTWH(
            _windowWidth - _systemButtonsWidth - _settingsWidth,
            0,
            _settingsWidth,
            height,
          ),
      ];
      if (listEquals(_captionRects, rects)) return;
      _captionRects = rects;
      WindowChrome.setCaption(height, rects);
    });
  }

  @override
  void dispose() {
    WindowChrome.listenForDrops(null);
    widget.router.routerDelegate.removeListener(_syncBack);
    _caption.dispose();
    if (captionRegistered) WindowChrome.setCaption(0, const []);
    super.dispose();
  }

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
    final base = highContrast ? theme.colorScheme.surface : _windowBase(isDark);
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
      mica: showMica,
      child: ColoredBox(
        color: Colors.transparent,
        child: Column(
          children: [
            SizedBox(
              height: height,
              child: Material(
                type: MaterialType.transparency,
                child: Stack(
                  children: [
                    if (canPop)
                      Positioned.fromRect(
                        rect: back,
                        child: f.IconButton(
                          onPressed: widget.router.routerDelegate.popRoute,
                          icon: const Icon(
                            f.FluentIcons.back,
                            size: 16,
                            semanticLabel: '返回',
                          ),
                        ),
                      ),
                    Positioned.fill(
                      left: canPop ? 56 : 16,
                      right: _systemButtonsWidth,
                      child: ValueListenableBuilder(
                        valueListenable: _caption,
                        builder: (context, caption, _) => Row(
                          children: [
                            Expanded(
                              child: Text(
                                caption?.title ?? 'Tsumugi',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            if (caption?.onSettings case final action?)
                              SizedBox(
                                width: _settingsWidth,
                                child: f.Button(
                                  onPressed: action,
                                  child: const Text(
                                    'Aa 阅读设置',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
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
          ],
        ),
      ),
    );
  }
}

/// Supplies caption content while the surrounding route is visible.
class WindowCaptionContent extends StatefulWidget {
  const WindowCaptionContent({
    super.key,
    required this.title,
    this.onSettings,
    required this.child,
  });

  final String title;
  final VoidCallback? onSettings;
  final Widget child;

  @override
  State<WindowCaptionContent> createState() => _WindowCaptionContentState();
}

class _WindowCaptionContentState extends State<WindowCaptionContent> {
  final _owner = Object();
  WindowCaptionController? _caption;
  VoidCallback? _settingsAction;

  @override
  void dispose() {
    final caption = _caption;
    final owner = _owner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (caption?.attached == true && caption?.value?.owner == owner) {
        caption!.value = null;
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = WindowCaptionScope.maybeOf(context)?.caption;
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (caption != null) {
      _caption = caption;
      final settings = widget.onSettings == null
          ? null
          : _settingsAction ??= () => widget.onSettings?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !caption.attached) return;
        if (current) {
          caption.value = (
            owner: _owner,
            title: widget.title,
            onSettings: settings,
          );
        } else if (caption.value?.owner == _owner) {
          caption.value = null;
        }
      });
    }
    return widget.child;
  }
}

Color _windowBase(bool dark) =>
    dark ? const Color(0xff202020) : const Color(0xfff3f3f3);

class WindowLayer extends StatelessWidget {
  const WindowLayer({super.key, required this.child});
  final Widget child;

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
