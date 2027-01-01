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
        label: semanticLabel,
        child: _cupertinoSwitch(context, value, onChanged),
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
          title: _fluentTileTitle(context, title),
          subtitle: subtitle,
          contentPadding: contentPadding ?? const EdgeInsets.all(12),
          onPressed: onChanged == null ? null : () => onChanged!(!value),
          trailing: _fluentSwitch(context, value, onChanged),
        ),
      );
    }
    final toggle = _cupertinoSwitch(context, value, onChanged);
    if (_CupertinoGroupScope.maybeOf(context) != null) {
      // 系统设置里点行没有反应，只有开关能点；读屏时整行合成一个开关。
      return CupertinoGroupRow._switch(
        title: title,
        subtitle: subtitle,
        trailing: toggle,
        enabled: onChanged != null,
      );
    }
    return MergeSemantics(
      child: ListTile(
        enabled: onChanged != null,
        title: title,
        subtitle: subtitle,
        contentPadding: contentPadding,
        minTileHeight: _controlTarget(context),
        onTap: onChanged == null
            ? null
            : () {
                _selectionFeedback(context);
                onChanged!(!value);
              },
        // 键盘只停在行上，不再停一次开关。
        trailing: ExcludeFocus(child: toggle),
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
