import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    this.borderRadius,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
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
      child: InkWell(
        excludeFromSemantics: true,
        enableFeedback: false,
        borderRadius: borderRadius,
        onTap: onTap,
        onLongPress: longPress == null ? null : handleLongPress,
        child: child,
      ),
    );
  }
}
