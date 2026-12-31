part of 'adaptive.dart';

/// 浮在页面上的卡片（docs/design/ios.md §4.7）：底部表单与视频的详情面板。距屏幕边 8、
/// 圆角 38（iPad 32），贴着屏幕角时与屏幕圆角同心，键盘弹出时停在键盘上方。iOS 26 起底板是液态玻璃，
/// 更早的系统是 [color] 实底。
class CupertinoFloatingCard extends StatefulWidget {
  const CupertinoFloatingCard({super.key, this.color, required this.child});

  static const barrier = c.CupertinoDynamicColor.withBrightness(
    color: Color(0x33000000),
    darkColor: Color(0x7A000000),
  );

  static const _margin = 8.0;

  /// iOS 26 以前的底色，缺省为 `systemGroupedBackground`。
  final Color? color;
  final Widget child;

  @override
  State<CupertinoFloatingCard> createState() => _CupertinoFloatingCardState();
}

class _CupertinoFloatingCardState extends State<CupertinoFloatingCard> {
  static const _margin = CupertinoFloatingCard._margin;
  double get _radius =>
      CupertinoPadScope.fits(MediaQuery.sizeOf(context)) ? 32 : 38;
  static const _display = OptionalMethodChannel('io.github.tsumugi/display');

  /// 上次取得的值先用着，第二次打开就不会变。
  static double? _concentric;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    double? value;
    try {
      value = await _display.invokeMethod<double>('concentricRadius', _margin);
    } on PlatformException {
      value = null;
    }
    if (!mounted || value == _concentric) return;
    setState(() => _concentric = value);
  }

  /// 卡片比屏幕窄（横屏、iPad）或停在键盘上方时，下面两角不在屏幕角上。
  double _bottomRadius(MediaQueryData media, double width) {
    final concentric = _concentric;
    if (concentric == null || width < media.size.width) return _radius;
    final lifted = (media.viewInsets.bottom / 60).clamp(0.0, 1.0);
    return ui.lerpDouble(concentric, _radius, lifted)!;
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _card(context, box.maxWidth));

  Widget _card(BuildContext context, double width) {
    final media = MediaQuery.of(context);
    final corner = _bottomRadius(media, width);
    final content = MediaQuery(
      // 内容自己在底部留 24；卡片又高出 8，只补安全区多出的部分。
      data: media
          .removeViewInsets(removeBottom: true)
          .copyWith(
            padding: media.padding.copyWith(
              bottom: math.max(0, media.padding.bottom - _margin - 24),
            ),
          ),
      child: widget.child,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _margin,
        0,
        _margin,
        _margin + media.viewInsets.bottom,
      ),
      child: AppNativeControls.of(context)
          ? CupertinoSheetGlass(
              topRadius: _radius,
              bottomRadius: corner,
              // 空白处也要接住点按，否则会穿到遮罩上把表单关掉。
              child: MetaData(
                behavior: HitTestBehavior.opaque,
                child: Material(
                  type: MaterialType.transparency,
                  child: content,
                ),
              ),
            )
          : _solid(context, corner, content),
    );
  }

  Widget _solid(BuildContext context, double corner, Widget content) {
    final radius = BorderRadius.vertical(
      top: Radius.circular(_radius),
      bottom: Radius.circular(corner),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(borderRadius: radius),
        shadows: const [
          BoxShadow(
            color: Color(0x1F000000),
            offset: Offset(0, -8),
            blurRadius: 40,
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: Material(
          color:
              widget.color ??
              c.CupertinoColors.systemGroupedBackground.resolveFrom(context),
          child: content,
        ),
      ),
    );
  }
}

/// 表单的液态玻璃底板（ios.md §4.7）。控件包的玻璃四个角只能同一个圆角，这里用
/// `ios/Runner/AppDelegate.swift` 里的原生视图，上下两边各用一个圆角。
class CupertinoSheetGlass extends StatefulWidget {
  const CupertinoSheetGlass({
    super.key,
    required this.topRadius,
    required this.bottomRadius,
    required this.child,
  });

  final double topRadius;
  final double bottomRadius;
  final Widget child;

  @override
  State<CupertinoSheetGlass> createState() => _CupertinoSheetGlassState();
}

class _CupertinoSheetGlassState extends State<CupertinoSheetGlass> {
  static const _viewType = 'io.github.tsumugi/sheet_glass';

  MethodChannel? _channel;
  Map<String, Object>? _sent;

  Map<String, Object> get _config => {
    'top': widget.topRadius,
    'bottom': widget.bottomRadius,
    'dark': Theme.of(context).brightness == Brightness.dark,
  };

  void _sync() {
    final channel = _channel;
    final config = _config;
    if (channel == null || mapEquals(config, _sent)) return;
    _sent = config;
    unawaited(channel.invokeMethod<void>('update', config));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CupertinoSheetGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      // 测试在别的系统上跑，没有这个原生视图。
      if (Platform.isIOS)
        Positioned.fill(
          child: IgnorePointer(
            child: CNSliceBridge(
              child: UiKitView(
                viewType: _viewType,
                creationParams: _config,
                creationParamsCodec: const StandardMessageCodec(),
                onPlatformViewCreated: (id) {
                  if (!mounted) return;
                  _channel = OptionalMethodChannel('$_viewType/$id');
                  _sync();
                },
              ),
            ),
          ),
        ),
      ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(widget.topRadius),
          bottom: Radius.circular(widget.bottomRadius),
        ),
        child: widget.child,
      ),
    ],
  );
}

/// iOS 的底部表单（docs/design/ios.md §4.7）：左上取消或返回，右上主按钮，
/// 其余操作放在内容下方。
class _CupertinoFormSheet<T> extends StatelessWidget {
  const _CupertinoFormSheet({
    required this.title,
    required this.actions,
    required this.children,
  });

  final Widget title;
  final List<AppDialogAction<T>> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final leave = actions
        .where((a) => {l10n.cancel, l10n.back, l10n.close}.contains(a.label))
        .firstOrNull;
    final primary = actions
        .where((a) => a != leave && (a.isDefault || a.isDestructive))
        .firstOrNull;
    final others = actions.where((a) => a != leave && a != primary);
    // iPad 的按钮离边 10，手机 16（§4.7）。
    final edge = CupertinoPadScope.fits(MediaQuery.sizeOf(context))
        ? 10.0
        : 16.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(edge, 0, edge, 10),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: SizedBox(
              height: 44,
              child: NavigationToolbar(
                leading: leave == null
                    ? null
                    : _LeaveButton(
                        label: leave.label,
                        onPressed: leave._activate(context),
                      ),
                middle: Semantics(
                  header: true,
                  child: DefaultTextStyle.merge(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      letterSpacing: 0,
                      fontWeight: systemWeight(context, FontWeight.w600),
                      color: AppColors.of(context).text,
                    ),
                    child: title,
                  ),
                ),
                trailing: primary == null
                    ? null
                    : _PrimaryButton(
                        label: primary.label,
                        destructive: primary.isDestructive,
                        onPressed: primary._activate(context),
                      ),
              ),
            ),
          ),
        ),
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
              children: [
                ...children,
                for (final action in others)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: CupertinoActionButton(
                      label: action.label,
                      onPressed: action._activate(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 没有分组的内容放在一张卡片里，与分组列表一致。
class _FormCard extends StatelessWidget {
  const _FormCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
    borderRadius: const BorderRadius.all(CupertinoGroup.radius),
    child: Material(
      color: c.CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
        context,
      ),
      child: Padding(
        padding: const EdgeInsets.all(CupertinoGroup.inset),
        child: DefaultTextStyle.merge(
          style: AppTypography.of(context).body,
          child: child,
        ),
      ),
    ),
  );
}

/// 表单顶部按钮的底（docs/design/ios.md §4.7）：iOS 26 起是液态玻璃，主按钮的玻璃
/// 着色；更早的系统是灰底与实底。高 44。
///
/// 按钮要放在里面：按下与停用时变淡的是内容，玻璃不能改透明度。
class CupertinoSheetButtonSurface extends StatelessWidget {
  const CupertinoSheetButtonSurface({
    super.key,
    this.color,
    required this.child,
  });

  /// 主按钮的颜色；停用时传 null，玻璃不着色。
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: AppNativeControls.of(context)
        ? CupertinoGlassSurface(
            radius: 22,
            capsule: true,
            tint: color,
            child: child,
          )
        : DecoratedBox(
            decoration: ShapeDecoration(
              color:
                  color ??
                  c.CupertinoColors.secondarySystemFill.resolveFrom(context),
              shape: const StadiumBorder(),
            ),
            child: child,
          ),
  );
}

class _LeaveButton extends StatelessWidget {
  const _LeaveButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => CupertinoSheetButtonSurface(
    child: _CupertinoPressable(
      onPressed: onPressed,
      child: SizedBox.square(
        dimension: 44,
        child: AppIcon(
          label == context.l10n.back
              ? Icons.arrow_back_ios_new_rounded
              : Icons.close_rounded,
          size: 20,
          color: AppColors.of(context).text,
          semanticLabel: label,
        ),
      ),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.destructive,
    required this.onPressed,
  });

  final String label;
  final bool destructive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final colors = AppColors.of(context);
    return CupertinoSheetButtonSurface(
      color: !enabled
          ? null
          : destructive
          ? AppleColors.red.resolveFrom(context)
          : colors.accent,
      child: _CupertinoPressable(
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 17,
              height: 22 / 17,
              letterSpacing: 0,
              fontWeight: systemWeight(context, FontWeight.w500),
              color: enabled ? Colors.white : colors.text,
            ),
          ),
        ),
      ),
    );
  }
}
