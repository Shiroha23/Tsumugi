import 'dart:ui' show PointerDeviceKind;

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/library/history_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/shared/history/providers.dart';
import 'package:tsumugi/shared/image/source_image.dart';
import 'package:tsumugi/shared/library/library_item.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/model/common.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

Future<AppHarness> _openHistory(WidgetTester tester, {int count = 1}) async {
  final app = AppHarness(
    FakeFactory(FakeSource.new),
    style: AppPlatformStyle.fluent,
    overrides: [
      recentHistoryProvider().overrideWith(
        (ref) => Stream.value([
          for (var i = 0; i < count; i++)
            ItemProgress(
              item: LibraryItem(
                sourceId: 'com.example.history',
                itemId: 'book-$i',
                title: '作品 $i',
                mediaType: MediaType.comic,
              ),
              unitId: 'chapter',
              unitTitle: '第一话',
              updatedAt: DateTime(2026, 12, 16, 9, 5),
            ),
        ]),
      ),
    ],
  );
  await app.pump(tester, size: const Size(1600, 800));
  app.router.go(MeRoutes.history);
  await tester.pumpAndSettle();
  return app;
}

TextStyle? _renderedTextStyle(WidgetTester tester, Finder text) => tester
    .widget<RichText>(
      find.descendant(of: text, matching: find.byType(RichText)),
    )
    .text
    .style;

void main() {
  testWidgets('Fluent 历史行使用规定尺寸、Caption 和常显删除按钮', (tester) async {
    final app = await _openHistory(tester);
    try {
      final row = find.byType(FluentCardRow);
      final cover = find.descendant(of: row, matching: find.byType(CoverImage));
      final title = find.text('作品 0');
      final time = find.text('09:05');
      final theme = f.FluentTheme.of(tester.element(time));
      final timeStyle = _renderedTextStyle(tester, time);
      final heading = tester.widget<FluentGroupHeading>(
        find.byType(FluentGroupHeading),
      );
      final headingStyle = _renderedTextStyle(tester, find.text(heading.title));
      expect(headingStyle?.fontSize, 14);
      expect(headingStyle?.fontWeight, FontWeight.w600);
      expect(headingStyle?.color, theme.resources.textFillColorPrimary);
      expect(tester.getSize(row).height, 68);
      expect(tester.getSize(cover), const Size.square(48));
      final clip = find.descendant(of: cover, matching: find.byType(ClipRRect));
      expect(
        tester.widget<ClipRRect>(clip).borderRadius,
        BorderRadius.circular(4),
      );
      // 1 px border + 16 px horizontal padding; the 48 px cover is centred in 68.
      expect(tester.getRect(cover).left - tester.getRect(row).left, 17);
      expect(tester.getRect(cover).top - tester.getRect(row).top, 10);
      expect(tester.getRect(title).left - tester.getRect(cover).right, 16);
      expect(timeStyle?.fontSize, 12);
      expect(timeStyle?.height, 16 / 12);
      expect(timeStyle?.color, theme.resources.textFillColorSecondary);

      final remove = find.descendant(
        of: row,
        matching: find.byType(f.IconButton),
      );
      final slot = tester.getRect(remove);
      expect(slot.size, const Size.square(32));
      expect(remove.hitTestable(), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(cover));
      await tester.pump();
      expect(remove.hitTestable(), findsOneWidget);
      expect(tester.getRect(remove), slot);
      await mouse.removePointer();
      await tester.pump();
      expect(remove.hitTestable(), findsOneWidget);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('Fluent 历史页清除全部使用默认文字和图标色并保留确认框', (tester) async {
    final app = await _openHistory(tester);
    try {
      final label = find.text('清除全部');
      final button = find.widgetWithText(AppButton, '清除全部');
      final icon = find.descendant(of: button, matching: find.byType(Icon));
      final resources = f.FluentTheme.of(tester.element(label)).resources;
      expect(
        _renderedTextStyle(tester, label)?.color,
        resources.textFillColorPrimary,
      );
      expect(
        tester.widget<Icon>(icon).color ??
            IconTheme.of(tester.element(icon)).color,
        resources.textFillColorPrimary,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(f.ContentDialog, '清空历史'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('作品 0'), findsOneWidget);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('Fluent 历史列表在 1600 宽窗口下左对齐限宽且滚动条留在右侧', (tester) async {
    final app = await _openHistory(tester, count: 24);
    try {
      final page = find.byType(HistoryPage);
      final heading = find.descendant(of: page, matching: find.text('历史'));
      final list = find.descendant(
        of: page,
        matching: find.byType(CustomScrollView),
      );
      final scrollbar = find.descendant(
        of: list,
        matching: find.byType(f.Scrollbar),
      );
      final firstRow = find.widgetWithText(FluentCardRow, '作品 0');
      final rowBounds = tester.getRect(firstRow);
      final listBounds = tester.getRect(list);
      expect(rowBounds.width, 1000);
      expect(rowBounds.left, tester.getRect(heading).left);
      // 页面内边距在滚动区域里面（docs/design/windows.md §7「滚动」）。
      expect(rowBounds.left, listBounds.left + 24);
      expect(tester.getRect(scrollbar).right, listBounds.right);
      expect(listBounds.right, greaterThan(rowBounds.right));
    } finally {
      await app.dispose(tester);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
