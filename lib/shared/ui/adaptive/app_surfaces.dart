part of 'adaptive.dart';

class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.selected = false,
    this.isThreeLine = false,
    this.dense,
    this.shape,
    this.selectedTileColor,
    this.selectedColor,
    this.minTileHeight,
    this.titleAlignment,
    this.setting = false,
    this.padding,
    this.gap,
  });
  final Widget? title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final bool selected;
  final bool isThreeLine;
  final bool? dense;
  final ShapeBorder? shape;
  final Color? selectedTileColor;
  final Color? selectedColor;
  final double? minTileHeight;
  final bool setting;
  final ListTileTitleAlignment? titleAlignment;

  /// 行的内边距；默认按各平台的列表行。
  final EdgeInsetsGeometry? padding;

  /// 安卓分组行里各部分的间距，默认 16。
  final double? gap;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context) && setting) {
      return FluentCardRow(
        title: title ?? const SizedBox.shrink(),
        subtitle: subtitle,
        leading: SizedBox(
          width: 20,
          child: AppIcons.widget(
            context,
            leading ?? const Icon(Icons.settings_outlined),
          ),
        ),
        trailing:
            trailing ??
            (onTap == null
                ? null
                : const Icon(f.WindowsIcons.chevron_right, size: 13)),
        onPressed: enabled ? onTap : null,
      );
    }
    if (_material(context)) {
      if (_GroupPosition.maybeShapeOf(context) case final shape?) {
        return _GroupRow(
          shape: shape,
          title: title ?? const SizedBox.shrink(),
          subtitle: subtitle,
          leading: leading,
          trailing: trailing,
          onTap: onTap,
          onLongPress: onLongPress,
          enabled: enabled,
          padding: padding,
          gap: gap ?? 16,
          minHeight: minTileHeight ?? 0,
        );
      }
      return _FocusRingTile(shape: shape, builder: _tile);
    }
    if (_CupertinoGroupScope.maybeOf(context) != null) {
      return CupertinoGroupRow(
        title: title ?? const SizedBox.shrink(),
        subtitle: subtitle,
        leading: leading,
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress == null ? null : (_) => onLongPress!(),
        enabled: enabled,
        minHeight: minTileHeight,
      );
    }
    return _fluent(context)
        ? GestureDetector(
            onLongPress: enabled ? onLongPress : null,
            child: Semantics(
              selected: selected,
              enabled: enabled,
              child: f.ListTile(
                title: title == null ? null : _fluentTileTitle(context, title!),
                subtitle: subtitle,
                leading: leading == null
                    ? null
                    : AppIcons.widget(context, leading!),
                trailing: trailing == null
                    ? null
                    : AppIcons.widget(context, trailing!),
                tileColor: selected
                    ? WidgetStateColor.resolveWith(
                        (_) => AppColors.of(context).selected,
                      )
                    : null,
                onPressed: enabled ? onTap : null,
              ),
            ),
          )
        : _tile(shape, null);
  }

  Widget _tile(ShapeBorder? shape, ValueChanged<bool>? onFocusChange) =>
      ListTile(
        title: title,
        subtitle: subtitle,
        leading: leading,
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress,
        onFocusChange: onFocusChange,
        enabled: enabled,
        selected: selected,
        isThreeLine: isThreeLine,
        dense: dense,
        shape: shape,
        selectedTileColor: selectedTileColor,
        selectedColor: selectedColor,
        minTileHeight: minTileHeight,
        titleAlignment: titleAlignment,
        contentPadding: padding,
      );
}

class AppDivider extends StatelessWidget {
  const AppDivider({
    super.key,
    this.height,
    this.indent,
    this.endIndent,
    this.color,
  });
  final double? height;
  final double? indent;
  final double? endIndent;
  final Color? color;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Padding(
          padding: EdgeInsetsDirectional.only(
            start: indent ?? 0,
            end: endIndent ?? 0,
          ),
          child: SizedBox(
            height: height ?? 16,
            child: Center(
              child: Container(
                height: 1,
                color: color ?? AppColors.of(context).divider,
              ),
            ),
          ),
        )
      : Divider(
          height: height,
          indent: indent,
          endIndent: endIndent,
          color: color,
        );
}

class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.label, this.visualDensity});
  final Widget label;
  final VisualDensity? visualDensity;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.of(context).selected,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.of(context).divider),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: label,
          ),
        )
      : _material(context)
      ? Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: DefaultTextStyle.merge(
            style: AppTypography.of(context).supporting
                .copyWith(fontWeight: FontWeight.w500, height: 18 / 13),
            child: label,
          ),
        )
      : Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: ShapeDecoration(
            color: AppColors.of(context).card,
            shape: const StadiumBorder(),
          ),
          child: DefaultTextStyle.merge(
            style: AppTypography.of(context).supporting
                .copyWith(color: AppColors.of(context).text, height: 18 / 13),
            child: label,
          ),
        );
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.margin})
    : color = null,
      shape = null,
      clipBehavior = null,
      filled = false;
  const AppCard.filled({
    super.key,
    required this.child,
    this.margin,
    this.color,
    this.shape,
    this.clipBehavior,
  }) : filled = true;
  final Color? color;
  final ShapeBorder? shape;
  final Clip? clipBehavior;
  final bool filled;
  final Widget child;
  final EdgeInsetsGeometry? margin;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Padding(
          padding: margin ?? const EdgeInsets.all(4),
          child: f.Card(
            borderRadius: BorderRadius.circular(8),
            padding: EdgeInsets.zero,
            child: child,
          ),
        )
      : filled
      ? Card.filled(
          color: color,
          shape: shape,
          clipBehavior: clipBehavior,
          margin: margin,
          child: child,
        )
      : Card(margin: margin, child: child);
}

class AppTooltip extends StatelessWidget {
  const AppTooltip({super.key, required this.child, required this.message});
  final Widget child;
  final String message;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Tooltip(message: message, child: child)
      : Tooltip(message: message, child: child);
}

/// 列表行标题照 WinUI 用正文 14；fluent_ui 的 ListTile 写死 16。
Widget _fluentTileTitle(BuildContext context, Widget title) =>
    DefaultTextStyle.merge(
      style: f.FluentTheme.of(context).typography.body,
      child: title,
    );

class AppProgressRing extends StatelessWidget {
  const AppProgressRing({super.key, this.value, this.color, this.strokeWidth});
  final double? value;
  final Color? color;
  final double? strokeWidth;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.ProgressRing(
          value: value == null ? null : value! * 100,
          activeColor: color,
          strokeWidth: strokeWidth ?? 4,
        )
      : value == null && _material(context)
      ? _LoadingIndicator(color: color ?? Theme.of(context).colorScheme.primary)
      : CircularProgressIndicator(
          value: value,
          color: color,
          strokeWidth: strokeWidth,
        );
}

class AppProgressBar extends StatelessWidget {
  const AppProgressBar({super.key, this.value, this.minHeight});
  final double? value;

  /// 只影响 iOS；Windows 与安卓的高度由各自规范定。
  final double? minHeight;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? FluentProgressBar(value: value)
      : _material(context)
      ? _MaterialProgressBar(value: value)
      : LinearProgressIndicator(value: value, minHeight: minHeight);
}

/// WinUI ProgressBar（`ProgressBar_themeresources.xaml`）：进度高 3、圆角 1.5、强调色；
/// 底轨是居中的 1 px 细线（`ProgressBarTrackHeight`，圆角 0.5），
/// 颜色 `ControlStrongStrokeColorDefault`。fluent_ui 的底轨与进度同粗，所以自己画。
class FluentProgressBar extends StatelessWidget {
  const FluentProgressBar({super.key, this.value});

  /// 0–1；为 null 时是不确定进度（沿用 fluent_ui 的往返动画）。
  final double? value;

  static const height = 3.0;
  static const trackHeight = 1.0;

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final track = theme.resources.controlStrongStrokeColorDefault;
    final accent = theme.accentColor.defaultBrushFor(theme.brightness);
    final value = this.value;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(
            painter: _FluentProgressPainter(
              track: track,
              accent: accent,
              value: value?.clamp(0.0, 1.0),
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
          if (value == null)
            f.ProgressBar(
              strokeWidth: height,
              backgroundColor: Colors.transparent,
              activeColor: accent,
            ),
        ],
      ),
    );
  }
}

class _FluentProgressPainter extends CustomPainter {
  const _FluentProgressPainter({
    required this.track,
    required this.accent,
    required this.value,
    required this.rtl,
  });

  final Color track;
  final Color accent;
  final double? value;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          0,
          mid - FluentProgressBar.trackHeight / 2,
          size.width,
          FluentProgressBar.trackHeight,
        ),
        const Radius.circular(0.5),
      ),
      Paint()..color = track,
    );
    final value = this.value;
    if (value == null || value <= 0) return;
    final width = size.width * value;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rtl ? size.width - width : 0, 0, width, size.height),
        const Radius.circular(1.5),
      ),
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(_FluentProgressPainter old) =>
      old.track != track ||
      old.accent != accent ||
      old.value != value ||
      old.rtl != rtl;
}

/// 带悬浮按钮的页面用它包住，提示条才会出现在按钮上方；否则由外壳显示，
/// 会挡住页面里的按钮。只影响安卓。
class AppMessageScope extends StatelessWidget {
  const AppMessageScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _material(context) ? ScaffoldMessenger(child: child) : child;
}

/// 操作成功的提示。iOS 没有提示条，由界面自己的变化表示（ios.md §4.6）。
void showAppSuccess(BuildContext context, {required Widget content}) {
  if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) return;
  showAppMessage(context, replace: true, content: content);
}

/// 没有合适的位置写明、又要用户处理的问题：iOS 用警告框（ios.md §4.6），
/// 其他平台用提示条显示 [message]。
void showAppProblem(
  BuildContext context, {
  required String title,
  String? detail,
  required String message,
  bool replace = false,
}) {
  if (AppPlatformStyle.of(context) != AppPlatformStyle.cupertino) {
    showAppMessage(context, replace: replace, content: Text(message));
    return;
  }
  unawaited(
    showAppDialog<void>(
      context: context,
      title: Text(title),
      content: detail == null
          ? null
          : Text(detail, textAlign: TextAlign.center),
      actions: [
        AppDialogAction(
          label: context.l10n.ok,
          isDefault: true,
          onPressed: () {},
        ),
      ],
    ),
  );
}

void showAppMessage(
  BuildContext context, {
  required Widget content,
  Duration? duration,
  bool replace = false,
  ({String label, VoidCallback onPressed})? action,
}) {
  if (_fluent(context)) {
    assert(action == null, 'Windows 的提示没有操作按钮');
    _showFluentMessage(
      context,
      content,
      duration ?? const Duration(seconds: 3),
    );
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (replace) messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: content,
      duration: duration ?? const Duration(seconds: 4),
      // 默认带操作的提示条不会自动消失；这里仍按时长消失，读屏开启时框架会保留它。
      persist: false,
      action: action == null
          ? null
          : SnackBarAction(label: action.label, onPressed: action.onPressed),
    ),
  );
}

// The content navigators fill the NavigationView Layer. Full-window routes
// use the root overlay. Keep a single message across both kinds of overlay.
final _fluentMessages = Expando<OverlayEntry>();

void _showFluentMessage(
  BuildContext context,
  Widget content,
  Duration duration,
) {
  // App-wide callers can supply the overlay's own context.
  final state = context is StatefulElement ? context.state : null;
  final overlay = state is OverlayState ? state : Overlay.of(context);
  final root = Overlay.maybeOf(context, rootOverlay: true) ?? overlay;
  final previous = _fluentMessages[root];
  previous?.remove();
  previous?.dispose();

  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  final useAcrylic = f.DisableAcrylic.of(context) == null;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    maintainState: true,
    builder: (_) => themes.wrap(
      _FluentMessage(
        content: content,
        duration: duration,
        useAcrylic: useAcrylic,
        onDismissed: () {
          if (_fluentMessages[root] != entry) return;
          _fluentMessages[root] = null;
          entry.remove();
          entry.dispose();
        },
      ),
    ),
  );
  _fluentMessages[root] = entry;
  overlay.insert(entry);
}

class _FluentMessage extends StatefulWidget {
  const _FluentMessage({
    required this.content,
    required this.duration,
    required this.useAcrylic,
    required this.onDismissed,
  });

  final Widget content;
  final Duration duration;
  final bool useAcrylic;
  final VoidCallback onDismissed;

  @override
  State<_FluentMessage> createState() => _FluentMessageState();
}

class _FluentMessageState extends State<_FluentMessage>
    with SingleTickerProviderStateMixin {
  static const _flyoutCurve = Cubic(0, 0, 0, 1);
  late final _animation = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (_closing && status == AnimationStatus.dismissed) widget.onDismissed();
    });
  // FlyoutPage applies the transition curve to the route and again to its fade.
  late final _opacity = _animation
      .drive(CurveTween(curve: _flyoutCurve))
      .drive(CurveTween(curve: _flyoutCurve));
  late final Timer _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _close);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animation.duration = MediaQuery.disableAnimationsOf(context)
        ? fluentControlFadeDuration
        : f.FluentTheme.of(context).mediumAnimationDuration;
    if (_animation.isDismissed && !_closing) _animation.forward();
  }

  void _close() {
    if (_closing) return;
    _timer.cancel();
    setState(() => _closing = true);
    _animation.reverse();
  }

  @override
  void dispose() {
    _timer.cancel();
    _animation.dispose();
    // The content navigator can disappear while the window stays mounted.
    scheduleMicrotask(widget.onDismissed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = f.FluentTheme.of(context);
    final closeLabel = f.FluentLocalizations.of(context).closeButtonLabel;
    return Positioned(
      left: 16,
      right: 16,
      bottom: 24,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: IgnorePointer(
          ignoring: _closing,
          child: ExcludeSemantics(
            excluding: _closing,
            child: FadeTransition(
              opacity: _opacity,
              child: SizedBox(
                height: 48,
                child: f.FlyoutContent(
                  constraints: const BoxConstraints(),
                  // FlyoutContent already insets its child by the 1 px stroke.
                  padding: const EdgeInsets.fromLTRB(15, 0, 7, 0),
                  useAcrylic: widget.useAcrylic,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      f.WindowsIcon(
                        f.WindowsIcons.info_solid,
                        fallbackIcon: f.WindowsIcons.info_solid,
                        size: 16,
                        color: theme.accentColor.defaultBrushFor(
                          theme.brightness,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          child: DefaultTextStyle.merge(
                            style: theme.typography.bodyStrong?.copyWith(
                              color: theme.resources.textFillColorPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            child: widget.content,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox.square(
                        dimension: 32,
                        child: f.Tooltip(
                          message: closeLabel,
                          child: f.IconButton(
                            onPressed: _close,
                            icon: Icon(
                              f.WindowsIcons.chrome_close,
                              size: 12,
                              color: theme.resources.textFillColorSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppActionChip extends StatelessWidget {
  const AppActionChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.avatar,
  });
  final Widget label;
  final VoidCallback onPressed;

  /// 安卓放在文字前的图标。
  final Widget? avatar;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Button(onPressed: onPressed, child: label)
      : _material(context)
      ? _MaterialChip(label: label, avatar: avatar, onTap: onPressed)
      : _CupertinoChip(label: label, onTap: onPressed);
}

class AppExpansionTile extends StatelessWidget {
  const AppExpansionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.shape,
    this.card = false,
    required this.children,
  });
  final Widget title;
  final Widget? subtitle;
  final ShapeBorder? shape;

  /// 安卓画成圆角 16 的卡片（画板 A1-4「仅支持搜索」）。
  final bool card;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? f.Expander(
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, ?subtitle],
          ),
          content: Column(mainAxisSize: MainAxisSize.min, children: children),
        )
      : card && _material(context)
      ? Material(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            title: title,
            subtitle: subtitle == null
                ? null
                : DefaultTextStyle.merge(
                    style: AppTypography.of(context).supporting,
                    child: subtitle!,
                  ),
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.only(left: 16, right: 12),
            minTileHeight: subtitle == null ? 56 : 68,
            children: children,
          ),
        )
      : ExpansionTile(
          title: title,
          subtitle: subtitle,
          shape: shape,
          children: children,
        );
}

class AppVerticalDivider extends StatelessWidget {
  const AppVerticalDivider({super.key, required this.width});
  final double width;
  @override
  Widget build(BuildContext context) => _fluent(context)
      ? Container(width: width, color: AppColors.of(context).divider)
      : VerticalDivider(width: width);
}

class AppRefreshIndicator extends StatefulWidget {
  const AppRefreshIndicator({
    super.key,
    this.indicatorKey,
    this.enabled = true,
    required this.onRefresh,
    required this.child,
  });
  final GlobalKey<RefreshIndicatorState>? indicatorKey;

  /// 为假时不响应下拉，但保留子组件的状态。
  final bool enabled;
  final RefreshCallback onRefresh;
  final Widget child;
  @override
  State<AppRefreshIndicator> createState() => _AppRefreshIndicatorState();
}

class _AppRefreshIndicatorState extends State<AppRefreshIndicator> {
  bool refreshing = false;

  bool _accepts(ScrollNotification notification) =>
      widget.enabled && defaultScrollNotificationPredicate(notification);

  @override
  Widget build(BuildContext context) {
    if (_material(context)) {
      return _MaterialRefresh(
        indicatorKey: widget.indicatorKey,
        enabled: widget.enabled,
        onRefresh: widget.onRefresh,
        child: widget.child,
      );
    }
    if (!_fluent(context)) {
      return RefreshIndicator(
        key: widget.indicatorKey,
        notificationPredicate: _accepts,
        onRefresh: widget.onRefresh,
        child: widget.child,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        RefreshIndicator.noSpinner(
          key: widget.indicatorKey,
          notificationPredicate: _accepts,
          onRefresh: widget.onRefresh,
          onStatusChange: (status) {
            final active = status == RefreshIndicatorStatus.refresh;
            if (mounted && refreshing != active) {
              setState(() => refreshing = active);
            }
          },
          child: widget.child,
        ),
        if (refreshing)
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: FluentProgressBar(),
          ),
      ],
    );
  }
}

/// Standalone status and content icons keep their original glyph outside Windows.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.followsBoldText = true,
  });
  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// iOS「粗体文字」开启时是否变粗；彩色图标块里的图形不变（ios.md §1.3）。
  final bool followsBoldText;

  @override
  Widget build(BuildContext context) {
    final glyph = _fluent(context) ? AppIcons.of(context, icon) : icon;
    if (SystemSymbols.available &&
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      final bold = followsBoldText && SystemBoldText.of(context);
      if (bold) unawaited(SystemSymbols.load(bold: true));
      return ListenableBuilder(
        listenable: SystemSymbols.changes,
        builder: (context, _) {
          final name = appleIcons[icon];
          final image = name == null
              ? null
              : SystemSymbols.of(name, bold: bold);
          return image == null
              ? _font(context, glyph)
              : _symbol(context, image);
        },
      );
    }
    return _font(context, glyph);
  }

  Widget _symbol(BuildContext context, ui.Image image) {
    final theme = IconTheme.of(context);
    final paint = color ?? theme.color ?? const Color(0xFF000000);
    final dimension = size ?? theme.size ?? 24;
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: dimension,
          child: CustomPaint(
            painter: _SymbolPainter(
              image,
              dimension,
              paint.withValues(alpha: paint.a * (theme.opacity ?? 1)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _font(BuildContext context, IconData? glyph) {
    if (!followsBoldText || !SystemBoldText.of(context)) {
      return Icon(
        glyph,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
      );
    }
    // 加粗是在四周叠画同一图标。不用字体的合成加粗：笔画有重叠的图标会露出缝。
    final theme = IconTheme.of(context);
    final paint = color ?? theme.color ?? const Color(0xFF000000);
    final solid = paint.withValues(alpha: 1);
    final reach = (size ?? theme.size ?? 24) / 64;
    return Opacity(
      opacity: paint.a * (theme.opacity ?? 1),
      child: IconTheme.merge(
        data: const IconThemeData(opacity: 1),
        child: Icon(
          glyph,
          size: size,
          color: solid,
          semanticLabel: semanticLabel,
          shadows: [
            for (var i = 0; i < 8; i++)
              Shadow(
                color: solid,
                offset: Offset.fromDirection(i * math.pi / 4, reach),
              ),
          ],
        ),
      ),
    );
  }
}

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.image, this.dimension, this.color);

  /// 图标尺寸指 24 见方的格子，其中的符号字号是 18（即 0.75）：
  /// 与画板图标的可见大小一致，格子 22 时约等于导航栏的 17。
  static const _em = .75;

  final ui.Image image;

  /// 图标尺寸。父级给的约束可能更大，图形不跟着放大，与 [Icon] 相同。
  final double dimension;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = dimension * _em / SystemSymbols.pixelsPerEm;
    final source =
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(
      image,
      source,
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: source.width * scale,
        height: source.height * scale,
      ),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  @override
  bool shouldRepaint(_SymbolPainter old) =>
      image != old.image || dimension != old.dimension || color != old.color;
}

/// Windows：[child] 里的文字被截断时，鼠标停上去显示全文 [message]（windows.md §6）。
class TruncationTooltip extends StatefulWidget {
  const TruncationTooltip({
    super.key,
    required this.message,
    required this.child,
  });

  final String message;

  /// 限制了行数的 [Text]。
  final Widget child;

  @override
  State<TruncationTooltip> createState() => _TruncationTooltipState();
}

class _TruncationTooltipState extends State<TruncationTooltip> {
  bool _truncated = false;

  /// 鼠标移上来时才检查，不必在每次布局时计算。
  void _check(PointerEnterEvent _) {
    RenderParagraph? paragraph;
    void find(RenderObject node) {
      if (node is RenderParagraph) paragraph ??= node;
      if (paragraph == null) node.visitChildren(find);
    }

    context.findRenderObject()?.visitChildren(find);
    final truncated = paragraph?.didExceedMaxLines ?? false;
    if (truncated != _truncated) setState(() => _truncated = truncated);
  }

  @override
  Widget build(BuildContext context) => _fluent(context)
      ? MouseRegion(
          opaque: false,
          onEnter: _check,
          child: _truncated
              ? f.Tooltip(
                  message: widget.message,
                  excludeFromSemantics: true,
                  child: widget.child,
                )
              : widget.child,
        )
      : widget.child;
}
