import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final path = Platform.environment['SHOT_DIR'];
  if (path == null || path.trim().isEmpty) {
    throw StateError('请设置电脑上的 SHOT_DIR 环境变量');
  }
  final directory = await Directory(path).create(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      if (!RegExp(r'^[a-z0-9-]+$').hasMatch(name) || bytes.isEmpty) {
        return false;
      }
      await File('${directory.path}/$name.png').writeAsBytes(bytes);
      return true;
    },
  );
}
