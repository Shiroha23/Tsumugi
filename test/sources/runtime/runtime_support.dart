import 'dart:convert';
import 'dart:io';

import 'package:dio/io.dart';
import 'package:tsumugi/core/network/dio_source_http_client.dart';
import 'package:tsumugi/core/network/source_session.dart';
import 'package:tsumugi/core/storage/source_storage.dart';
import 'package:tsumugi/sources/declarative/declarative_source_factory.dart';
import 'package:tsumugi/sources/model/common.dart';
import 'package:tsumugi/sources/model/content.dart';
import 'package:tsumugi/sources/model/manifest.dart';
import 'package:tsumugi/sources/network_error_mapping.dart';
import 'package:tsumugi/sources/registry/source_factory.dart';
import 'package:tsumugi/sources/runtime/source_runtime.dart';
import 'package:tsumugi/sources/script/script_source.dart';
import 'package:tsumugi/sources/script/script_source_factory.dart';
import 'package:tsumugi/sources/source.dart';

import '../../core/network/mock_support.dart';

/// 指向 tool/mock_server 的虚构漫画源清单（声明式 / 脚本）。
String mockSourceJson(String name, [Map<String, Object?> changes = const {}]) =>
    jsonEncode({
      ...jsonDecode(
        File('test/fixtures/sources/mock_comic_$name.json').readAsStringSync(),
      ) as Map<String, dynamic>,
      ...changes,
    });

/// 声明式与脚本引擎的真实工厂，HTTP 连接都接到本地 [server]。[ui] 为脚本源的 `tsumugi.ui`。
SourceFactories mockFactories(MockServer server, {ScriptUi? ui}) =>
    adapterFactories(() => mockAdapter(server), ui: ui);

/// 同上，HTTP 连接经 [adapter] 建立（集成测试在设备上连接电脑上的 mock 服务器）；
/// 给出 [session] 时各源使用它返回的会话（与应用一样，源实例与媒体代理共用 Cookie）。
SourceFactories adapterFactories(
  IOHttpClientAdapter Function() adapter, {
  SourceSession Function(String sourceId)? session,
  ScriptUi? ui,
}) {
  DioSourceHttpClient http(SourceManifest m) => DioSourceHttpClient(
    networkConfigFromManifest(m),
    adapter: adapter(),
    session: session?.call(m.id),
  );
  return SourceFactories([
    DeclarativeSourceFactory(httpClientFor: http, log: (_) {}),
    ScriptSourceFactory(
      storage: MemorySourceStorage(),
      httpClientFor: http,
      ui: ui ?? const UnavailableScriptUi(),
      log: (_) {},
    ),
  ]);
}

/// 一个最小的声明式清单（只用于注册表；运行时由 [FakeFactory] 接管）。
String fakeManifestJson(
  String id, {
  String? name,
  String? lang,
  String version = '1.0.0',
  MediaType type = MediaType.comic,
  List<Map<String, Object?>>? settings,
  bool explore = false,
}) => jsonEncode({
  'apiVersion': 1,
  'id': id,
  'name': name ?? id,
  'lang': ?lang,
  'type': type.name,
  'version': version,
  'baseUrl': 'https://example.com',
  'engine': 'declarative',
  'settings': ?settings,
  'rules': {
    'search': {
      'request': {'url': '/s?q={{keyword}}'},
      'list': 'css:li',
      'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
    },
    if (explore)
      'explore': [
        {
          'name': '全部',
          'request': {'url': '/all?page={{page}}'},
          'list': 'css:li',
          'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
        },
      ],
  },
});

class FakeSource implements DisposableSource {
  FakeSource(
    this.manifest, {
    this.onSearch,
    this.onAppData,
    this.onDetail,
    this.onContent,
    this.onExplore,
    this.onExploreList,
  });

  @override
  final SourceManifest manifest;
  final Future<PageResult<SearchItem>> Function(String keyword, int page)?
  onSearch;
  final Future<AppDataResult> Function(AppDataRequest request)? onAppData;
  final Future<Detail> Function(String id)? onDetail;
  final Future<MediaContent> Function(String unitId)? onContent;
  final Future<List<ExploreCategory>> Function()? onExplore;
  final Future<PageResult<SearchItem>> Function(String categoryId, int page)?
  onExploreList;

  final searches = <(String, int)>[];
  final details = <String>[];
  int explores = 0;
  final exploreLists = <(String, int)>[];
  bool disposed = false;

  @override
  Future<PageResult<SearchItem>> search(String keyword, int page) {
    searches.add((keyword, page));
    return onSearch?.call(keyword, page) ??
        Future.value(const PageResult(items: [], hasMore: false));
  }

  @override
  Future<AppDataResult> appData(AppDataRequest request) =>
      onAppData?.call(request) ??
      Future.error(const SourceException(SourceErrorCode.unsupported));

  @override
  Future<Detail> detail(String id) {
    details.add(id);
    return onDetail?.call(id) ??
        Future.error(const SourceException(SourceErrorCode.unsupported));
  }

  @override
  Future<List<ExploreCategory>> explore() {
    explores++;
    return onExplore?.call() ??
        Future.error(const SourceException(SourceErrorCode.unsupported));
  }

  @override
  Future<PageResult<SearchItem>> exploreList(String categoryId, int page) {
    exploreLists.add((categoryId, page));
    return onExploreList?.call(categoryId, page) ??
        Future.error(const SourceException(SourceErrorCode.unsupported));
  }

  @override
  Future<MediaContent> content(String unitId) =>
      onContent?.call(unitId) ??
      Future.error(const SourceException(SourceErrorCode.unsupported));

  @override
  void dispose() => disposed = true;
}

/// 按清单 id 用 [build] 构造 [FakeSource]，记录所有创建出的实例。
class FakeFactory implements SourceFactory {
  FakeFactory([this.build]);

  final FakeSource Function(SourceManifest manifest)? build;
  final created = <FakeSource>[];

  /// 每次创建时收到的设置值（与 [created] 一一对应）。
  final settings = <Map<String, Object?>>[];

  @override
  SourceEngine get engine => SourceEngine.declarative;

  @override
  Future<Source> create(
    SourceManifest manifest, {
    Map<String, Object?> settings = const {},
  }) async {
    final s = build?.call(manifest) ?? FakeSource(manifest);
    created.add(s);
    this.settings.add(settings);
    return s;
  }
}

/// 界面层调用控制（#65）测试用的脚本源清单（`test/fixtures/scripts/call_control.js`）。
String callControlSourceJson() => mockSourceJson('script', {
  'id': 'com.example.mock.call-control',
  'name': '调用控制',
  'script': File('test/fixtures/scripts/call_control.js').readAsStringSync(),
});

/// 用户在 WebView 中操作 [delay] 后完成的 [ScriptUi]。
class DelayedScriptUi implements ScriptUi {
  DelayedScriptUi(this.delay);

  Duration delay;
  int opened = 0;

  @override
  Future<void> openWebView(WebViewRequest request) async {
    opened++;
    await Future<void>.delayed(delay);
  }

  @override
  void toast(String sourceId, String message) {}
}
