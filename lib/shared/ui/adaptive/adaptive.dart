import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../../theme/app_tokens.dart';
import 'tsumugi_styles.dart';

part 'app_button.dart';
part 'app_action_region.dart';
part 'app_icon_button.dart';
part 'app_navigation.dart';
part 'app_popups.dart';
part 'app_segmented.dart';
part 'app_selection_button.dart';
part 'app_slider.dart';
part 'app_switch.dart';
part 'app_text_field.dart';

double _controlTarget(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => 48,
      _ => 36,
    };

MaterialTapTargetSize _tapTargetSize(BuildContext context) =>
    _controlTarget(context) == 48
    ? MaterialTapTargetSize.padded
    : MaterialTapTargetSize.shrinkWrap;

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
