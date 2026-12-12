import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/shared/ui/adaptive/adaptive.dart';

const _materialIcons = [
  Icons.add,
  Icons.add_circle,
  Icons.apps,
  Icons.apps_outlined,
  Icons.arrow_back,
  Icons.arrow_drop_down,
  Icons.arrow_forward,
  Icons.article_outlined,
  Icons.block,
  Icons.bookmark,
  Icons.bookmark_add_outlined,
  Icons.broken_image_outlined,
  Icons.category_outlined,
  Icons.check,
  Icons.close,
  Icons.code,
  Icons.collections_bookmark,
  Icons.collections_bookmark_outlined,
  Icons.content_paste,
  Icons.cookie_outlined,
  Icons.copy,
  Icons.delete,
  Icons.delete_outline,
  Icons.delete_sweep_outlined,
  Icons.description_outlined,
  Icons.download,
  Icons.download_done,
  Icons.download_outlined,
  Icons.downloading,
  Icons.drag_handle,
  Icons.edit,
  Icons.edit_outlined,
  Icons.error_outline,
  Icons.expand_more,
  Icons.extension,
  Icons.extension_off_outlined,
  Icons.extension_outlined,
  Icons.file_download_outlined,
  Icons.file_open_outlined,
  Icons.filter_list_off,
  Icons.fullscreen,
  Icons.fullscreen_exit,
  Icons.gpp_maybe_outlined,
  Icons.history,
  Icons.home_outlined,
  Icons.image_outlined,
  Icons.inbox_outlined,
  Icons.info_outline,
  Icons.inventory_2_outlined,
  Icons.leaderboard_outlined,
  Icons.list,
  Icons.login,
  Icons.menu_book,
  Icons.menu_book_outlined,
  Icons.more_horiz,
  Icons.more_vert,
  Icons.movie_outlined,
  Icons.music_note_outlined,
  Icons.new_releases,
  Icons.ondemand_video,
  Icons.open_in_new,
  Icons.share_outlined,
  Icons.palette_outlined,
  Icons.pause,
  Icons.pause_circle_outline,
  Icons.person,
  Icons.person_outline,
  Icons.photo_library_outlined,
  Icons.play_arrow,
  Icons.public,
  Icons.refresh,
  Icons.save_alt,
  Icons.sd_storage_outlined,
  Icons.search,
  Icons.search_outlined,
  Icons.sell_outlined,
  Icons.settings,
  Icons.settings_outlined,
  Icons.skip_next,
  Icons.skip_previous,
  Icons.smart_display_outlined,
  Icons.sort,
  Icons.star_outline,
  Icons.subtitles,
  Icons.subtitles_off_outlined,
  Icons.swap_vert,
  Icons.sync,
  Icons.system_update_alt,
  Icons.text_format,
  Icons.tune,
  Icons.update,
  Icons.verified_user_outlined,
  Icons.warning_amber,
];

Widget _host(AppPlatformStyle style, Widget child) => MaterialApp(
  home: AppPlatformStyleScope(style: style, child: child),
);

void main() {
  test('每个 Material 图标都列入映射测试', () {
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    final iconUse = RegExp(r'\bIcons\.[a-z_0-9]+\b');
    final usedNames = {
      for (final file in dartFiles)
        for (final match in iconUse.allMatches(file.readAsStringSync()))
          match[0]!,
    };
    // IconData has no constant name at runtime. Verify the names in this
    // test's constant list against the source uses.
    final testSource = File('test/shared/ui/app_icons_test.dart')
        .readAsStringSync()
        .split('Widget _host')
        .first;
    expect(
      iconUse.allMatches(testSource).map((match) => match[0]!).toSet(),
      usedNames,
    );
  });

  for (final style in AppPlatformStyle.values) {
    testWidgets('图标映射及回退：$style', (tester) async {
      await tester.pumpWidget(
        _host(
          style,
          Builder(
            builder: (context) {
              for (final material in _materialIcons) {
                final glyph = adaptiveIcon(context, material);
                if (style.isCupertino) {
                  expect(
                    glyph.fontFamily,
                    CupertinoIcons.search.fontFamily,
                    reason: '$material',
                  );
                  expect(
                    glyph.fontPackage,
                    CupertinoIcons.search.fontPackage,
                    reason: '$material',
                  );
                } else {
                  expect(glyph, same(material));
                }
              }
              expect(adaptiveIcon(context, Icons.ac_unit), same(Icons.ac_unit));
              return const SizedBox.shrink();
            },
          ),
        ),
      );
    });
  }

  testWidgets('AppIcon 保留尺寸、颜色与语义标签', (tester) async {
    const label = '搜索';
    const color = Colors.red;
    const key = ValueKey('adaptive-search');
    await tester.pumpWidget(
      _host(
        AppPlatformStyle.cupertino,
        const Center(
          child: AppIcon(
            Icons.search,
            key: key,
            size: 30,
            color: color,
            semanticLabel: label,
          ),
        ),
      ),
    );
    final finder = find.descendant(
      of: find.byKey(key),
      matching: find.byIcon(CupertinoIcons.search),
    );
    final icon = tester.widget<Icon>(finder);
    expect(icon.size, 30);
    expect(icon.color, color);
    expect(icon.semanticLabel, label);
  });

  testWidgets('iOS 展开箭头随列表切换状态', (tester) async {
    await tester.pumpWidget(
      _host(
        AppPlatformStyle.cupertino,
        Scaffold(
          body: Builder(
            builder: (context) => ExpansionTile(
              title: const Text('仅支持搜索'),
              trailing: appExpansionIcon(context),
              children: const [Text('示例源')],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(CupertinoIcons.chevron_down), findsOneWidget);
    await tester.tap(find.text('仅支持搜索'));
    await tester.pumpAndSettle();
    expect(find.text('示例源'), findsOneWidget);
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
      0.5,
    );
  });
}
