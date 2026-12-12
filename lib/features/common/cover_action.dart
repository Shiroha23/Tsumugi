import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/adaptive/ios_page.dart';
import '../../shared/ui/desktop_interaction.dart';
import '../../sources/registry/providers.dart';

String watchCoverSourceName(WidgetRef ref, String sourceId) =>
    ref.watch(
      installedSourcesProvider().select(
        (sources) => sources.value
            ?.where((source) => source.id == sourceId)
            .firstOrNull
            ?.name,
      ),
    ) ??
    '未知源';

/// iOS 长按预览菜单 / 操作表中的一项。
typedef CoverMenuItem = ({
  String label,
  bool destructive,
  VoidCallback onPressed,
});

class CoverAction extends StatelessWidget {
  const CoverAction({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.longPressLabel,
    this.destructive = false,
    this.menuItems = const [],
    this.onSecondaryTapUp,
    this.borderRadius,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? longPressLabel;
  final bool destructive;

  /// iOS 上长按预览菜单（或操作表）列出的多项操作；为空时只有 [longPressLabel] 一项。
  final List<CoverMenuItem> menuItems;

  /// 桌面右键：弹出与长按相同的操作（architecture §4.8「原生体验」）。
  final GestureTapUpCallback? onSecondaryTapUp;
  final Widget child;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final longPress = onLongPress;
    final ios = isIosInterface(context);
    final List<CoverMenuItem> items = menuItems.isNotEmpty
        ? menuItems
        : [
            if (longPress != null && longPressLabel != null)
              (
                label: longPressLabel!,
                destructive: destructive,
                onPressed: longPress,
              ),
          ];
    final preview =
        ios && longPress != null && !MediaQuery.disableAnimationsOf(context);
    void handleLongPress() {
      final platform = Theme.of(context).platform;
      if (ios) {
        HapticFeedback.lightImpact();
      } else if (platform == TargetPlatform.android) {
        HapticFeedback.mediumImpact();
      }
      if (ios) {
        showAppActionSheet<CoverMenuItem>(
          context: context,
          actions: [
            for (final item in items)
              AppDialogAction(
                label: item.label,
                isDestructive: item.destructive,
                onPressed: () => item,
              ),
          ],
        ).then((chosen) {
          if (context.mounted) chosen?.onPressed();
        });
      } else {
        longPress!();
      }
    }

    final desktop = !ios && isDesktopPlatform(Theme.of(context).platform);
    final tile = desktop
        ? ExcludeSemantics(
            child: DesktopInkWell(
              radius: borderRadius?.topLeft.x ?? 8,
              enableFeedback: false,
              onTap: onTap,
              onLongPress: longPress == null ? null : handleLongPress,
              onSecondaryTapUp: onSecondaryTapUp,
              child: child,
            ),
          )
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              excludeFromSemantics: true,
              enableFeedback: false,
              borderRadius: borderRadius,
              onTap: onTap,
              onLongPress: longPress == null || preview
                  ? null
                  : handleLongPress,
              child: child,
            ),
          );
    return Semantics(
      container: true,
      label: label,
      button: true,
      onTap: onTap,
      onLongPress: longPress == null ? null : handleLongPress,
      child: preview
          ? LayoutBuilder(
              builder: (context, constraints) {
                var didVibrate = false;
                return CupertinoContextMenu.builder(
                  actions: [
                    for (final item in items)
                      Builder(
                        builder: (menuContext) => CupertinoContextMenuAction(
                          isDestructiveAction: item.destructive,
                          trailingIcon: item.destructive
                              ? CupertinoIcons.trash
                              : item.label == '分享'
                              ? CupertinoIcons.share
                              : CupertinoIcons.doc_text,
                          onPressed: () {
                            Navigator.of(menuContext).pop();
                            item.onPressed();
                          },
                          child: Text(item.label),
                        ),
                      ),
                  ],
                  builder: (context, animation) {
                    if (animation.value == 0) {
                      didVibrate = false;
                      return tile;
                    }
                    if (!didVibrate &&
                        animation.status == AnimationStatus.forward &&
                        animation.value >=
                            CupertinoContextMenu.animationOpensAt) {
                      didVibrate = true;
                      HapticFeedback.lightImpact();
                    }
                    return ClipRRect(
                      borderRadius: borderRadius ?? BorderRadius.circular(8),
                      child: ColoredBox(
                        color: Theme.of(context).colorScheme.surface,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: SizedBox(
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            )
          : tile,
    );
  }
}
