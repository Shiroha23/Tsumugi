import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/common/detail/media_detail_provider.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/runtime/source_runtime.dart';
import 'package:tsumugi/sources/source.dart';

import '../../../sources/runtime/runtime_support.dart';

void main() {
  test('详情加载失败不自动重试，手动失效后重新加载一次', () {
    fakeAsync((clock) {
      const sourceId = 'com.example.detail';
      const failure = SourceException(SourceErrorCode.network);
      var detailCalls = 0;
      final source = FakeSource(
        SourceManifest.fromJson(
          jsonDecode(fakeManifestJson(sourceId)) as Map<String, dynamic>,
        ),
        onDetail: (_) async {
          detailCalls++;
          throw failure;
        },
      );
      final container = ProviderContainer(
        overrides: [
          sourceInstanceProvider(sourceId).overrideWith((ref) => source),
        ],
      );
      final provider = mediaDetailProvider(sourceId, '/items/1');
      try {
        final subscription = container.listen(provider, (_, _) {});

        clock.elapse(const Duration(seconds: 2));
        expect(detailCalls, 1);
        expect(subscription.read().error, same(failure));
        expect(subscription.read().isLoading, isFalse);

        container.invalidate(provider);
        clock.elapse(const Duration(seconds: 2));
        expect(detailCalls, 2);
        expect(subscription.read().error, same(failure));
        expect(subscription.read().isLoading, isFalse);
      } finally {
        container.dispose();
      }
    });
  });
}
