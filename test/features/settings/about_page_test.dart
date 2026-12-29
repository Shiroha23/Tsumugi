import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/about/about_page.dart';
import 'package:tsumugi/features/settings/about/fluent_licenses_page.dart';
import 'package:tsumugi/features/settings/about/native_licenses.dart';
import 'package:tsumugi/shared/webview/open_in_browser.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

import '../../sources/runtime/runtime_support.dart';
import '../../tooltip_finder.dart';
import '../app_harness.dart';
import '../../support/l10n.dart';

/// 直接从仓库的 `assets/` 读取，验证引用的许可证文件确实存在。
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  group('native licenses', () {
    test('每个引用的许可证文件都存在，且没有未引用的文件', () {
      final referenced = {for (final c in nativeComponents) ...c.licenseFiles};
      final onDisk = Directory('assets/licenses')
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      expect(referenced.difference(onDisk), isEmpty, reason: '缺少的文件');
      expect(onDisk.difference(referenced), isEmpty, reason: '未引用的文件');
    });

    test('名称唯一，每个组件至少在一个平台随包', () {
      final names = nativeComponents.map((c) => c.name).toList();
      expect(names.toSet(), hasLength(names.length));
      for (final c in nativeComponents) {
        expect(c.versions, isNotEmpty, reason: c.name);
        expect(c.licenseFiles.isNotEmpty || c.note != null, isTrue);
      }
    });

    test('只对收进源码包的组件声称源码随 Release 发布', () async {
      for (final c in nativeComponents) {
        expect(c.versions.keys, containsAll(c.bundledSources), reason: c.name);
      }
      final entries = await nativeLicenseEntries(
        _DiskBundle(),
        TargetPlatform.windows,
        zh,
      ).toList();
      String header(String name) => entries
          .firstWhere((e) => e.packages.contains(name))
          .paragraphs
          .first
          .text;
      const claim = '源码收在 Release';
      expect(header('mpv (libmpv)'), contains(claim));
      expect(header('libplacebo'), contains(claim));
      expect(header('libass'), contains(claim));
      for (final name in [
        'ANGLE',
        'Microsoft Edge WebView2 SDK (WebView2Loader.dll)',
        'mingw-w64 runtime',
      ]) {
        expect(header(name), isNot(contains(claim)), reason: name);
      }
    });

    test('源码清单不再收 media_kit 旧版 iOS 原生库的构建仓库与组件', () {
      final rows = File('tool/release/native_sources.tsv')
          .readAsLinesSync()
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .map((l) => l.split('\t'))
          .toList();
      expect(rows.where((r) => r[4].contains('libmpv-darwin-build')), isEmpty);
      expect(
        rows.where((r) => ['uchardet', 'libxml2', 'Mbed TLS'].contains(r[1])),
        isEmpty,
      );
    });

    test('源码清单不收没有许可证的 Windows 构建仓库', () {
      final rows = File('tool/release/native_sources.tsv')
          .readAsLinesSync()
          .where((l) => l.isNotEmpty && !l.startsWith('#'));
      expect(
        rows.where((r) => r.contains('libmpv-win32-video-build')),
        isEmpty,
      );
    });

    test('THIRD_PARTY_NOTICES.md 列出了每个原生组件', () {
      final notices = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
      for (final c in nativeComponents) {
        expect(notices, contains(c.name), reason: c.name);
      }
    });

    test('material_3_expressive 的 NOTICE 与锁定版本一致，且只在控件层引用', () async {
      final version =
          RegExp(
            r'^  material_3_expressive: (\d+\.\d+\.\d+)$',
            multiLine: true,
          ).firstMatch(
            File('pubspec.yaml').readAsStringSync().replaceAll('\r', ''),
          );
      expect(version, isNotNull, reason: '必须锁定精确版本');
      final entry = nativeComponents.singleWhere(
        (c) => c.name == 'material_3_expressive',
      );
      expect(entry.versions.values.toSet(), {version!.group(1)});
      final text = await nativeLicenseEntries(
        _DiskBundle(),
        TargetPlatform.android,
        zh,
      ).firstWhere((e) => e.packages.contains('material_3_expressive'));
      expect(
        text.paragraphs.map((p) => p.text).join('\n'),
        allOf(contains('Android Open Source Project'), contains('Apache')),
      );

      final users = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where(
            (f) =>
                f.readAsStringSync().contains('package:material_3_expressive/'),
          )
          .map((f) => f.path.replaceAll('\\', '/'));
      expect(users, isNotEmpty);
      expect(users, everyElement(startsWith('lib/shared/ui/adaptive/')));
    });

    test('按平台生成许可证条目', () async {
      final bundle = _DiskBundle();
      for (final platform in [
        TargetPlatform.windows,
        TargetPlatform.android,
        TargetPlatform.iOS,
      ]) {
        final entries = await nativeLicenseEntries(
          bundle,
          platform,
          zh,
        ).toList();
        final names = entries.expand((e) => e.packages).toSet();
        expect(names, containsAll(['Tsumugi', 'mpv (libmpv)', 'FFmpeg']));
        final ffmpeg = entries.firstWhere((e) => e.packages.contains('FFmpeg'));
        final text = ffmpeg.paragraphs.map((p) => p.text).join('\n');
        expect(text, contains('LGPL-3.0-or-later'));
        expect(text, contains('GNU LESSER GENERAL PUBLIC LICENSE'));
      }
      final android = await nativeLicenseEntries(
        bundle,
        TargetPlatform.android,
        zh,
      ).expand((e) => e.packages).toList();
      expect(android, contains('media-kit-android-helper'));
      expect(android, isNot(contains('ANGLE')));
      final windows = await nativeLicenseEntries(
        bundle,
        TargetPlatform.windows,
        zh,
      ).expand((e) => e.packages).toList();
      expect(windows, containsAll(['ANGLE', 'libplacebo']));
      expect(windows, isNot(contains('uchardet')));
      expect(windows, isNot(contains('media-kit-android-helper')));
      final ios = await nativeLicenseEntries(
        bundle,
        TargetPlatform.iOS,
        zh,
      ).expand((e) => e.packages).toList();
      expect(ios, containsAll(['libplacebo', 'libass', 'dav1d']));
      expect(ios, isNot(contains('ANGLE')));
      expect(ios, isNot(contains('media-kit-android-helper')));
    });
  });

  testWidgets('Fluent 关于页使用 40px 共用应用标志', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVersionProvider.overrideWith((ref) async => '1.2.3')],
        child: const AppPlatformStyleScope(
          style: AppPlatformStyle.fluent,
          child: f.FluentApp(home: AboutPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mark = find.byType(FluentAppMark);
    expect(tester.getSize(mark), const Size.square(40));
    final text = tester.widget<Text>(find.text('T'));
    expect(text.style?.color, Colors.white);
    expect(text.style?.fontWeight, FontWeight.bold);
    final box =
        tester
                .widget<Container>(
                  find.descendant(of: mark, matching: find.byType(Container)),
                )
                .decoration!
            as BoxDecoration;
    expect(box.borderRadius, BorderRadius.circular(8));
    final theme = f.FluentTheme.of(tester.element(mark));
    expect(box.color, theme.accentColor.defaultBrushFor(theme.brightness));
  });

  group('AboutPage', () {
    Future<void> pump(WidgetTester tester, {bool fluent = false}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appVersionProvider.overrideWith((ref) async => '1.2.3+4'),
          ],
          child: fluent
              ? const AppPlatformStyleScope(
                  style: AppPlatformStyle.fluent,
                  child: f.FluentApp(home: AboutPage()),
                )
              : const AppPlatformStyleScope(
                  style: AppPlatformStyle.cupertino,
                  child: MaterialApp(home: AboutPage()),
                ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('iOS 显示版本与 GPL-3.0 声明', (tester) async {
      await pump(tester);
      expect(find.text('版本 1.2.3+4'), findsOneWidget);
      expect(find.textContaining('GPL-3.0-or-later'), findsOneWidget);
    });

    testWidgets('Fluent 复制源码地址并显示浮动提示', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(tester, fluent: true);
      await tester.tap(find.text('源码仓库'));
      await tester.pumpAndSettle();
      expect(copied, sourceRepositoryUrl);
      final message = find.text('已复制');
      expect(message, findsOneWidget);
      expect(
        find.ancestor(of: message, matching: find.byType(f.FlyoutContent)),
        findsOneWidget,
      );
    });

    for (final style in [
      AppPlatformStyle.material,
      AppPlatformStyle.cupertino,
    ]) {
      testWidgets('${style.name}：链接用浏览器打开，失败时改为复制', (tester) async {
        final opened = <Uri>[];
        var fail = false;
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final app = AppHarness(
          FakeFactory(),
          style: style,
          overrides: [
            appVersionProvider.overrideWith((ref) async => '1.2.3+4'),
            openInBrowserProvider.overrideWithValue((uri) async {
              if (fail) throw PlatformException(code: 'none');
              opened.add(uri);
            }),
          ],
        );
        app.router.go(MeRoutes.about);
        await app.pump(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('源码仓库'));
        await tester.pumpAndSettle();
        expect(opened, [Uri.parse(sourceRepositoryUrl)]);
        expect(copied, isNull);
        fail = true;
        await tester.tap(find.textContaining('原生组件源码包'));
        await tester.pumpAndSettle();
        expect(copied, releasesUrl);
        expect(find.text('无法打开浏览器，已复制链接'), findsOneWidget);
        // iOS 没有提示条，写在这一行里。
        expect(
          find.byType(SnackBar),
          style == AppPlatformStyle.cupertino ? findsNothing : findsOneWidget,
        );
        await app.dispose(tester);
      });
    }

    testWidgets('安卓第三方许可证：列表、筛选与全文', (tester) async {
      LicenseRegistry.reset();
      addTearDown(LicenseRegistry.reset);
      LicenseRegistry.addLicense(
        () => Stream.fromIterable(const [
          LicenseEntryWithLineBreaks([
            'example_widgets',
          ], 'Copyright A\n\nbody one'),
          LicenseEntryWithLineBreaks([
            'example_widgets',
            'example_http',
          ], 'Copyright B'),
        ]),
      );
      final app = AppHarness(FakeFactory(), style: AppPlatformStyle.material);
      app.router.go(MeRoutes.about);
      await app.pump(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('第三方许可证'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.licenses);
      expect(find.byType(LicensePage), findsNothing);
      expect(
        tester.getSize(find.widgetWithText(AppListTile, 'example_http')).height,
        56,
      );
      await tester.tap(findTooltip('筛选'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('licenses-filter')),
        'HTTP',
      );
      await tester.pumpAndSettle();
      expect(find.text('example_widgets'), findsNothing);
      expect(find.text('example_http'), findsOneWidget);
      // 关闭筛选后恢复全部。
      await tester.tap(findTooltip('关闭筛选'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('example_widgets'));
      await tester.pumpAndSettle();
      expect(find.text('2 条许可证'), findsOneWidget);
      expect(find.text('body one'), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
      await app.dispose(tester);
    });

    testWidgets('iOS 第三方许可证：条数、筛选与全文', (tester) async {
      LicenseRegistry.reset();
      addTearDown(LicenseRegistry.reset);
      LicenseRegistry.addLicense(
        () => Stream.fromIterable(const [
          LicenseEntryWithLineBreaks(['example_widgets'], 'body one'),
          LicenseEntryWithLineBreaks([
            'example_widgets',
            'example_http',
          ], 'Copyright B'),
        ]),
      );
      final app = AppHarness(FakeFactory(), style: AppPlatformStyle.cupertino);
      app.router.go(MeRoutes.about);
      await app.pump(tester);
      await tester.tap(find.text('第三方许可证'));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.path, MeRoutes.licenses);
      expect(find.text('1 条'), findsOneWidget);
      expect(find.text('2 条'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('licenses-filter')),
        'WIDGETS',
      );
      await tester.pumpAndSettle();
      expect(find.text('example_http'), findsNothing);
      await tester.tap(find.text('example_widgets'));
      await tester.pumpAndSettle();
      expect(find.text('body one'), findsOneWidget);
      await app.dispose(tester);
    });

    testWidgets('Fluent 第三方许可证是应用内页面：列表、筛选与全文', (tester) async {
      LicenseRegistry.reset();
      addTearDown(LicenseRegistry.reset);
      LicenseRegistry.addLicense(
        () => Stream.fromIterable(const [
          LicenseEntryWithLineBreaks([
            'example_widgets',
          ], 'Copyright A\n\nbody one'),
          LicenseEntryWithLineBreaks([
            'example_widgets',
            'example_http',
          ], 'Copyright B'),
        ]),
      );
      final router = GoRouter(
        initialLocation: MeRoutes.about,
        routes: [
          GoRoute(
            path: '/me',
            builder: (_, _) => const SizedBox(),
            routes: [
              GoRoute(
                path: MeRoutes.aboutPattern,
                builder: (_, _) => const AboutPage(),
                routes: [
                  GoRoute(
                    path: MeRoutes.licensesPattern,
                    builder: (_, _) => const FluentLicensesPage(),
                    routes: [
                      GoRoute(
                        path: MeRoutes.licensePattern,
                        builder: (_, state) => FluentLicenseDetailPage(
                          package: state.pathParameters['package']!,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appVersionProvider.overrideWith((ref) async => '1.2.3+4'),
          ],
          child: AppPlatformStyleScope(
            style: AppPlatformStyle.fluent,
            child: f.FluentApp.router(routerConfig: router),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('第三方许可证'),
        matching: find.byType(FluentCardRow),
      );
      expect(
        find.descendant(
          of: row,
          matching: find.byIcon(f.WindowsIcons.chevron_right),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('第三方许可证'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, MeRoutes.licenses);
      expect(find.byType(LicensePage), findsNothing);
      expect(find.text('2 条'), findsOneWidget);
      expect(find.text('1 条'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('licenses-filter')),
        'HTTP',
      );
      await tester.pump();
      expect(find.text('example_widgets'), findsNothing);
      expect(find.text('example_http'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('licenses-filter')), '');
      await tester.pump();

      await tester.tap(find.text('example_widgets'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, MeRoutes.license('example_widgets'));
      expect(find.text('2 条许可证'), findsOneWidget);
      expect(find.text('body one'), findsOneWidget);
      expect(find.text('Copyright B'), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
    });
  });
}
