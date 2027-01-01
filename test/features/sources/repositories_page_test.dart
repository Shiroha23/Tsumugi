import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/app/router.dart';
import 'package:tsumugi/app/window_chrome.dart';
import 'package:tsumugi/features/explore/explore_controller.dart';
import 'package:tsumugi/features/sources/sources_page.dart';
import 'package:tsumugi/features/sources/sources_routes.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';
import 'package:tsumugi/shared/ui/fluent_layout.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';
import 'package:tsumugi/shared/widgets/empty_state.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/registry/providers.dart';
import 'package:tsumugi/sources/repository/providers.dart';

import 'package:tsumugi/features/sources/material_source_views.dart';
import 'package:tsumugi/features/sources/repository/repositories_page.dart';
import 'package:tsumugi/features/sources/repository/repository_browse_page.dart';
import 'package:tsumugi/shared/ui/fluent_info_bar.dart';

import '../../tooltip_finder.dart';

const _url = 'https://example.com/index.json?channel=test&lang=zh';
const _name = '示例仓库';
final _now = DateTime.utc(2026, 12, 16);

RepositoryEntry _entry(
  String id,
  String name, {
  MediaType type = MediaType.comic,
  String version = '1.0.0',
  String? lang,
  bool nsfw = false,
  int apiVersion = 1,
}) => RepositoryEntry(
  id: id,
  name: name,
  type: type,
  version: version,
  apiVersion: apiVersion,
  url: Uri.https('example.com', '/$id.json'),
  sha256: '0' * 64,
  lang: lang,
  nsfw: nsfw,
);

SubscribedRepository _repository(List<RepositoryEntry> entries) =>
    SubscribedRepository(
      url: _url,
      name: _name,
      addedAt: _now,
      lastCheckedAt: _now,
      lastError: RepositoryErrorKind.network,
      lastErrorMessage: const AppText.raw('示例连接失败'),
      index: RepositoryIndex(
        url: Uri.parse(_url),
        repoVersion: 1,
        name: _name,
        entries: entries,
        rawJson: '',
        sha256: '0' * 64,
      ),
    );

InstalledSource _installed(RepositoryEntry entry) => InstalledSource(
  id: entry.id,
  name: entry.name,
  type: entry.type,
  version: '1.0.0',
  apiVersion: entry.apiVersion,
  enabled: true,
  sortOrder: 0,
  installedAt: _now,
  updatedAt: _now,
  origin: SourceOrigin.repository(entry.url.toString(), repositoryUrl: _url),
  manifestSha256: '',
  manifestJson: '',
  manifest: null,
);

Future<GoRouter> _pumpFluent(
  WidgetTester tester, {
  List<SubscribedRepository> repositories = const [],
  List<InstalledSource> installed = const [],
}) async {
  const channel = MethodChannel('tsumugi/window');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => call.method == 'backdrop' ? 'mica' : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  tester.view.physicalSize = const Size(960, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      routerPlatformStyleProvider.overrideWithValue(AppPlatformStyle.fluent),
      exploreSourcesProvider.overrideWith((_) => Stream.value([])),
      subscribedRepositoriesProvider.overrideWith(
        (_) => Stream.value(repositories),
      ),
      installedSourcesProvider().overrideWith((_) => Stream.value(installed)),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(routerProvider)..go(SourcesRoutes.manage);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: AppPlatformStyleScope(
        style: AppPlatformStyle.fluent,
        child: f.FluentApp.router(
          routerConfig: router,
          builder: (_, child) => WindowFrame(router: router, child: child!),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.byWidgetPredicate(
      (widget) =>
          widget is AppButton &&
          widget.child is Text &&
          (widget.child as Text).data!.startsWith('规则仓库'),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Finder get _captionBack =>
    find.widgetWithIcon(f.IconButton, f.WindowsIcons.back);

void main() {
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Fluent 从源管理进入仓库空页，标题栏返回源管理', (tester) async {
    final router = await _pumpFluent(tester);
    expect(router.state.uri.path, '/sources/manage/repositories');
    expect(tester.getTopLeft(_captionBack).dy, 2);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.widgetWithText(f.HyperlinkButton, '源管理'), findsOneWidget);
    expect(find.widgetWithText(f.Button, '检查更新'), findsOneWidget);

    final empty = find.byType(EmptyState);
    final title = find.descendant(of: empty, matching: find.text('还没有订阅任何仓库'));
    final description = find.descendant(
      of: empty,
      matching: find.text('仓库只是分发渠道，只订阅你信任的仓库。'),
    );
    final theme = f.FluentTheme.of(tester.element(empty));
    expect(tester.widget<Text>(title).style, theme.typography.subtitle);
    expect(
      tester.widget<Text>(description).style,
      theme.typography.body?.copyWith(
        color: theme.resources.textFillColorSecondary,
      ),
    );
    final add = find.descendant(
      of: empty,
      matching: find.widgetWithText(f.FilledButton, '添加仓库'),
    );
    expect(add, findsOneWidget);
    expect(
      tester.getTopLeft(add).dy,
      greaterThan(tester.getBottomLeft(description).dy),
    );
    expect(
      tester
              .getTopLeft(
                find.descendant(
                  of: empty,
                  matching: find.byIcon(f.WindowsIcons.package),
                ),
              )
              .dy -
          48,
      fluentEmptyIconTop,
    );

    await tester.tap(_captionBack);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, SourcesRoutes.manage);
    expect(_captionBack, findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, variant: windows);

  testWidgets('Fluent 显示更新与检查错误，可组合筛选并区分安装状态', (tester) async {
    final update = _entry('atlas', 'Atlas Comic', version: '2.0.0', lang: 'zh');
    final installed = _entry(
      'moon',
      'Moon Novel',
      type: MediaType.novel,
      lang: 'en',
    );
    final repository = _repository([
      _entry('paper', 'Paper Comic', lang: 'en'),
      update,
      installed,
      _entry(
        'night',
        'Night Novel',
        type: MediaType.novel,
        lang: 'en',
        nsfw: true,
      ),
      _entry('future', 'Future Comic', apiVersion: 999),
    ]);
    final router = await _pumpFluent(
      tester,
      repositories: [repository],
      installed: [_installed(update), _installed(installed)],
    );
    final infoBar = find.byType(FluentInfoBar);
    expect(
      tester.widget<FluentInfoBar>(infoBar).severity,
      f.InfoBarSeverity.info,
    );
    expect(find.text('1 个源可更新。'), findsOneWidget);
    expect(
      find.descendant(
        of: infoBar,
        matching: find.widgetWithText(f.Button, '全部更新'),
      ),
      findsOneWidget,
    );
    expect(find.text('检查失败：示例连接失败'), findsOneWidget);
    final repositoryRow = find.byKey(const ValueKey(_url));
    final menu = find.bySemanticsLabel('仓库菜单');
    final chevron = find.descendant(
      of: repositoryRow,
      matching: find.byIcon(f.WindowsIcons.chevron_right),
    );
    expect(tester.getSize(repositoryRow).height, 68);
    expect(
      tester.getCenter(chevron).dx,
      greaterThan(tester.getCenter(menu).dx),
    );

    await tester.tap(find.text(_name));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, SourcesRoutes.repositoryBrowse);
    expect(router.state.uri.queryParameters, {'url': _url});
    expect(_captionBack, findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.widgetWithText(f.HyperlinkButton, '规则仓库'), findsOneWidget);
    expect(
      tester.widget<FluentInfoBar>(infoBar).severity,
      f.InfoBarSeverity.error,
    );
    expect(find.textContaining('以下为上次成功取得的列表。'), findsOneWidget);

    void expectButton(
      String id,
      String label,
      AppButtonVariant variant,
      bool enabled,
    ) {
      final row = find.byKey(ValueKey('repo-entry-$id'));
      expect(tester.getSize(row).height, 60);
      final button = tester.widget<AppButton>(
        find.descendant(
          of: row,
          matching: find.widgetWithText(AppButton, label),
        ),
      );
      expect(button.variant, variant);
      expect(button.onPressed != null, enabled);
    }

    expectButton('paper', '安装', AppButtonVariant.secondary, true);
    expectButton('atlas', '更新', AppButtonVariant.primary, true);
    expectButton('moon', '已安装', AppButtonVariant.text, false);
    expectButton('future', '不可用', AppButtonVariant.text, false);
    expect(find.text('v1.0.0 → v2.0.0 · 漫画 · zh'), findsOneWidget);

    final filter = find.byWidgetPredicate(
      (widget) => widget is f.TextBox && widget.placeholder == '筛选源',
    );
    expect(tester.getSize(filter).width, 200);
    await tester.enterText(filter, 'NOVEL');
    await tester.pumpAndSettle();
    expect(find.text('Paper Comic'), findsNothing);
    expect(find.text('Moon Novel'), findsOneWidget);
    expect(find.text('Night Novel'), findsOneWidget);
    await tester.tap(find.widgetWithText(f.Checkbox, '隐藏 NSFW'));
    await tester.pumpAndSettle();
    expect(find.text('Night Novel'), findsNothing);
    expect(find.text('Moon Novel'), findsOneWidget);
    await tester.tap(find.text('漫画'));
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的源'), findsOneWidget);
    await tester.enterText(filter, '');
    await tester.pumpAndSettle();
    expect(find.text('Paper Comic'), findsOneWidget);
    expect(find.text('Moon Novel'), findsNothing);

    final comboBox = find.byType(f.ComboBox<String>);
    await tester.tap(comboBox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('zh'));
    await tester.pumpAndSettle();
    expect(find.text('Atlas Comic'), findsOneWidget);
    expect(find.text('Paper Comic'), findsNothing);
    await tester.tap(comboBox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部语言').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Paper Comic'), findsOneWidget);

    await tester.tap(_captionBack);
    await tester.pumpAndSettle();
    expect(router.state.uri.path, SourcesRoutes.repositories);
    await tester.tap(find.widgetWithText(f.HyperlinkButton, '源管理'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, SourcesRoutes.manage);
    await tester.pumpWidget(const SizedBox());
  }, variant: windows);

  testWidgets('安卓：长按仓库退订，失败的仓库写明原因', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscribedRepositoriesProvider.overrideWith(
            (_) => Stream.value([_repository([])]),
          ),
          installedSourcesProvider().overrideWith((_) => Stream.value([])),
        ],
        child: const MaterialApp(home: RepositoriesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('检查失败：示例连接失败'), findsOneWidget);
    await tester.longPress(find.text(_name));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.text('退订'));
    await tester.pumpAndSettle();
    expect(find.textContaining('确定退订「$_name」'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('安卓：某个仓库按类型、语言、NSFW 与名称筛选', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscribedRepositoriesProvider.overrideWith(
            (_) => Stream.value([
              _repository([
                _entry('com.example.a', '漫画甲', lang: 'zh'),
                _entry('com.example.b', '漫画乙', lang: 'ja', nsfw: true),
                _entry(
                  'com.example.c',
                  '小说丙',
                  type: MediaType.novel,
                  lang: 'zh',
                ),
                _entry('com.example.d', '新版丁', apiVersion: 99),
              ]),
            ]),
          ),
          installedSourcesProvider().overrideWith((_) => Stream.value([])),
        ],
        child: const MaterialApp(home: RepositoryBrowsePage(url: _url)),
      ),
    );
    await tester.pumpAndSettle();
    Iterable<String> names() => tester
        .widgetList<MaterialSourceRow>(find.byType(MaterialSourceRow))
        .map((r) => r.name);
    expect(names(), hasLength(4));
    expect(find.text('需要更新的客户端'), findsOneWidget);
    await tester.tap(find.text('隐藏 NSFW'));
    await tester.pumpAndSettle();
    expect(names(), isNot(contains('漫画乙')));
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();
    expect(names(), ['小说丙']);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('zh').last);
    await tester.pumpAndSettle();
    expect(names(), unorderedEquals(['漫画甲', '小说丙']));
    await tester.tap(findTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('repository-filter')),
      '甲',
    );
    await tester.pumpAndSettle();
    expect(names(), ['漫画甲']);
    // 关闭筛选框同时清除关键词。
    await tester.tap(findTooltip('关闭筛选'));
    await tester.pumpAndSettle();
    expect(names(), hasLength(2));
  });

  testWidgets('安卓的仓库页与空状态', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscribedRepositoriesProvider.overrideWith((_) => Stream.value([])),
          installedSourcesProvider().overrideWith((_) => Stream.value([])),
        ],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(findTooltip('规则仓库'));
    await tester.pumpAndSettle();
    expect(find.byType(MaterialStatusView), findsOneWidget);
    expect(find.text('仓库只是分发渠道，只订阅你信任的仓库。'), findsOneWidget);
    // 空状态里已有按钮，不再显示悬浮按钮。
    expect(find.text('添加仓库'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('源管理'), findsOneWidget);
  });
}
