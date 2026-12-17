import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/features/me/me_page.dart';
import 'package:tsumugi/features/me/me_routes.dart';
import 'package:tsumugi/features/settings/video_settings_page.dart';
import 'package:tsumugi/shared/download/providers.dart';
import 'package:tsumugi/shared/media_session/media_session.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/video/video_settings.dart';

class _Session extends NoopMediaSessionController {
  int permissionRequests = 0;

  @override
  Future<void> requestNotificationPermission() async => permissionRequests++;
}

void main() {
  for (final platform in TargetPlatform.values) {
    testWidgets('「我的」的视频入口在 $platform 上按平台显示', (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const MePage()),
          GoRoute(
            path: MeRoutes.video,
            builder: (_, _) => const VideoSettingsPage(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadTotalBytesProvider.overrideWith((ref) async => 0),
            allDownloadUnitsProvider.overrideWith((ref) => Stream.value([])),
            videoSettingsStoreProvider.overrideWithValue(
              MemoryVideoSettingsStore(),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(platform: platform),
            localizationsDelegates: const [f.FluentLocalizations.delegate],
            builder: (_, child) => platform == TargetPlatform.windows
                ? f.FluentTheme(data: f.FluentThemeData(), child: child!)
                : child!,
          ),
        ),
      );
      final entry = find.widgetWithText(AppListTile, '视频');
      if (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS ||
          platform == TargetPlatform.windows) {
        expect(entry, findsOneWidget);
        expect(
          find.descendant(
            of: entry,
            matching: find.byIcon(switch (platform) {
              TargetPlatform.android => Icons.smart_display_rounded,
              TargetPlatform.windows => f.WindowsIcons.video,
              _ => Icons.smart_display_outlined,
            }),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(entry).dy,
          lessThan(tester.getTopLeft(find.text('WebDAV 同步')).dy),
        );
        if (platform == TargetPlatform.windows) {
          expect(find.text('后台播放'), findsOneWidget);
          expect(find.text('历史和下载可从左侧导航打开。'), findsNothing);
          final positions = [
            for (final title in ['外观', '视频', 'WebDAV 同步', '关于 Tsumugi'])
              tester.getTopLeft(find.text(title)).dy,
          ];
          expect(positions, orderedEquals([...positions]..sort()));
        }
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(find.byType(VideoSettingsPage), findsOneWidget);
        expect(router.state.uri.path, MeRoutes.video);
      } else {
        expect(entry, findsNothing);
      }
    });
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('$platform 读取并保存开关，按平台请求通知权限', (tester) async {
      final store = MemoryVideoSettingsStore(
        const VideoSettings(backgroundPlayback: true),
      );
      final session = _Session();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            videoSettingsStoreProvider.overrideWithValue(store),
            mediaSessionControllerProvider.overrideWithValue(session),
          ],
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: const VideoSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(AppSwitchTile, '后台继续播放');
      expect(tester.widget<AppSwitchTile>(tile).value, isTrue);
      expect(session.permissionRequests, 0);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect((await store.load()).backgroundPlayback, isFalse);
      expect(session.permissionRequests, 0);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect((await store.load()).backgroundPlayback, isTrue);
      expect(
        session.permissionRequests,
        platform == TargetPlatform.android ? 1 : 0,
      );
    });
  }

  testWidgets('Windows 上后台播放只显示说明，没有开关，也不改保存的设置', (tester) async {
    final store = MemoryVideoSettingsStore(
      const VideoSettings(backgroundPlayback: false),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [videoSettingsStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          localizationsDelegates: const [f.FluentLocalizations.delegate],
          builder: (_, child) =>
              f.FluentTheme(data: f.FluentThemeData(), child: child!),
          home: const VideoSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('后台继续播放'), findsOneWidget);
    expect(find.text('在 Windows 上，窗口最小化或切到其他应用时始终继续播放。'), findsOneWidget);
    expect(find.byType(AppSwitch), findsNothing);
    expect(find.text('开'), findsNothing);
    await tester.tap(find.text('后台继续播放'));
    await tester.pumpAndSettle();
    expect((await store.load()).backgroundPlayback, isFalse);
  });
}
