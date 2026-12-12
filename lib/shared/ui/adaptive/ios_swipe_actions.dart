import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_tokens.dart';
import 'adaptive.dart';
import 'ios_page.dart';

class IosRowAction {
  const IosRowAction(
    this.label,
    this.onPressed, {
    this.destructive = false,
    this.icon,
  });

  final String label;
  final VoidCallback onPressed;
  final bool destructive;
  final IconData? icon;

  static Future<void> showMenu(
    BuildContext context,
    List<IosRowAction> actions, {
    String? title,
  }) async {
    final box = context.findRenderObject();
    final selected = await showAppActionSheet<IosRowAction>(
      context: context,
      title: title == null ? null : Text(title),
      anchorRect: box is RenderBox && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null,
      actions: [
        for (final action in actions)
          AppDialogAction(
            label: action.label,
            icon: action.icon,
            isDestructive: action.destructive,
            onPressed: () => action,
          ),
      ],
    );
    if (context.mounted) selected?.onPressed();
  }
}

/// Reveals trailing buttons without committing an action when the drag ends.
class IosSwipeActions extends StatefulWidget {
  const IosSwipeActions({
    super.key,
    required this.actions,
    required this.child,
    this.menuTitle,
  });

  final List<IosRowAction> actions;
  final Widget child;
  final String? menuTitle;

  @override
  State<IosSwipeActions> createState() => _IosSwipeActionsState();
}

class _IosSwipeActionsState extends State<IosSwipeActions> {
  static const _buttonWidth = 90.0;
  static const _threshold = 34.0;
  double _revealed = 0;
  bool _dragging = false;
  bool _vibrated = false;

  void _settle(double width) => setState(() {
    _dragging = false;
    _revealed = width;
  });

  @override
  Widget build(BuildContext context) {
    if (!isIosInterface(context) || widget.actions.isEmpty) return widget.child;
    final colors = AppColors.of(context);
    final tray = [
      ...widget.actions.where((action) => action.destructive),
      ...widget.actions.where((action) => !action.destructive),
    ];
    final direction = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    void showMenu() {
      HapticFeedback.lightImpact();
      IosRowAction.showMenu(context, widget.actions, title: widget.menuTitle);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          _buttonWidth * widget.actions.length,
          math.max(0.0, constraints.maxWidth - 44),
        );
        final offset = math.min(_revealed, width);
        return Stack(
          children: [
            if (offset > 0)
              PositionedDirectional(
                end: 0,
                width: width,
                top: 0,
                bottom: 0,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final action in tray)
                        ColoredBox(
                          color: action.destructive
                              ? Theme.of(context).colorScheme.error
                              : colors.selected,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            foregroundColor: action.destructive
                                ? Theme.of(context).colorScheme.onError
                                : colors.text,
                            onPressed: () {
                              _settle(0);
                              action.onPressed();
                            },
                            child: SizedBox(
                              width: _buttonWidth - 12,
                              child: Text(
                                action.label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            TweenAnimationBuilder<double>(
              tween: Tween(end: offset),
              duration: _dragging || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              builder: (context, value, child) => Transform.translate(
                offset: Offset(direction * value, 0),
                child: child,
              ),
              child: Material(
                color: iosGroupSurface(context),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: showMenu,
                  onHorizontalDragStart: (_) {
                    _dragging = true;
                    _vibrated = offset >= _threshold;
                  },
                  onHorizontalDragUpdate: (details) {
                    final next = (_revealed + direction * details.delta.dx)
                        .clamp(0.0, width);
                    if (!_vibrated && next >= _threshold) {
                      _vibrated = true;
                      HapticFeedback.lightImpact();
                    }
                    setState(() => _revealed = next);
                  },
                  onHorizontalDragEnd: (_) =>
                      _settle(_revealed >= _threshold ? width : 0),
                  onHorizontalDragCancel: () => _settle(0),
                  child: Stack(
                    children: [
                      widget.child,
                      if (offset > 0)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _settle(0),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
