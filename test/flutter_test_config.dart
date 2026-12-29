import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 测试环境的系统语言是英文；界面测试默认按简体中文的系统运行，其他语言由测试自己指定。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    // 没有用到界面的测试不建立 binding（它会换掉网络请求的实现）。
    if (BindingBase.debugBindingType() == null) return;
    TestWidgetsFlutterBinding.instance.platformDispatcher.localesTestValue =
        const [Locale('zh', 'CN')];
  });
  await testMain();
}
