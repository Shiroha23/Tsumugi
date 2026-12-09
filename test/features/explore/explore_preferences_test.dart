import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/explore/explore_preferences.dart';
import 'package:tsumugi/sources/model/common.dart';

const _one = 'com.example.one';
const _two = 'com.example.two';

class _DelayedStore extends MemoryExplorePreferencesStore {
  final loading = Completer<ExplorePreferences>();
  final firstSaveStarted = Completer<void>();
  final finishFirstSave = Completer<void>();
  int loads = 0;
  int saves = 0;

  @override
  Future<ExplorePreferences> load() {
    loads++;
    return loading.future;
  }

  @override
  Future<void> save(ExplorePreferences preferences) async {
    if (saves++ == 0) {
      firstSaveStarted.complete();
      await finishFirstSave.future;
      throw const FileSystemException('测试写入失败');
    }
    await super.save(preferences);
  }
}

void main() {
  test('v2 JSON 往返、值相等且列表不可变', () {
    final recent = [
      const ExploreRecent(sourceId: _one, categoryId: 'rank', openedAt: 123),
    ];
    final prefs = ExplorePreferences(type: MediaType.comic, recent: recent);
    recent.clear();

    final json = prefs.toJson();
    expect(json, {
      'version': 2,
      'type': 'comic',
      'recent': [
        {'sourceId': _one, 'categoryId': 'rank', 'openedAt': 123},
      ],
    });
    final decoded = ExplorePreferences.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
    );
    expect(decoded, prefs);
    expect(decoded.hashCode, prefs.hashCode);
    expect(() => prefs.recent.clear(), throwsUnsupportedError);
    expect(prefs.withType(null).toJson(), isNot(contains('type')));
  });

  test('读取旧格式并在下次写入时改为 v2', () {
    final prefs = ExplorePreferences.fromJson({
      'sourceId': _one,
      'categoryId': 'latest',
    });
    expect(prefs.type, isNull);
    expect(prefs.tabOf(_one), isNull);
    expect(prefs.recent, const [
      ExploreRecent(sourceId: _one, categoryId: 'latest', openedAt: 0),
    ]);
    expect(prefs.toJson()['version'], 2);
    expect(
      ExplorePreferences.fromJson({'sourceId': _one}).categoryOf(_one),
      isNull,
    );
  });

  test('v2 标签可选，忽略未知键，更新时保留打开时间及分类', () {
    final previous = ExplorePreferences.fromJson({
      'version': 2,
      'extra': '忽略',
      'recent': [
        {
          'sourceId': _one,
          'categoryId': 'latest',
          'openedAt': 10,
          'extra': true,
        },
      ],
    });
    expect(previous.tabOf(_one), isNull);
    final next = previous.withTab(_one, 'browse');
    expect(next.recent.single.openedAt, 10);
    expect(next.categoryOf(_one), 'latest');
    final json = next.toJson();
    expect(json['recent'], [
      {
        'sourceId': _one,
        'categoryId': 'latest',
        'openedAt': 10,
        'tab': 'browse',
      },
    ]);
    expect(ExplorePreferences.fromJson(json), next);
    expect(
      next.opened(_one, 20).withCategory(_one, 'rank').tabOf(_one),
      'browse',
    );
  });

  test('缺省或未知类型视为全部，格式错误视为空', () {
    final prefs = ExplorePreferences.fromJson({
      'version': 2,
      'type': 'other',
      'recent': [
        {'sourceId': _one, 'openedAt': 8},
      ],
    });
    expect(prefs.type, isNull);
    expect(prefs.recent.single.openedAt, 8);
    expect(ExplorePreferences.fromJson(prefs.toJson()), prefs);
    for (final json in [
      {'version': 3},
      {
        'version': 2,
        'recent': [
          {'sourceId': _one, 'openedAt': '8'},
        ],
      },
      {'sourceId': _one, 'categoryId': 1},
    ]) {
      expect(
        ExplorePreferences.fromJson(json),
        const ExplorePreferences.empty(),
      );
    }
  });

  test('超过 200 项按时间丢弃最旧记录', () {
    final prefs = ExplorePreferences(
      recent: List.generate(
        201,
        (i) => ExploreRecent(sourceId: 'com.example.s$i', openedAt: i),
      ),
    );
    expect(prefs.recent, hasLength(200));
    expect(
      prefs.recent.map((entry) => entry.sourceId),
      isNot(contains('com.example.s0')),
    );

    final opened = prefs.opened(_one, 500);
    expect(opened.recent, hasLength(200));
    expect(opened.recent.first.sourceId, _one);
    expect(
      opened.recent.map((entry) => entry.sourceId),
      isNot(contains('com.example.s1')),
    );
  });

  test('打开移到最前并保留分类，切换分类保持打开时间和顺序', () {
    final initial = ExplorePreferences(type: MediaType.novel).opened(_one, 10);
    final withCategories = initial
        .withCategory(_one, 'rank')
        .withCategory(_two, 'latest');
    expect(withCategories.recent, const [
      ExploreRecent(sourceId: _one, categoryId: 'rank', openedAt: 10),
      ExploreRecent(sourceId: _two, categoryId: 'latest', openedAt: 0),
    ]);
    final opened = withCategories.opened(_two, 20);
    expect(opened.recent.map((entry) => entry.sourceId), [_two, _one]);
    expect(opened.recent.first.openedAt, 20);
    expect(opened.categoryOf(_two), 'latest');
    expect(opened.withCategory(_two, null).categoryOf(_two), isNull);
    expect(opened.type, MediaType.novel);
    expect(initial.categoryOf(_one), isNull);
  });

  test('文件存取及读写失败回退', () async {
    final dir = await Directory.systemTemp.createTemp('tsumugi-explore-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}explore.json');
    final store = FileExplorePreferencesStore(() async => file);
    const empty = ExplorePreferences.empty();
    expect(await store.load(), empty);

    await file.writeAsString('{坏数据');
    expect(await store.load(), empty);

    final prefs = ExplorePreferences().opened(_one, 10).withTab(_one, 'browse');
    await store.save(prefs);
    expect(await store.load(), prefs);

    // 父路径是文件，无法创建目录或写入偏好。
    final blocked = FileExplorePreferencesStore(
      () async => File('${file.path}${Platform.pathSeparator}child'),
    );
    expect(await blocked.load(), empty);
    await blocked.save(prefs);
    expect(await store.load(), prefs);
  });

  test('同时修改先等加载，串行保存且一次写入失败不影响后续', () async {
    final store = _DelayedStore();
    final container = ProviderContainer.test(
      overrides: [explorePreferencesStoreProvider.overrideWithValue(store)],
    );
    final settings = container.read(exploreSettingsProvider.notifier);
    final opened = settings.change((prefs) => prefs.opened(_two, 25));
    final filtered = settings.change(
      (prefs) => prefs.withType(MediaType.video),
    );
    final categorized = settings.change(
      (prefs) => prefs.withCategory(_two, 'rank'),
    );
    expect(store.loads, 1);
    expect(store.saves, 0);

    store.loading.complete(ExplorePreferences().opened(_one, 10));
    await store.firstSaveStarted.future;
    final current = container.read(exploreSettingsProvider).requireValue;
    expect(current.type, MediaType.video);
    expect(current.categoryOf(_two), 'rank');
    expect(current.recent.map((entry) => entry.sourceId), [_two, _one]);
    expect(store.saves, 1);

    store.finishFirstSave.complete();
    await Future.wait([opened, filtered, categorized]);
    expect(store.saves, 3);
    expect(store.value, current);
  });
}
