import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_native_better/cupertino_native_better.dart' as n;
import 'package:cupertino_native_better/utils/native_context_menu.dart'
    show showNativeContextMenu;
import 'package:cupertino_native_better/utils/slice_bridge.dart'
    show CNSliceBridge, CNSliceGroup, CNSliverSliceGroup;
import 'package:cupertino_ui/cupertino_ui.dart' as c;
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        BoxParentData,
        RenderFractionalTranslation,
        RenderParagraph,
        RenderPhysicalShape,
        RenderProxyBox,
        RenderShiftedBox;
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart'
    show
        CustomSemanticsAction,
        SemanticsBinding,
        SemanticsConfiguration,
        SemanticsRole;
import 'package:flutter/services.dart';
import 'package:material_3_expressive/material_3_expressive.dart' as m3e;
import 'package:material_ui/material_ui.dart';

import '../../theme/app_tokens.dart';
import '../../theme/cupertino_tokens.dart';
import '../app_icons.dart';
import '../bold_text.dart';
import '../cupertino_layout.dart';
import '../cupertino_motion.dart';
import '../cupertino_pad.dart';
import '../fluent_control_motion.dart';
import '../fluent_layout.dart';
import '../platform_style.dart';
import '../system_symbols.dart';
import 'tsumugi_styles.dart';
import '../../../l10n/l10n.dart';

part 'app_button.dart';
part 'app_surfaces.dart';
part 'app_choices.dart';
part 'app_action_region.dart';
part 'app_icon_button.dart';
part 'app_navigation.dart';
part 'app_popups.dart';
part 'app_segmented.dart';
part 'app_selection_button.dart';
part 'app_slider.dart';
part 'app_switch.dart';
part 'app_text_field.dart';
part 'cupertino_bar_buttons.dart';
part 'cupertino_controls.dart';
part 'cupertino_form_sheet.dart';
part 'cupertino_glass.dart';
part 'cupertino_groups.dart';
part 'cupertino_native.dart';
part 'cupertino_popups.dart';
part 'cupertino_search_field.dart';
part 'cupertino_swipe.dart';
part 'cupertino_tab_bar.dart';
part 'fluent_menu_motion.dart';
part 'material_controls.dart';
part 'material_groups.dart';
part 'material_navigation.dart';
part 'material_progress.dart';

bool _material(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.material;
double _controlTarget(BuildContext context) =>
    switch (AppPlatformStyle.of(context)) {
      AppPlatformStyle.material || AppPlatformStyle.cupertino => 48,
      _ => 36,
    };

MaterialTapTargetSize _tapTargetSize(BuildContext context) =>
    _controlTarget(context) == 48
    ? MaterialTapTargetSize.padded
    : MaterialTapTargetSize.shrinkWrap;

Widget _withOpacity(bool enabled, Widget child) =>
    enabled ? child : Opacity(opacity: 0.4, child: child);

void _selectionFeedback(BuildContext context) {
  switch (AppPlatformStyle.of(context)) {
    case AppPlatformStyle.material:
      HapticFeedback.lightImpact();
    case AppPlatformStyle.cupertino:
      HapticFeedback.selectionClick();
    default:
      break;
  }
}

bool _cupertino(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;

bool _fluent(BuildContext context) =>
    AppPlatformStyle.of(context) == AppPlatformStyle.fluent;

/// WinUI 表单控件的 `Header`：正文字号、主文字色，在控件上方。[gap] 对 TextBox 与
/// ComboBox 为 8，对 ToggleSwitch 与 Slider 为 4（各控件的 `*TopHeaderMargin`）。
class AppFieldHeader extends StatelessWidget {
  const AppFieldHeader({
    super.key,
    required this.label,
    required this.child,
    this.gap = 8,
  });

  final double gap;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(label, style: f.FluentTheme.of(context).typography.body),
      ),
      SizedBox(height: gap),
      Semantics(label: label, child: child),
    ],
  );
}
