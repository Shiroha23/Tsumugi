part of 'adaptive.dart';

// iOS 内容区里由 Flutter 绘制的小控件，规格见 docs/design/ios.md §4.1、§4.6。

enum CupertinoActionStyle {
  /// 高 50 的蓝底胶囊，每个视图最多一个。
  prominent,

  /// 高 34 的蓝底小胶囊：更新。
  filled,

  /// 高 34 的浅蓝底小胶囊：继续、安装、去验证。
  tinted,

  /// 蓝色文字：全部历史、重试。
  plain,
}

/// 文字按钮。触控区至少 44 高，比胶囊高出的部分算在控件尺寸里。
class CupertinoActionButton extends StatelessWidget {
  const CupertinoActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.style = CupertinoActionStyle.plain,
    this.alignment = Alignment.center,
    this.expand = false,
    this.icon,
    this.large = false,
    this.small = false,
  });

  final String label;

  /// 纯文字用 15 号：区块标题右侧的「全部」「倒序」。
  final bool small;

  /// 胶囊里文字前的图标，20。
  final IconData? icon;

  /// 着色胶囊用主按钮的高度 50 与字号 17。
  final bool large;

  /// 胶囊占满可用宽度。
  final bool expand;

  /// 文字比触控区窄时靠哪一侧。
  final AlignmentGeometry alignment;
  final VoidCallback? onPressed;
  final CupertinoActionStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final large = this.large || style == CupertinoActionStyle.prominent;
    final plain = style == CupertinoActionStyle.plain;
    final tinted = style == CupertinoActionStyle.tinted;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onPressed != null;
    final bottom = plain ? false : CupertinoBottomAction._of(context);
    final expand = this.expand || bottom;
    final big = large || (plain && !small);
    final color = !enabled
        ? c.CupertinoColors.tertiaryLabel.resolveFrom(context)
        : plain || tinted
        ? colors.accent
        : colors.onAccent;
    final text = Text(
      label,
      maxLines: cupertinoLargeText(context) ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: plain ? null : TextAlign.center,
      style: TextStyle(
        fontSize: big ? 17 : 15,
        height: big ? 22 / 17 : 20 / 15,
        letterSpacing: 0,
        fontWeight: systemWeight(
          context,
          plain
              ? FontWeight.w400
              : bottom
              ? FontWeight.w500
              : FontWeight.w600,
        ),
        color: color,
      ),
    );
    final content = icon == null
        ? text
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              AppIcon(icon!, size: 20, color: text.style!.color),
              Flexible(child: text),
            ],
          );
    return _CupertinoPressable(
      onPressed: onPressed,
      alignment: alignment,
      fade: false,
      child: plain
          ? text
          : Container(
              width: expand ? double.infinity : null,
              constraints: BoxConstraints(
                minHeight: bottom
                    ? 52
                    : large
                    ? 50
                    : 34,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: large ? 20 : 14,
                vertical: large ? 14 : 7,
              ),
              decoration: ShapeDecoration(
                color: !enabled
                    ? c.CupertinoColors.tertiarySystemFill.resolveFrom(context)
                    : tinted
                    ? colors.accent.withValues(alpha: dark ? .22 : .14)
                    : colors.accent,
                shape: const StadiumBorder(),
              ),
              child: expand
                  ? Center(widthFactor: 1, heightFactor: 1, child: content)
                  : content,
            ),
    );
  }
}

/// 空状态与出错页底部的主按钮（ios.md §4.6）：里面的主按钮高 52、占满宽度。
class CupertinoBottomAction extends InheritedWidget {
  const CupertinoBottomAction({super.key, required super.child});

  static bool _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CupertinoBottomAction>() !=
      null;

  @override
  bool updateShouldNotify(CupertinoBottomAction old) => false;
}

/// 着色圆钮：收藏、下载。主按钮旁边直径 50（§5.3），视频页 44（§5.20）。
class CupertinoRoundButton extends StatelessWidget {
  const CupertinoRoundButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.diameter = size,
    this.iconSize = 24,
  });

  static const size = 50.0;

  final double diameter;
  final double iconSize;

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.of(context).accent;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onPressed != null;
    return _CupertinoPressable(
      onPressed: onPressed,
      fade: false,
      child: Semantics(
        label: label,
        child: Container(
          width: diameter,
          height: diameter,
          decoration: ShapeDecoration(
            color: enabled
                ? accent.withValues(alpha: dark ? .22 : .14)
                : c.CupertinoColors.tertiarySystemFill.resolveFrom(context),
            shape: const CircleBorder(),
          ),
          child: AppIcon(
            icon,
            size: iconSize,
            color: enabled
                ? accent
                : c.CupertinoColors.tertiaryLabel.resolveFrom(context),
          ),
        ),
      ),
    );
  }
}

/// 行尾的图标按钮：图标在 30 见方内，触控区 44。
class CupertinoGlyphButton extends StatelessWidget {
  const CupertinoGlyphButton({
    super.key,
    required this.label,
    required IconData this.icon,
    required this.onPressed,
  });

  /// 停止下载：直径 30 的圆环，中间 8 的方块。
  const CupertinoGlyphButton.stop({
    super.key,
    required this.label,
    required this.onPressed,
  }) : icon = null;

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.of(context).accent;
    return _CupertinoPressable(
      onPressed: onPressed,
      child: Semantics(
        label: label,
        child: SizedBox.square(
          dimension: 30,
          child: icon == null
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 2),
                  ),
                  child: Center(
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                )
              : AppIcon(icon, size: 24, color: accent),
        ),
      ),
    );
  }
}

class _CupertinoPressable extends StatelessWidget {
  const _CupertinoPressable({
    required this.onPressed,
    this.alignment = Alignment.center,
    this.fade = true,
    required this.child,
  });

  /// 停用时整体变淡；自己画停用样子的控件传 false。
  final bool fade;

  final VoidCallback? onPressed;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => c.CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size.square(44),
    pressedOpacity: 0.35,
    alignment: alignment,
    onPressed: onPressed,
    child: onPressed == null && fade
        ? Opacity(opacity: 0.35, child: child)
        : child,
  );
}

/// 高 34 的胶囊标签（§4.4），上下各留 5，让触控区满 44。
/// [selected] 为 null 时是普通按钮，不是选项。
class _CupertinoChip extends StatelessWidget {
  const _CupertinoChip({
    required this.label,
    required this.onTap,
    this.avatar,
    this.selected,
    this.mutuallyExclusive = false,
  });

  final Widget label;
  final Widget? avatar;
  final bool? selected;
  final bool mutuallyExclusive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final on = selected ?? false;
    final color = on ? colors.onAccent : colors.text;
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: mutuallyExclusive ? true : null,
        child: _CupertinoPressable(
          onPressed: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 5),
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: ShapeDecoration(
              color: on ? colors.accent : colors.card,
              shape: const StadiumBorder(),
            ),
            child: IconTheme.merge(
              data: IconThemeData(size: 18, color: color),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 15,
                  height: 20 / 15,
                  letterSpacing: 0,
                  fontWeight: systemWeight(
                    context,
                    on ? FontWeight.w600 : FontWeight.w400,
                  ),
                  color: color,
                ),
                child: avatar == null
                    ? label
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          avatar!,
                          Flexible(child: label),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 行首 28 见方的彩色图标块，占 30 宽（照 iOS 27「设置」，ios.md §4.2）。
class CupertinoIconTile extends StatelessWidget {
  const CupertinoIconTile({super.key, required this.icon, required this.color});

  final IconData icon;

  /// `AppleColors` 或 `CupertinoColors` 里的颜色，按当前外观取值。
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 2),
    child: Container(
      width: 28,
      height: 28,
      decoration: ShapeDecoration(
        color: c.CupertinoDynamicColor.resolve(color, context),
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
      ),
      child: AppIcon(icon, size: 19, color: AppColors.of(context).onAccent),
    ),
  );
}

/// 区块标题：左侧标题，右侧可有「全部」一类的蓝色文字按钮。
class CupertinoSectionHeader extends StatelessWidget {
  const CupertinoSectionHeader({
    super.key,
    required this.title,
    this.large = false,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final String title;

  /// 「继续」用 22 号，其余区块 20 号。
  final bool large;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final type = AppTypography.of(context);
    final heading = Semantics(
      header: true,
      child: Text(title, style: large ? type.sectionTitle : type.groupTitle),
    );
    final stacked = cupertinoLargeText(context);
    final action = switch (actionLabel) {
      null => null,
      final label => CupertinoActionButton(
        key: actionKey,
        label: label,
        small: true,
        alignment: stacked
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        onPressed: onAction,
      ),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, ?action],
            )
          : Row(
              spacing: 12,
              children: [
                Expanded(child: heading),
                ?action,
              ],
            ),
    );
  }
}

/// 阅读器、播放器与阅读设置里的滑块：轨道与手柄的粗细、颜色各处不同（§5.20–§5.22）。
///
/// iOS 26 起是系统的 `UISlider`，轨道与手柄的尺寸由系统决定；更早的系统自己画。
/// 没有用 cupertino_ui 的 CupertinoSlider：它的轨道固定为 2、手柄固定为 28，
/// 也不能给读屏提供自定义的数值文字。
class CupertinoTrackSlider extends StatelessWidget {
  const CupertinoTrackSlider({
    super.key,
    required this.label,
    required this.value,
    this.min = 0,
    required this.max,
    this.divisions,
    this.trackHeight = 4,
    this.thumb = 24,
    this.color,
    this.trackColor,
    required this.format,
    required this.onChanged,
    this.onChangeEnd,
  });

  /// 读屏读的名称。
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final double trackHeight;

  /// 手柄直径；为 0 时没有手柄。
  final double thumb;

  /// 已走过的一段，缺省为系统蓝。
  final Color? color;
  final Color? trackColor;

  /// 读屏读的数值。
  final String Function(double) format;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final active = color ?? AppColors.of(context).accent;
    if (AppNativeControls.of(context)) return _native(context, active);
    final inactive =
        trackColor ?? c.CupertinoColors.systemFill.resolveFrom(context);
    return SizedBox(
      height: 44,
      child: Material(
        type: MaterialType.transparency,
        child: SliderTheme(
          data: SliderThemeData(
            trackHeight: trackHeight,
            activeTrackColor: active,
            inactiveTrackColor: inactive,
            disabledActiveTrackColor: active,
            disabledInactiveTrackColor: inactive,
            thumbColor: Colors.white,
            disabledThumbColor: Colors.white,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: thumb == 0
                ? SliderComponentShape.noThumb
                : _CupertinoSliderThumb(thumb),
            trackShape: const _CupertinoSliderTrack(),
            tickMarkShape: SliderTickMarkShape.noTickMark,
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(
            label: label,
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            semanticFormatterCallback: format,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ),
    );
  }

  Widget _native(BuildContext context, Color active) {
    final current = value.clamp(min, max).toDouble();
    final step = (max - min) / (divisions ?? 10);
    final change = onChanged;
    double moved(double delta) => (current + delta).clamp(min, max).toDouble();
    VoidCallback? adjust(double delta) => change == null
        ? null
        : () {
            final next = moved(delta);
            change(next);
            onChangeEnd?.call(next);
          };
    // 列表里的原生元素读屏摸不到，数值也要读成自己的文字（ios.md §8）。
    return Semantics(
      container: true,
      slider: true,
      enabled: change != null,
      label: label,
      value: format(current),
      increasedValue: format(moved(step)),
      decreasedValue: format(moved(-step)),
      onIncrease: adjust(step),
      onDecrease: adjust(-step),
      child: ExcludeSemantics(
        // 控件包的滑块总是从左往右，从右往左时整个左右翻转。
        child: Transform.flip(
          flipX: Directionality.of(context) == TextDirection.rtl,
          child: n.CNSlider(
            value: current,
            min: min,
            max: max,
            step: divisions == null ? null : step,
            enabled: change != null,
            color: active,
            trackBackgroundColor: trackColor,
            style: thumb == 0
                ? n.CNSliderStyle.thumbless
                : n.CNSliderStyle.standard,
            onChanged: (value) => change?.call(value),
            onChangeEnd: onChangeEnd,
          ),
        ),
      ),
    );
  }
}

class _CupertinoSliderThumb extends SliderComponentShape {
  const _CupertinoSliderThumb(this.size);

  final double size;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.square(size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(
      center + const Offset(0, 2),
      size / 2,
      Paint()
        ..color = const Color(0x40000000)
        // 画板的阴影模糊 6，Skia 的 sigma 取一半。
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(center, size / 2, Paint()..color = Colors.white);
  }
}

/// 两段同样粗细的圆角轨道。
class _CupertinoSliderTrack extends SliderTrackShape with BaseSliderTrackShape {
  const _CupertinoSliderTrack();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final radius = Radius.circular(track.height / 2);
    final active = textDirection == TextDirection.ltr
        ? Rect.fromLTRB(track.left, track.top, thumbCenter.dx, track.bottom)
        : Rect.fromLTRB(thumbCenter.dx, track.top, track.right, track.bottom);
    final canvas = context.canvas;
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()..color = sliderTheme.inactiveTrackColor!,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(active, radius),
      Paint()..color = sliderTheme.activeTrackColor!,
    );
  }
}

/// 剧集格：高度由网格定，圆角 10（§5.20）。
class CupertinoEpisodeCell extends StatelessWidget {
  const CupertinoEpisodeCell({
    super.key,
    required this.title,
    this.semanticLabel,
    this.muted = false,
    this.selected = false,
    required this.onTap,
  });

  final String title;
  final String? semanticLabel;

  /// 看过的集。
  final bool muted;

  /// 正在播放；此时 [onTap] 为 null，但不变淡。
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cell = Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: ShapeDecoration(
        color: selected
            ? colors.accent.withValues(alpha: dark ? .22 : .14)
            : colors.card,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      ),
      child: Text(
        title,
        semanticsLabel: semanticLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          height: 20 / 15,
          letterSpacing: 0,
          fontWeight: systemWeight(
            context,
            selected ? FontWeight.w600 : FontWeight.w400,
          ),
          color: selected
              ? colors.accent
              : muted
              ? colors.textSecondary
              : colors.text,
        ),
      ),
    );
    return Semantics(
      selected: selected,
      child: onTap == null
          ? cell
          : _CupertinoPressable(onPressed: onTap, child: cell),
    );
  }
}
