import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/app/theme.dart';
import 'package:tsumugi/core/storage/app_database.dart';
import 'package:tsumugi/features/sources/source_settings_dialog.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/registry/source_registry.dart';

import '../../core/storage/test_database.dart';

void main() {
  testWidgets('Fluent 源设置：三种字段同一种标题（正文、间距 8），开关右侧写开 / 关', (tester) async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final source = (await tester.runAsync(
      () => SourceRegistry(db).importText(
        File('test/fixtures/sources/settings_comic.json').readAsStringSync(),
      ),
    ))!;
    late BuildContext ctx;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(
            theme: buildFluentTheme(Brightness.light, null, false),
            builder: (context, child) => Theme(
              data: buildTheme(
                Brightness.light,
                style: AppPlatformStyle.fluent,
              ),
              child: child!,
            ),
            home: Builder(
              builder: (c) {
                ctx = c;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    showSourceSettingsDialog(ctx, source);
    await tester.pumpAndSettle();

    final body = f.FluentTheme.of(ctx).typography.body!;
    for (final label in ['画质', '高清封面', '镜像路径']) {
      final style = tester.widget<Text>(find.text(label)).style;
      expect(style?.fontSize, body.fontSize, reason: label);
      expect(style?.fontWeight, body.fontWeight, reason: label);
    }
    final header = tester.getRect(find.text('镜像路径'));
    final box = tester.getRect(find.byType(f.TextBox));
    expect(box.top - header.bottom, 8);
    expect(find.byType(f.ListTile), findsNothing);

    expect(find.text('开'), findsOneWidget);
    await tester.tap(find.byType(f.ToggleSwitch));
    await tester.pumpAndSettle();
    expect(find.text('关'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
