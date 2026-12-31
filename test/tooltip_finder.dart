import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/common/cupertino_media_controls.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';

/// flutter_test 的 byTooltip 仍检测 SDK 内置的 Tooltip，无法识别
/// material_ui 中排除了重复语义的提示。直接核对实际的提示文字。
Finder findTooltip(String message) => find.byWidgetPredicate(
  (widget) =>
      widget is f.Tooltip && widget.message == message ||
      widget is Tooltip &&
          (widget.message ?? widget.richMessage?.toPlainText()) == message ||
      // iOS 没有悬停提示，按读屏名称找浮动控件与表单按钮。
      widget is CupertinoControlButton && widget.label == message ||
      widget is CupertinoSheetButton && widget.label == message,
  description: 'Tooltip "$message"',
);

/// 详情页的操作：安卓是图标按钮，其他平台是带文字的按钮。
Finder findAction(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is AppIconButton && widget.label == label ||
      widget is CupertinoRoundButton && widget.label == label ||
      widget is AppButton &&
          widget.child is Text &&
          (widget.child as Text).data == label,
  description: 'action "$label"',
);
