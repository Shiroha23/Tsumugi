part of 'adaptive.dart';

class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.inScrollingList = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;
  final bool inScrollingList;

  @override
  Widget build(BuildContext context) {
    final style = AppPlatformStyle.of(context);
    if (style == AppPlatformStyle.cupertinoGlass && !inScrollingList) {
      return CNSwitch(
        value: value,
        enabled: onChanged != null,
        onChanged: (next) => onChanged?.call(next),
        semanticLabel: semanticLabel,
        color: AppColors.of(context).accent,
      );
    }
    if (style.isCupertino) {
      return Semantics(
        label: semanticLabel,
        child: CupertinoSwitch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: AppColors.of(context).accent,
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
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final cupertino = AppPlatformStyle.of(context).isCupertino;
    final row = ListTile(
      enabled: onChanged != null,
      textColor: !cupertino && onChanged == null
          ? AppColors.of(context).text
          : null,
      title: title,
      subtitle: subtitle,
      contentPadding: contentPadding,
      minTileHeight: _controlTarget(context),
      trailing: cupertino
          ? AppSwitch(
              value: value,
              onChanged: onChanged,
              semanticLabel:
                  AppPlatformStyle.of(context) ==
                      AppPlatformStyle.cupertinoGlass
                  ? switch (title) {
                      Text(:final data) => data,
                      _ => null,
                    }
                  : null,
            )
          : _SwitchTrack(value, onChanged),
    );
    if (cupertino) {
      return MergeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          child: row,
        ),
      );
    }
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
          minimumSize: WidgetStatePropertyAll(
            Size(48, _controlTarget(context)),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
