// 截图用的真实字体：只在 `--dart-define=SHOT_DIR=…` 时加载，平时测试仍用测试字体。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

const _shotDir = String.fromEnvironment('SHOT_DIR');

/// 是否用真实字体。
const shotFontsLoaded = _shotDir != '';

/// 截图里代替各平台系统字体的中文字体文件。
const _shotFont = String.fromEnvironment(
  'SHOT_FONT',
  defaultValue: r'C:\Windows\Fonts\msyh.ttc',
);

Future<void> loadShotFonts() async {
  if (_shotDir.isEmpty) return;
  final text = File(_shotFont).readAsBytesSync();
  for (final family in [
    'Roboto',
    '.AppleSystemUIFont',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    'Segoe UI',
    'Segoe UI Variable',
    'Segoe UI Variable Text',
    'Segoe UI Variable Display',
    'Segoe UI Variable Small',
  ]) {
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(text)))).load();
  }
  for (final font in jsonDecode(
    await rootBundle.loadString('FontManifest.json'),
  )) {
    final loader = FontLoader(font['family'] as String);
    for (final file in font['fonts']) {
      loader.addFont(rootBundle.load(file['asset'] as String));
    }
    await loader.load();
  }
}
