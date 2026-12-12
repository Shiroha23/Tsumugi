import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    final screenshots = data?['screenshots'] as List<dynamic>?;
    if (screenshots == null || screenshots.length != 10) {
      throw StateError('应收到 10 张 iOS 截图');
    }
    final output = await Directory('build/screenshots').create(recursive: true);
    for (final screenshot in screenshots.cast<Map<String, dynamic>>()) {
      final name = screenshot['screenshotName'] as String;
      final bytes = (screenshot['bytes'] as List<dynamic>).cast<int>();
      await File('${output.path}/$name.png').writeAsBytes(bytes);
    }
  },
);
