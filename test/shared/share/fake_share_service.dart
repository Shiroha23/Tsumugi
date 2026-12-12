import 'dart:ui';

import 'package:tsumugi/shared/share/share_service.dart';

class FakeShareService implements ShareService {
  final calls = <({String text, Rect origin})>[];

  @override
  Future<void> shareText(
    String text, {
    required Rect sharePositionOrigin,
  }) async {
    calls.add((text: text, origin: sharePositionOrigin));
  }
}
