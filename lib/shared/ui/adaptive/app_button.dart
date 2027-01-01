part of 'adaptive.dart';

enum AppButtonVariant {
  primary,
  secondary,
  destructive,
  text,
  outlined,
  subtle,
  dangerText,
}

/// 按钮尺寸，只影响安卓：[medium] 高 56，用于详情页的「继续阅读」。
enum AppButtonSize { small, medium }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.variant = AppButtonVariant.primary,
    this.icon,
    this.size = AppButtonSize.small,
    this.supporting,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final AppButtonVariant variant;
  final Widget? icon;
  final AppButtonSize size;

  /// 文字下方的第二行小字，只在安卓的 [AppButtonSize.medium] 显示。
  final Widget? supporting;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final (foreground, background) = switch (variant) {
      AppButtonVariant.primary => (colors.onAccent, colors.accent),
      AppButtonVariant.secondary ||
      AppButtonVariant.outlined => (colors.text, colors.selected),
      AppButtonVariant.destructive => (Colors.white, tsumugiDestructive),
      AppButtonVariant.text ||
      AppButtonVariant.subtle ||
      AppButtonVariant.dangerText => (colors.accent, Colors.transparent),
    };
    final content = icon == null
        ? child
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              IconTheme.merge(
                // 安卓的图标尺寸由按钮样式按档位给出。
                data: IconThemeData(
                  size: _material(context)
                      ? null
                      : _fluent(context)
                      ? 16
                      : 18,
                ),
                child: _material(context) || _fluent(context)
                    ? AppIcons.widget(context, icon!)
                    : icon!,
              ),
              Flexible(child: child),
            ],
          );
    if (_fluent(context)) {
      final theme = f.FluentTheme.of(context);
      final resources = theme.resources;
      final accent = theme.accentColor.defaultBrushFor(theme.brightness);
      return CommandKey.wrap(context, onPressed, switch (variant) {
        AppButtonVariant.primary ||
        AppButtonVariant.destructive => f.FilledButton(
          style: f.ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.accentFillColorDisabled
                  : accent.withValues(
                      alpha: states.isPressed
                          ? .8
                          : states.isHovered
                          ? .9
                          : 1,
                    ),
            ),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.textOnAccentFillColorDisabled
                  : states.isPressed
                  ? resources.textOnAccentFillColorSecondary
                  : resources.textOnAccentFillColorPrimary,
            ),
          ),
          onPressed: onPressed,
          child: content,
        ),
        AppButtonVariant.text ||
        AppButtonVariant.subtle ||
        AppButtonVariant.dangerText => f.HyperlinkButton(
          style: f.ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.isDisabled
                  ? resources.textFillColorDisabled
                  : switch (variant) {
                      AppButtonVariant.dangerText =>
                        resources.systemFillColorCritical,
                      AppButtonVariant.subtle when states.isPressed =>
                        resources.textFillColorSecondary,
                      AppButtonVariant.subtle => resources.textFillColorPrimary,
                      // HyperlinkButton 的 AccentTextFillColor 各档在主题里。
                      _ => null,
                    },
            ),
          ),
          onPressed: onPressed,
          child: content,
        ),
        _ => f.Button(onPressed: onPressed, child: content),
      });
    }
    if (_material(context)) return _materialButton(context, content);
    return TextButton(
      onPressed: onPressed,
      style:
          tsumugiButtonStyle(
            colors,
            foreground: foreground,
            background: background,
          ).copyWith(
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            visualDensity: VisualDensity.standard,
            tapTargetSize: _tapTargetSize(context),
          ),
      child: content,
    );
  }

  Widget _materialButton(BuildContext context, Widget content) {
    final scheme = Theme.of(context).colorScheme;
    final medium = size == AppButtonSize.medium;
    final child = medium && supporting != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              content,
              DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 12,
                  height: 16 / 12,
                  fontWeight: systemWeight(context, FontWeight.w400),
                ),
                child: supporting!,
              ),
            ],
          )
        : content;
    return _ButtonMotion(
      key: ValueKey(switch (variant) {
        AppButtonVariant.primary ||
        AppButtonVariant.secondary ||
        AppButtonVariant.destructive => FilledButton,
        AppButtonVariant.outlined => OutlinedButton,
        _ => TextButton,
      }),
      rest: const StadiumBorder(),
      pressed: _rounded(medium ? 12 : 8),
      builder: (states, motion) {
        final style = motion.copyWith(
          sizeVariant: medium
              ? ButtonSizeVariant.medium
              : ButtonSizeVariant.small,
        );
        // TextButton 没有 Expressive 变体，尺寸在主题里给出；这里只区分危险操作。
        Widget text([Color? color]) => TextButton(
          statesController: states,
          style: color == null
              ? style
              : style.merge(TextButton.styleFrom(foregroundColor: color)),
          onPressed: onPressed,
          child: child,
        );
        return switch (variant) {
          AppButtonVariant.primary => FilledButton(
            statesController: states,
            style: style,
            onPressed: onPressed,
            child: child,
          ),
          AppButtonVariant.destructive => FilledButton(
            statesController: states,
            style: style.merge(
              FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
            ),
            onPressed: onPressed,
            child: child,
          ),
          AppButtonVariant.secondary => FilledButton.tonal(
            statesController: states,
            style: style,
            onPressed: onPressed,
            child: child,
          ),
          AppButtonVariant.outlined => OutlinedButton(
            statesController: states,
            style: style,
            onPressed: onPressed,
            child: child,
          ),
          AppButtonVariant.text || AppButtonVariant.subtle => text(),
          AppButtonVariant.dangerText => text(scheme.error),
        };
      },
    );
  }
}
