import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsumugi/shared/ui/app_icons.dart';
import 'package:tsumugi/shared/ui/platform_style.dart';

void main() {
  test('lib 里用到的每个 Material 图标在 Windows 下都有 Segoe Fluent 对应', () {
    final pattern = RegExp(r'\bIcons\.([a-z_0-9]+)');
    final used = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.endsWith('app_icons.dart')) continue;
      used.addAll(
        pattern.allMatches(file.readAsStringSync()).map((m) => m[1]!),
      );
    }
    final source = File('lib/shared/ui/app_icons.dart').readAsStringSync();
    final fluentPart = source.substring(
      0,
      source.indexOf(
        'AppPlatformStyle.of(context) != AppPlatformStyle.material',
      ),
    );
    final mapped = pattern.allMatches(fluentPart).map((m) => m[1]!).toSet();
    expect(used.difference(mapped), isEmpty);
  });

  testWidgets('「···」与 ChevronRight 映射到 Segoe Fluent', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      AppPlatformStyleScope(
        style: AppPlatformStyle.fluent,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(AppIcons.of(context, Icons.more_horiz), f.WindowsIcons.more);
    expect(
      AppIcons.of(context, Icons.chevron_right),
      f.WindowsIcons.chevron_right,
    );
  });
}
