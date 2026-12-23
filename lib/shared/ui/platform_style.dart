import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;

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
    required super.child,
  });
  final bool hasBack;
  final bool mica;
  final WindowCaptionController? caption;
  final WindowPaneToggleController? paneToggle;
  static WindowCaptionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WindowCaptionScope>();
  @override
  bool updateShouldNotify(WindowCaptionScope oldWidget) =>
      mica != oldWidget.mica || hasBack != oldWidget.hasBack;
}

typedef WindowPaneActions = ({VoidCallback toggle, bool Function() dismiss});

class WindowPaneToggleController extends ValueNotifier<WindowPaneActions?> {
  WindowPaneToggleController() : super(null);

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
  VoidCallback? _detailAction;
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
      final detail = widget.onDetail == null
          ? null
          : _detailAction ??= () => widget.onDetail?.call();
      final settings = widget.onSettings == null
          ? null
          : _settingsAction ??= () => widget.onSettings?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !caption.attached) return;
        if (current) {
          caption.value = (
            owner: _owner,
            title: widget.title,
            onDetail: detail,
            onSettings: settings,
            settingsSelected: widget.settingsSelected,
          );
        } else if (caption.value?.owner == _owner) {
          caption.value = null;
        }
      });
    }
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
