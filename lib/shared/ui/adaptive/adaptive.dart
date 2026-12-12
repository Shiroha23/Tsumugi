import 'dart:ui' show SemanticsRole;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_tokens.dart';
import '../desktop_interaction.dart';
import 'app_icons.dart';
import 'app_platform_style.dart';
import 'apple_native.dart';
import 'tsumugi_styles.dart';

export 'app_icons.dart';
export 'app_platform_style.dart';

part 'app_button.dart';
part 'app_icon_button.dart';
part 'app_popups.dart';
part 'app_segmented.dart';
part 'app_slider.dart';
part 'app_switch.dart';
part 'app_text_field.dart';

double _controlTarget(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.fuchsia => 48,
      TargetPlatform.iOS => 44,
      _ => 36,
    };

Widget _withOpacity(bool enabled, Widget child) =>
    enabled ? child : Opacity(opacity: 0.4, child: child);

void _selectionFeedback(BuildContext context) {
  switch (Theme.of(context).platform) {
    case TargetPlatform.android:
      HapticFeedback.lightImpact();
    case TargetPlatform.iOS:
      HapticFeedback.selectionClick();
    default:
      break;
  }
}

/// Hooks a desktop list row into the shared sheet and context menu.
class AppRowActions extends StatelessWidget {
  const AppRowActions({
    super.key,
    required this.actions,
    required this.builder,
  });

  final List<AppDialogAction<VoidCallback>> actions;
  final Widget Function(VoidCallback? onLongPress) builder;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopPlatform(Theme.of(context).platform)) return builder(null);
    Future<void> show([Offset? position]) =>
        runAppActions(context: context, actions: actions, position: position);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) => show(details.globalPosition),
      child: DesktopFocusRing(child: builder(show)),
    );
  }
}
