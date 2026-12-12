import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

class CoverAction extends StatelessWidget {
  const CoverAction({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.borderRadius,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 桌面右键：弹出与长按相同的操作（architecture §4.8「原生体验」）。
  final GestureTapUpCallback? onSecondaryTapUp;
  final Widget child;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final longPress = onLongPress;
    void handleLongPress() {
      final platform = Theme.of(context).platform;
      if (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS) {
        HapticFeedback.mediumImpact();
      }
      longPress!();
    }

    return Semantics(
      container: true,
      label: label,
      button: true,
      onTap: onTap,
      onLongPress: longPress == null ? null : handleLongPress,
      // 读屏只读上面的标签；桌面上 DesktopInkWell 提供悬停、焦点框与右键。
      child: ExcludeSemantics(
        child: DesktopInkWell(
          radius: borderRadius?.topLeft.x ?? 8,
          enableFeedback: false,
          onTap: onTap,
          onLongPress: longPress == null ? null : handleLongPress,
          onSecondaryTapUp: onSecondaryTapUp,
          child: child,
        ),
      ),
    );
  }
}
