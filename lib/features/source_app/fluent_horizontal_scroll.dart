import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

class FluentHorizontalScroll extends StatelessWidget {
  const FluentHorizontalScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        scrollbars: false,
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: child,
    );
  }
}
