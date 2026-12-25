import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 刚清除过 Cookie 与登录状态的源。iOS 没有提示条，由看得见这个源的页面写出状态
/// （docs/design/ios.md §4.6）；没有页面监听时自动清空。
final clearedSessionsProvider =
    NotifierProvider.autoDispose<ClearedSessions, Set<String>>(
      ClearedSessions.new,
    );

class ClearedSessions extends Notifier<Set<String>> {
  static const label = '已清除 Cookie 与登录状态';

  @override
  Set<String> build() => const {};

  void add(String sourceId) => state = {...state, sourceId};

  void remove(String sourceId) => state = {...state}..remove(sourceId);
}
