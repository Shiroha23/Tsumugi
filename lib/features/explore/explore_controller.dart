import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/model/common.dart';
import '../../sources/model/manifest.dart';
import '../../sources/registry/providers.dart';
import 'explore_preferences.dart';

part 'explore_controller.g.dart';

/// 一次 `explore()` / `exploreList()`（含首次创建源实例）的最长等待时间。源等待用户操作
/// （验证页）期间暂停计时，超时后取消底层调用（`runSourceCall`，#65）。
@Riverpod(keepAlive: true)
Duration exploreTimeout(Ref ref) => const Duration(seconds: 30);

/// 源是否（可能）提供发现页，只看清单、不创建源实例：
///
/// - 声明式：`rules.explore` 是非空数组。
/// - 脚本：脚本源码中出现 `explore` 这个名字。ES 模块的导出名是静态的，导出了 `explore`
///   的脚本一定包含它，所以不会漏掉源；误判（只是出现了这个词）的源在调用时得到
///   `E_UNSUPPORTED`，按出错显示。
bool supportsExplore(SourceManifest manifest) => switch (manifest.engine) {
  SourceEngine.declarative => switch (manifest.rules?['explore']) {
    final List<Object?> list => list.isNotEmpty,
    _ => false,
  },
  SourceEngine.script => _exploreName.hasMatch(manifest.script ?? ''),
};

final _exploreName = RegExp(r'\bexplore\b');

/// 已启用、清单可用且提供分类或源应用的源（按注册表排序，所有媒体类型）。
@riverpod
Stream<List<InstalledSource>> exploreSources(Ref ref) => ref
    .watch(sourceRegistryProvider)
    .watchAll(enabled: true)
    .map(
      (list) => [
        for (final s in list)
          if (s.isUsable &&
              (supportsExplore(s.manifest!) || s.appStructure != null))
            s,
      ],
    );

/// 最近打开的源在前；未打开的源保留输入的注册表顺序。
List<InstalledSource> orderExploreSources(
  List<InstalledSource> sources,
  List<ExploreRecent> recent,
) {
  final remaining = {for (final source in sources) source.id: source};
  final ranked = recent.indexed.toList()
    ..sort((a, b) {
      final byTime = b.$2.openedAt.compareTo(a.$2.openedAt);
      return byTime == 0 ? a.$1.compareTo(b.$1) : byTime;
    });
  return [
    for (final (_, entry) in ranked) ?remaining.remove(entry.sourceId),
    ...remaining.values,
  ];
}
