import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

void main() {
  testWidgets('Fluent 下载列表使用历史行尺寸并限制进度条宽度', (tester) async {
    const source = 'com.example.download';
    final now = DateTime(2026, 12, 17);
    final items = [
      for (final title in ['下载中作品', '已下载作品'])
        DownloadItem(
          item: LibraryItem(
            sourceId: source,
            itemId: title,
            title: title,
            mediaType: MediaType.comic,
          ),
          detail: null,
          createdAt: now,
          updatedAt: now,
        ),
    ];
    final units = [
      for (final (index, item) in items.indexed)
        DownloadUnit(
          sourceId: source,
          itemId: item.itemId,
          unitId: 'c1',
          title: '第一话',
          groupName: '',
          index: 0,
          status: index == 0 ? DownloadStatus.running : DownloadStatus.done,
          completedFiles: index + 1,
          totalFiles: 2,
          bytes: 1024,
          errorCode: null,
          queueOrder: index,
          updatedAt: now,
        ),
    ];
    final app = AppHarness(
      FakeFactory(),
      style: AppPlatformStyle.fluent,
      overrides: [
        downloadItemsProvider.overrideWith((ref) => Stream.value(items)),
        allDownloadUnitsProvider.overrideWith((ref) => Stream.value(units)),
        downloadTotalBytesProvider.overrideWith((ref) async => 1024),
        downloadFreeBytesProvider.overrideWith((ref) async => 3072),
      ],
    );
    await app.pump(tester, size: const Size(1600, 800));
    app.router.go(MeRoutes.downloads);
    await tester.pumpAndSettle();

    for (final item in items) {
      final row = find.widgetWithText(FluentCardRow, item.item.title);
      final cover = find.descendant(of: row, matching: find.byType(CoverImage));
      expect(tester.widget<FluentCardRow>(row).listRow, isTrue);
      expect(tester.getSize(row).height, 68);
      expect(tester.getSize(cover), const Size(36, 48));
      expect(
        tester.getRect(find.text(item.item.title)).left -
            tester.getRect(cover).right,
        16,
      );
    }
    final bar = find.descendant(
      of: find.widgetWithText(FluentCardRow, '下载中作品'),
      matching: find.byType(FluentProgressBar),
    );
    expect(tester.getSize(bar).width, 360);
    for (final title in ['正在下载', '已下载']) {
      expect(find.widgetWithText(FluentGroupHeading, title), findsOneWidget);
    }
    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).width, lessThan(360));
    expect(tester.getSize(bar).width, greaterThan(0));
    final storage = find.byKey(const ValueKey('download-storage-overview'));
    expect(
      find.descendant(of: storage, matching: find.text('已占用 1.0 KB · 共 2 部')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: storage, matching: find.text('磁盘剩余 3.0 KB')),
      findsOneWidget,
    );
    final storageBar = find.descendant(
      of: storage,
      matching: find.byType(FluentProgressBar),
    );
    expect(tester.widget<FluentProgressBar>(storageBar).value, .25);
    await app.dispose(tester);
  });
}
