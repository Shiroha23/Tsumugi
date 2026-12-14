import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// flutter_test 的 byTooltip 仍检测 SDK 内置的 Tooltip，无法识别
/// material_ui 中排除了重复语义的提示。直接核对实际的提示文字。
Finder findTooltip(String message) => find.byWidgetPredicate(
  (widget) =>
      widget is Tooltip &&
      (widget.message ?? widget.richMessage?.toPlainText()) == message,
  description: 'Tooltip "$message"',
);
