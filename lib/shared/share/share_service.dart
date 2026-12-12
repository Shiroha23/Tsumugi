import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

abstract interface class ShareService {
  Future<void> shareText(String text, {required Rect sharePositionOrigin});
}

final shareServiceProvider = Provider<ShareService>(
  (ref) => const _SharePlusService(),
);

class _SharePlusService implements ShareService {
  const _SharePlusService();

  @override
  Future<void> shareText(
    String text, {
    required Rect sharePositionOrigin,
  }) async {
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: sharePositionOrigin),
    );
  }
}
