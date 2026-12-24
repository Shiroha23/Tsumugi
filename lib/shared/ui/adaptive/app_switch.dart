part of 'adaptive.dart';

class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    if (_fluent(context)) {
      return MergeSemantics(
        child: Semantics(
          label: semanticLabel,
          child: _fluentSwitch(context, value, onChanged),
        ),
      );
    }
    if (_material(context)) {
      return MergeSemantics(
        child: Semantics(
          label: semanticLabel,
          child: _MaterialSwitch(value: value, onChanged: onChanged),
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        enabled: onChanged != null,
        toggled: value,
        label: semanticLabel,
        child: _TsumugiSwitchButton(
          value: value,
          onChanged: onChanged,
          child: _SwitchTrack(value, onChanged),
        ),
      ),
    );
  }
}

class AppSwitchTile extends StatelessWidget {
  const AppSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.contentPadding,
    this.settingIcon,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;
  final IconData? settingIcon;

  @override
  Widget build(BuildContext context) {
    if (_material(context)) {
      final toggle = _MaterialSwitch(
        value: value,
        onChanged: onChanged,
        focusable: false,
      );
      final onTap = onChanged == null
          ? null
          : () {
              _selectionFeedback(context);
              onChanged!(!value);
            };
      final groupShape = _GroupPosition.maybeShapeOf(context);
      return MergeSemantics(
        child: Semantics(
          toggled: value,
          child: groupShape != null
              ? _GroupRow(
                  shape: groupShape,
                  title: title,
                  subtitle: subtitle,
                  leading: settingIcon == null ? null : Icon(settingIcon),
                  enabled: onChanged != null,
                  onTap: onTap,
                  // 开关自身占 48 高，行的上下内边距相应减小。
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  trailing: toggle,
                )
              : Material(
                  type: MaterialType.transparency,
                  child: _FocusRingTile(
                    builder: (_, onFocusChange) => ListTile(
                      enabled: onChanged != null,
                      title: title,
                      subtitle: subtitle,
                      contentPadding: contentPadding,
                      onTap: onTap,
                      onFocusChange: onFocusChange,
                      trailing: toggle,
                    ),
                  ),
                ),
        ),
      );
    }
    if (_fluent(context)) {
      if (settingIcon != null) {
        return MergeSemantics(
          child: AppListTile(
            setting: true,
            leading: Icon(settingIcon),
            title: title,
            subtitle: subtitle,
            onTap: onChanged == null ? null : () => onChanged!(!value),
            trailing: _fluentSwitch(context, value, onChanged),
          ),
        );
      }
      return MergeSemantics(
        child: f.ListTile(
          title: title,
          subtitle: subtitle,
          contentPadding: contentPadding ?? const EdgeInsets.all(12),
          onPressed: onChanged == null ? null : () => onChanged!(!value),
          trailing: _fluentSwitch(context, value, onChanged),
        ),
      );
    }
    final row = ListTile(
      enabled: onChanged != null,
      textColor: onChanged == null ? AppColors.of(context).text : null,
      title: title,
      subtitle: subtitle,
      contentPadding: contentPadding,
      minTileHeight: _controlTarget(context),
      trailing: _SwitchTrack(value, onChanged),
    );
    return MergeSemantics(
      child: Semantics(
        enabled: onChanged != null,
        toggled: value,
        child: _TsumugiSwitchButton(
          value: value,
          onChanged: onChanged,
          child: row,
        ),
      ),
    );
  }
}

Widget _fluentSwitch(
  BuildContext context,
  bool value,
  ValueChanged<bool>? onChanged,
) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final toggle = f.ToggleSwitch(
    checked: value,
    onChanged: onChanged,
    style: reduce
        ? const f.ToggleSwitchThemeData(animationDuration: Duration.zero)
        : null,
  );
  if (!reduce) return toggle;
  return _FluentSwitchFade(value: value, child: toggle);
}

class _FluentSwitchFade extends StatefulWidget {
  const _FluentSwitchFade({required this.value, required this.child});

  final bool value;
  final Widget child;

  @override
  State<_FluentSwitchFade> createState() => _FluentSwitchFadeState();
}

class _FluentSwitchFadeState extends State<_FluentSwitchFade>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    value: 1,
    duration: fluentControlFadeDuration,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didUpdateWidget(_FluentSwitchFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _fade, child: widget.child);
}

class _TsumugiSwitchButton extends StatelessWidget {
  const _TsumugiSwitchButton({
    required this.value,
    required this.onChanged,
    required this.child,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return _withOpacity(
      onChanged != null,
      TextButton(
        isSemanticButton: false,
        onPressed: onChanged == null
            ? null
            : () {
                _selectionFeedback(context);
                onChanged!(!value);
              },
        style: tsumugiButtonStyle(colors, foreground: colors.text).copyWith(
          padding: const WidgetStatePropertyAll(EdgeInsets.zero),
          minimumSize: WidgetStatePropertyAll(const Size(44, 36)),
          visualDensity: VisualDensity.standard,
          tapTargetSize: _tapTargetSize(context),
        ),
        child: child,
      ),
    );
  }
}

class _SwitchTrack extends StatelessWidget {
  const _SwitchTrack(this.value, this.onChanged);

  static const _width = 44.0;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    onHorizontalDragEnd: onChanged == null
        ? null
        : (details) {
            final pastCenter = details.localPosition.dx >= _width / 2;
            final next = Directionality.of(context) == TextDirection.ltr
                ? pastCenter
                : !pastCenter;
            if (next == value) return;
            _selectionFeedback(context);
            onChanged!(next);
          },
    child: AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      width: _width,
      height: 26,
      padding: const EdgeInsets.all(3),
      alignment: value
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
        color: value
            ? AppColors.of(context).accent
            : tsumugiSwitchOff(Theme.of(context).brightness),
        borderRadius: BorderRadius.circular(13),
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: SizedBox.square(dimension: 20),
      ),
    ),
  );
}
