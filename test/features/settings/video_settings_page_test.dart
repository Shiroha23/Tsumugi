import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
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
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/video/video_settings.dart';

import '../../sources/runtime/runtime_support.dart';
import '../app_harness.dart';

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
      final ios = platform == TargetPlatform.iOS;
      final entry = find.widgetWithText(
        ios ? CupertinoGroupRow : AppListTile,
        '视频',
      );
      if (platform != TargetPlatform.windows) {
        expect(entry, findsOneWidget);
        expect(
          find.descendant(
            of: entry,
            matching: find.byIcon(
              ios ? Icons.smart_display_outlined : Icons.smart_display_rounded,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(entry).dy,
          lessThan(tester.getTopLeft(find.text('WebDAV 同步')).dy),
        );
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(find.byType(VideoSettingsPage), findsOneWidget);
        expect(router.state.uri.path, MeRoutes.video);
      } else {
        // Windows 始终在后台继续播放，设置根页不放「视频」（windows.md §5.7）。
        expect(entry, findsNothing);
        expect(find.text('视频'), findsNothing);
        if (platform == TargetPlatform.windows) {
          final positions = [
            for (final title in ['外观', '语言', 'WebDAV 同步', '关于 Tsumugi'])
              tester.getTopLeft(find.text(title)).dy,
          ];
          expect(positions, orderedEquals([...positions]..sort()));
        }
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
      // iOS 只有开关能点（ios.md §4.2）。
      final target = platform == TargetPlatform.iOS
          ? find.byType(CupertinoSwitch)
          : tile;
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect((await store.load()).backgroundPlayback, isFalse);
      expect(session.permissionRequests, 0);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect((await store.load()).backgroundPlayback, isTrue);
      expect(
        session.permissionRequests,
        platform == TargetPlatform.android ? 1 : 0,
      );
    });
  }

  testWidgets('Windows 上打开 /me/video 回到设置根页', (tester) async {
    final app = AppHarness(FakeFactory(), style: AppPlatformStyle.fluent);
    await app.pump(tester, size: const Size(1200, 800));
    app.router.go(MeRoutes.video);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, MeRoutes.root);
    expect(find.byType(VideoSettingsPage), findsNothing);
    await app.dispose(tester);
  });
}
