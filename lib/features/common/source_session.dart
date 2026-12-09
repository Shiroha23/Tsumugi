import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../sources/registry/providers.dart';
import '../../sources/runtime/source_runtime.dart';
import '../explore/explore_preferences.dart';

InstalledSource? findInstalledSource(
  List<InstalledSource> sources,
  String id,
) => sources.where((source) => source.id == id).firstOrNull;

/// 等注册表推送本轮的清单与启用状态，再处理运行时的驱逐通知。
void watchSourceChanges(
  Ref ref,
  String sourceId,
  void Function(AsyncValue<InstalledSource?> installed, bool changed) onChange,
) {
  AsyncValue<InstalledSource?> installed = const AsyncLoading();
  SourceRevision? previous;
  Timer? timer;
  var evicted = false;

  void schedule() {
    timer ??= Timer(Duration.zero, () {
      timer = null;
      if (!ref.mounted) return;
      final source = installed.value;
      final revision = source == null ? null : SourceRevision(source);
      final changed = evicted || (previous != null && previous != revision);
      previous = revision;
      evicted = false;
      onChange(installed, changed);
    });
  }

  ref.listen(installedSourcesProvider(), (_, next) {
    installed = next.whenData((list) => findInstalledSource(list, sourceId));
    schedule();
  }, fireImmediately: true);
  final subscription = ref.read(sourceRuntimeProvider).evictions.listen((id) {
    if (id != sourceId) return;
    evicted = true;
    schedule();
  });
  ref.onDispose(() {
    timer?.cancel();
    unawaited(subscription.cancel());
  });
}

void recordSourceOpen(
  ExploreSettings preferences,
  String sourceId,
  DateTime now,
) => unawaited(
  preferences.change(
    (value) => value.opened(sourceId, now.millisecondsSinceEpoch),
  ),
);
