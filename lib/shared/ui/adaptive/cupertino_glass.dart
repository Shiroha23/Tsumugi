part of 'adaptive.dart';

/// 浮在内容上的导航控件的底板（ios.md §3.3）：iOS 26 起是系统的液态玻璃，
/// 更早的系统是半透明底加背景模糊。内容由 Flutter 画。
class CupertinoGlassSurface extends StatelessWidget {
  const CupertinoGlassSurface({
    super.key,
    required this.radius,
    this.tint,
    this.capsule = false,
    this.brightness,
    this.clear = false,
    this.hideOnModal = false,
    required this.child,
  });

  final double radius;

  /// 玻璃的颜色，只有系统的液态玻璃支持。
  final Color? tint;

  /// 两端是整个半圆；[radius] 仍要给出高的一半，供旧系统使用。
  final bool capsule;

  /// 固定浅色或深色外观，缺省随应用；只有系统的液态玻璃支持。
  final Brightness? brightness;

  /// 更透明的 clear，只用于视频画面上的控件（ios.md §1.2）。
  final bool clear;

  /// 弹出层打开时连同内容一起收起；上面放系统按钮时用，与按钮同时收起。
  final bool hideOnModal;
  final Widget child;

  @visibleForTesting
  static const fill = c.CupertinoDynamicColor.withBrightnessAndContrast(
    color: Color(0xD1FAFAFC),
    darkColor: Color(0xD12C2C2E),
    highContrastColor: Color(0xFFFAFAFC),
    darkHighContrastColor: Color(0xFF2C2C2E),
  );

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    if (AppNativeControls.of(context)) {
      return n.LiquidGlassContainer(
        config: n.LiquidGlassConfig(
          effect: clear ? n.CNGlassEffect.clear : n.CNGlassEffect.regular,
          shape: capsule
              ? n.CNGlassEffectShape.capsule
              : n.CNGlassEffectShape.rect,
          cornerRadius: radius,
          tint: tint,
          appearance: switch (brightness) {
            Brightness.dark => n.CNGlassAppearance.dark,
            Brightness.light => n.CNGlassAppearance.light,
            null => n.CNGlassAppearance.adaptive,
          },
        ),
        // 缺省时弹出层打开也留着底板，否则侧边栏只剩文字。
        autoHideOnModal: hideOnModal,
        child: ClipRRect(borderRadius: borderRadius, child: child),
      );
    }
    return CustomPaint(
      painter: _GlassShadow(borderRadius),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: ColoredBox(color: fill.resolveFrom(context), child: child),
        ),
      ),
    );
  }
}

/// 0 6 24、黑 14% 的阴影，只画在底板外面：底板半透明，里面会透出来。
/// `BlurStyle.outer` 挖掉的是偏移后的形状，会在底板下边留一条空隙，所以自己裁。
class _GlassShadow extends CustomPainter {
  const _GlassShadow(this.radius);

  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = radius.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(60))
          ..addRRect(shape),
      )
      ..drawRRect(
        shape.shift(const Offset(0, 6)),
        const BoxShadow(color: Color(0x24000000), blurRadius: 24).toPaint(),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_GlassShadow oldDelegate) => radius != oldDelegate.radius;
}

/// iPad 导航栏右侧的搜索入口：高 44 的胶囊（ios.md §3.3）。
class CupertinoBarSearchEntry extends StatelessWidget {
  const CupertinoBarSearchEntry({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  static const width = 190.0;

  @override
  Widget build(BuildContext context) {
    final color = AppleColors.secondaryLabel.resolveFrom(context);
    return SizedBox(
      width: width,
      height: 44,
      child: CupertinoGlassSurface(
        radius: 22,
        child: c.CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          onPressed: onTap,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Row(
              spacing: 8,
              children: [
                AppIcon(Icons.search_rounded, size: 20, color: color),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: systemWeight(context, FontWeight.w500),
                      letterSpacing: appleTracking(context, 17),
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
