import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoTheme;
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/bold_text.dart';
import '../../shared/ui/cupertino_motion.dart';
import '../../l10n/l10n.dart';

// iOS 阅读器与播放器共用的浮动控件和表单（docs/design/ios.md §5.20–§5.22）。

/// 浮动控件的外观。底色与模糊只用于 iOS 26 以前；iOS 26 起是系统的液态玻璃，
/// 见 [CupertinoGlass.native]。
enum CupertinoGlassStyle {
  /// 深色的漫画阅读、「深色」背景的小说阅读、全屏播放时顶部的按钮。
  dark(Color(0xB828282C), 16, Colors.white),

  /// 浅色的漫画阅读、浅色背景的小说阅读。
  light(Color(0xD9FFFFFF), 16, Colors.black),

  /// 画面上的其他播放控件。
  video(Color(0x8C3C3C43), 10, Colors.white);

  const CupertinoGlassStyle(this.color, this.blur, this.foreground);

  final Color color;
  final double blur;
  final Color foreground;
}

/// 控件的显示与隐藏（§7）：只改变透明度；隐藏时不接收触摸，读屏也读不到，
/// 完全淡出后从树上移除，[keepAlive] 时留着但不画。
///
/// 透明度由 [CupertinoGlass] 与 [CupertinoControlsOpacity] 各自取用，不在外面套一层
/// Opacity：那样背景模糊取不到后面的画面，要到动画结束才突然出现。
class CupertinoControlsFade extends StatelessWidget {
  const CupertinoControlsFade({
    super.key,
    required this.visible,
    this.keepAlive = false,
    required this.child,
  });

  final bool visible;

  /// 里面有原生视图时用：每次显示都重新创建的话，玻璃会比图标晚出现。
  final bool keepAlive;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: ExcludeFocus(
      excluding: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: visible ? 1 : 0),
          duration: CupertinoMotion.settle,
          curve: CupertinoMotion.curve,
          builder: (context, value, child) {
            final hidden = value <= 0 && !visible;
            if (hidden && !keepAlive) return const SizedBox.shrink();
            final content = _ControlsOpacity(
              opacity: value.clamp(0, 1),
              child: child!,
            );
            if (!keepAlive) return content;
            return Offstage(
              offstage: hidden,
              child: TickerMode(enabled: !hidden, child: content),
            );
          },
          child: child,
        ),
      ),
    ),
  );
}

class _ControlsOpacity extends InheritedWidget {
  const _ControlsOpacity({required this.opacity, required super.child});

  final double opacity;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControlsOpacity>()?.opacity ??
      1;

  @override
  bool updateShouldNotify(_ControlsOpacity old) => old.opacity != opacity;
}

/// [CupertinoControlsFade] 里没有玻璃底色的部分。
class CupertinoControlsOpacity extends StatelessWidget {
  const CupertinoControlsOpacity({super.key, required this.child});

  static double of(BuildContext context) => _ControlsOpacity.of(context);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: _ControlsOpacity.of(context), child: child);
}

/// 只在玻璃后面压暗，边缘向外渐隐：手势的提示出现时画面不整个变暗，
/// 否则调亮度时看不出实际的亮度。
class CupertinoGlassDim extends CustomPainter {
  const CupertinoGlassDim(this.opacity);

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).inflate(8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..color = CupertinoGlass.dim.withValues(
          alpha: CupertinoGlass.dim.a * opacity,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  @override
  bool shouldRepaint(CupertinoGlassDim old) => old.opacity != opacity;
}

/// 胶囊或圆形的玻璃底。
class CupertinoGlass extends StatelessWidget {
  const CupertinoGlass({
    super.key,
    required this.style,
    this.native = true,
    this.clear = false,
    this.child,
  });

  final CupertinoGlassStyle style;

  /// iOS 26 起用系统的液态玻璃，深浅固定为 [style] 的，不随应用；更早的系统不变。
  final bool native;

  /// 视频画面上的控件用更透明的 clear，与 [dim] 一起用（§1.2）；只影响系统的玻璃。
  final bool clear;

  /// 系统的玻璃浮在视频上时，后面叠的暗层（HIG「Materials」；§5.20「材质」）。
  static const dim = Color(0x59000000);

  /// 平时不着色，「增强对比度」开启时不透明。
  Color? _tint(bool highContrast) => !highContrast
      ? null
      : style == CupertinoGlassStyle.light
      ? Colors.white
      : const Color(0xFF28282C);

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final opacity = _ControlsOpacity.of(context);
    final alpha = MediaQuery.highContrastOf(context) ? 1.0 : style.color.a;
    if (native && AppNativeControls.of(context)) {
      return _foreground(
        // 玻璃是原生视图，与图标一起改变透明度。
        Opacity(
          opacity: opacity,
          child: CupertinoGlassSurface(
            radius: 22,
            capsule: true,
            clear: clear,
            brightness: style == CupertinoGlassStyle.light
                ? Brightness.light
                : Brightness.dark,
            tint: _tint(MediaQuery.highContrastOf(context)),
            child: child ?? const SizedBox.expand(),
          ),
        ),
      );
    }
    const shape = StadiumBorder();
    Widget result = ClipPath(
      clipper: const ShapeBorderClipper(shape: shape),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: style.blur * opacity,
          sigmaY: style.blur * opacity,
        ),
        child: ColoredBox(
          color: style.color.withValues(alpha: alpha * opacity),
          child: child == null ? null : Opacity(opacity: opacity, child: child),
        ),
      ),
    );
    if (style == CupertinoGlassStyle.light) {
      result = DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape,
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .1 * opacity),
              offset: const Offset(0, 2),
              blurRadius: 10,
              // 底色半透明，阴影不能透到里面。
              blurStyle: BlurStyle.outer,
            ),
          ],
        ),
        child: result,
      );
    }
    return _foreground(result);
  }

  Widget _foreground(Widget child) => IconTheme.merge(
    data: IconThemeData(color: style.foreground),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: style.foreground, letterSpacing: 0),
      child: child,
    ),
  );
}

/// 同一个玻璃胶囊里相邻的图标：两个宽 104，图标中心隔 56，与导航栏相同（ios.md §3.2）。
class CupertinoControlIconGroup extends StatelessWidget {
  const CupertinoControlIconGroup({super.key, required this.children});

  final List<Widget> children;

  /// [count] 个图标的胶囊宽度。
  static double width(int count) => count == 1 ? 44 : 48 + 56.0 * (count - 1);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: children.length > 1 ? 2 : 0),
    child: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: children),
  );
}

/// 浮动控件里的图标，触控区 44 见方。
class CupertinoControlIcon extends StatelessWidget {
  const CupertinoControlIcon({
    super.key,
    required this.label,
    required this.icon,
    this.iconSize = 22,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final double iconSize;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => CupertinoControlButton(
    label: label,
    onPressed: onPressed,
    child: SizedBox.square(dimension: 44, child: AppIcon(icon, size: iconSize)),
  );
}

/// 浮动控件里任意外观的按钮；按下与停用时变淡。
class CupertinoControlButton extends StatelessWidget {
  const CupertinoControlButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(44),
      pressedOpacity: 0.35,
      onPressed: onPressed,
      child: Semantics(
        label: label,
        enabled: onPressed != null,
        excludeSemantics: true,
        child: Opacity(
          opacity: onPressed == null ? 0.35 : 1,
          // CupertinoButton 会把图标与文字换成主题色。
          child: IconTheme.merge(
            data: IconThemeData(color: color),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: color),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 从按钮处弹出的菜单，固定深色，不随应用的外观（§5.20）。
class CupertinoDarkMenuButton extends StatelessWidget {
  const CupertinoDarkMenuButton({
    super.key,
    required this.label,
    required this.items,
    this.onOpenChanged,
    required this.builder,
  });

  final String label;
  final List<AppMenuItem<VoidCallback>> items;
  final ValueChanged<bool>? onOpenChanged;
  final Widget Function(VoidCallback? open) builder;

  @override
  Widget build(BuildContext context) {
    final dark = appThemeOf(context, Brightness.dark);
    // 主题会带上自己的图标颜色；按钮仍用控件条的白色。
    final icons = IconTheme.of(context);
    return Theme(
      data: dark,
      // 外面已有 CupertinoTheme 时，Theme 不会改它的明暗。
      child: CupertinoTheme(
        data: MaterialBasedCupertinoThemeData(materialTheme: dark),
        child: AppMenuButton<VoidCallback>(
          tooltip: label,
          items: items,
          onSelected: (choose) => choose(),
          onOpenChanged: onOpenChanged,
          triggerBuilder: (open) =>
              IconTheme(data: icons, child: builder(open)),
        ),
      ),
    );
  }
}

/// 底部表单（§4.7）：顶部一行标题与关闭，下面是分组列表。
Future<T?> showCupertinoGroupedSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showAppSheet<T>(
  context: context,
  isScrollControlled: true,
  grouped: true,
  builder: builder,
);

/// 表单顶部：居中的标题，左侧关闭（HIG「Sheets」：取消与关闭在前），右侧可放一个按钮。
class CupertinoSheetHeader extends StatelessWidget {
  const CupertinoSheetHeader({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
  });

  final String title;

  /// 代替关闭按钮，用于返回上一级。
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SizedBox(
        height: 44,
        child: NavigationToolbar(
          leading:
              leading ??
              CupertinoSheetButton(
                label: context.l10n.close,
                icon: Icons.close_rounded,
                onPressed: () => Navigator.of(context).pop(),
              ),
          middle: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                height: 22 / 17,
                letterSpacing: 0,
                fontWeight: systemWeight(context, FontWeight.w600),
              ),
            ),
          ),
          trailing: trailing,
        ),
      ),
    ),
  );
}

/// 表单顶部的按钮：圆形图标，或不带 [icon] 时为文字胶囊。高 44。
class CupertinoSheetButton extends StatelessWidget {
  const CupertinoSheetButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: IconThemeData(color: Theme.of(context).colorScheme.onSurface),
    child: CupertinoSheetButtonSurface(
      child: CupertinoControlButton(
        label: label,
        onPressed: onPressed,
        child: switch (icon) {
          final icon? => SizedBox.square(
            dimension: 44,
            child: AppIcon(icon, size: 20),
          ),
          null => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(label, style: const TextStyle(fontSize: 15)),
          ),
        },
      ),
    ),
  );
}

/// 表单里可滚动的内容，左右边距 16，下方留出安全区。
class CupertinoSheetBody extends StatelessWidget {
  const CupertinoSheetBody({
    super.key,
    required this.title,
    this.leading,
    this.trailing,
    required this.children,
  });

  final String title;
  final Widget? leading;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CupertinoSheetHeader(title: title, leading: leading, trailing: trailing),
      Flexible(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}
