import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 由 Windows 外壳注入访问键装饰，其他宿主直接显示原控件。
class KeyTipScope extends InheritedWidget {
  const KeyTipScope({super.key, required this.decorate, required super.child});
  final Widget Function(String, VoidCallback, Widget) decorate;
  static Widget wrap(
    BuildContext context,
    String letter,
    VoidCallback? action,
    Widget child,
  ) {
    if (action == null) return child;
    return context.dependOnInheritedWidgetOfExactType<KeyTipScope>()?.decorate(
          letter,
          action,
          child,
        ) ??
        child;
  }

  @override
  bool updateShouldNotify(KeyTipScope oldWidget) =>
      decorate != oldWidget.decorate;
}

/// 自定义命令（如带角标的按钮）在构建实际按钮时才能取得回调。
class CommandKey extends InheritedWidget {
  const CommandKey({super.key, required this.letter, required super.child});
  final String letter;
  static Widget wrap(BuildContext context, VoidCallback? action, Widget child) {
    final key = context.dependOnInheritedWidgetOfExactType<CommandKey>();
    return key == null
        ? child
        : KeyTipScope.wrap(context, key.letter, action, child);
  }

  @override
  bool updateShouldNotify(CommandKey oldWidget) => letter != oldWidget.letter;
}

/// 由主题平台决定，测试可在子树中覆盖。
enum AppPlatformStyle {
  material,
  fluent,
  cupertino;

  static AppPlatformStyle of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppPlatformStyleScope>();
    return scope?.style ?? forPlatform(Theme.of(context).platform);
  }

  static AppPlatformStyle forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.windows => fluent,
        TargetPlatform.iOS => cupertino,
        _ => material,
      };
}

class WindowCaptionScope extends InheritedWidget {
  const WindowCaptionScope({
    super.key,
    required this.hasBack,
    this.mica = false,
    this.caption,
    this.paneToggle,
    this.search,
    required super.child,
  });
  final bool hasBack;
  final bool mica;
  final WindowCaptionController? caption;
  final WindowPaneToggleController? paneToggle;
  final WindowSearchController? search;
  static WindowCaptionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WindowCaptionScope>();
  @override
  bool updateShouldNotify(WindowCaptionScope oldWidget) =>
      mica != oldWidget.mica ||
      hasBack != oldWidget.hasBack ||
      caption != oldWidget.caption;
}

/// [enabled] 为假时（对话框打开）按钮仍显示，但停用。
typedef WindowPaneActions = ({
  VoidCallback toggle,
  bool Function() dismiss,
  bool enabled,
});

class WindowPaneToggleController extends ValueNotifier<WindowPaneActions?> {
  WindowPaneToggleController() : super(null);

  bool get attached => hasListeners;
}

/// 标题栏里的全局搜索框；输入内容与焦点由导航窗格持有。
typedef WindowSearchData = ({
  TextEditingController controller,
  FocusNode focusNode,
  ValueChanged<String> onSubmitted,
  VoidCallback onEscape,
  bool enabled,
});

class WindowSearchController extends ValueNotifier<WindowSearchData?> {
  WindowSearchController() : super(null);

  bool get attached => hasListeners;
}

class WindowCaptionController extends ValueNotifier<WindowCaptionData?> {
  WindowCaptionController() : super(null);

  bool get attached => hasListeners;
}

typedef WindowCaptionData = ({
  Object owner,
  String title,
  VoidCallback? onDetail,
  VoidCallback? onSettings,
  bool settingsSelected,
});

class AppPlatformStyleScope extends InheritedWidget {
  const AppPlatformStyleScope({
    super.key,
    required this.style,
    required super.child,
  });
  final AppPlatformStyle style;

  @override
  bool updateShouldNotify(AppPlatformStyleScope oldWidget) =>
      style != oldWidget.style;
}

/// Supplies caption content while the surrounding route is visible.
class WindowCaptionContent extends StatefulWidget {
  const WindowCaptionContent({
    super.key,
    required this.title,
    this.onDetail,
    this.onSettings,
    this.settingsSelected = false,
    required this.child,
  });

  final String title;
  final VoidCallback? onDetail;
  final VoidCallback? onSettings;
  final bool settingsSelected;
  final Widget child;

  @override
  State<WindowCaptionContent> createState() => _WindowCaptionContentState();
}

class _WindowCaptionContentState extends State<WindowCaptionContent> {
  final _owner = Object();
  WindowCaptionController? _caption;
  ModalRoute<dynamic>? _route;
  Listenable? _routerDelegate;
  bool _syncPending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final caption = WindowCaptionScope.maybeOf(context)?.caption;
    if (caption != _caption) {
      _clearAfterFrame(_caption);
      _caption = caption;
    }
    _route = ModalRoute.of(context);
    final delegate = caption == null
        ? null
        : GoRouter.maybeOf(context)?.routerDelegate;
    if (delegate != _routerDelegate) {
      _routerDelegate?.removeListener(_scheduleSync);
      _routerDelegate = delegate;
      delegate?.addListener(_scheduleSync);
    }
  }

  @override
  void dispose() {
    _routerDelegate?.removeListener(_scheduleSync);
    _clearAfterFrame(_caption);
    super.dispose();
  }

  void _clearAfterFrame(WindowCaptionController? caption) {
    if (caption == null) return;
    final owner = _owner;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (caption.attached && caption.value?.owner == owner) {
        caption.value = null;
      }
    });
  }

  TransitionRoute<dynamic>? _topOverlay(ModalRoute<dynamic> route) {
    final navigator = route.navigator;
    if (navigator == null) return null;
    final page = route.settings;
    // A declarative page can be covered by a new page and its overlay together.
    if (page is Page && navigator.widget.pages.lastOrNull != page) return null;

    TransitionRoute<dynamic>? overlay;
    // Returning true immediately inspects the top entry without popping it.
    navigator.popUntil((top) {
      if (top is TransitionRoute<dynamic> &&
          top.settings is! Page &&
          (top is PopupRoute || !top.opaque)) {
        overlay = top;
      }
      return true;
    });
    return overlay;
  }

  void _scheduleSync() {
    if (_caption == null || _syncPending) return;
    _syncPending = true;
    // A menu can be replaced by a page while isCurrent stays false. Read the
    // actual stack after the router has updated the Navigator's pages.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPending = false;
      if (!mounted) return;
      final caption = _caption;
      if (caption == null || !caption.attached) return;
      if (_route case final route? when !route.isCurrent) {
        if (caption.value?.owner == _owner &&
            (!route.isActive || _topOverlay(route) == null)) {
          caption.value = null;
        }
        return;
      }
      caption.value = (
        owner: _owner,
        title: widget.title,
        onDetail: widget.onDetail == null ? null : _detailAction,
        onSettings: widget.onSettings == null ? null : _settingsAction,
        settingsSelected: widget.settingsSelected,
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _runAction(VoidCallback? action) {
    if (!mounted || _caption?.value?.owner != _owner) return;
    if (_route case final route? when !route.isCurrent) {
      final overlay = _topOverlay(route);
      // Fluent flyouts implement their light-dismiss barrier inside the page.
      if (overlay != null &&
          (overlay is! PopupRoute || overlay.barrierDismissible)) {
        overlay.navigator?.maybePop();
      }
      return;
    }
    action?.call();
  }

  void _detailAction() => _runAction(widget.onDetail);

  void _settingsAction() => _runAction(widget.onSettings);

  @override
  Widget build(BuildContext context) {
    _scheduleSync();
    return widget.child;
  }
}

const windowDetailMinWidth = 400.0;

class WindowCaptionButton extends StatelessWidget {
  const WindowCaptionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.selected,
    this.foreground,
  });

  final String label;
  final VoidCallback onPressed;
  final bool? selected;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final colors = f.FluentTheme.of(context).resources;
    return Semantics(
      selected: selected,
      child: SizedBox(
        height: 32,
        child: f.HyperlinkButton(
          onPressed: onPressed,
          style: f.ButtonStyle(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 10),
            ),
            foregroundColor: WidgetStatePropertyAll(
              foreground ?? colors.textFillColorPrimary,
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isPressed
                  ? colors.subtleFillColorTertiary
                  : selected == true || states.isHovered
                  ? colors.subtleFillColorSecondary
                  : Colors.transparent,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
      ),
    );
  }
}

/// 没有 [BuildContext] 的地方（路由表、搜索的默认类型）使用的平台风格；测试可覆盖。
final routerPlatformStyleProvider = Provider<AppPlatformStyle>(
  (ref) => AppPlatformStyle.forPlatform(defaultTargetPlatform),
);
