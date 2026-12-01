// windows/、android/、ios/libmpv.lock（自建 libmpv 的固定地址与 sha256，architecture §6.4.6 第 2 项）与
// 源码清单、许可证声明一致。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/features/settings/about/native_licenses.dart';
import 'package:flutter/foundation.dart';

Map<String, String> readLock(String path) => {
  for (final line in File(path).readAsLinesSync())
    if (line.isNotEmpty && !line.startsWith('#'))
      line.split('\t')[0]: line.split('\t')[1],
};

void main() {
  const releases =
      'https://github.com/Shiroha23/Tsumugi-libmpv/releases/download/';

  for (final (platform, dir, prefix) in [
    (TargetPlatform.windows, 'windows', 'libmpv-win'),
    (TargetPlatform.android, 'android', 'libmpv-android'),
    (TargetPlatform.iOS, 'ios', 'libmpv-ios'),
  ]) {
    group('$dir/libmpv.lock', () {
      final lock = readLock('$dir/libmpv.lock');
      final tag = lock['tag']!;

      test('清单字段齐全，地址指向 Tsumugi-libmpv 中同一标签的 Release', () {
        expect(
          lock.keys,
          containsAll([
            'tag',
            'mpv',
            'ffmpeg',
            'zip_url',
            'zip_sha256',
            'sources_url',
            'sources_sha256',
          ]),
        );
        expect(tag, matches(RegExp('^$prefix-[0-9.]+-ff[0-9.]+-r[0-9]+\$')));
        expect(
          tag,
          '$prefix-${lock['mpv']}-ff${lock['ffmpeg']}-${tag.split('-').last}',
        );
        expect(lock['zip_url'], '$releases$tag/$tag.zip');
        expect(lock['sources_url'], '$releases$tag/$tag-sources.tar');
        for (final key in ['zip_sha256', 'sources_sha256']) {
          expect(lock[key], matches(RegExp(r'^[0-9a-f]{64}$')), reason: key);
          // 占位值（全零）不能合并：发版时源码包校验会失败（Codex 审查第 1 条）。
          expect(lock[key], isNot('0' * 64), reason: key);
        }
      });

      test('源码清单中该平台的 libmpv 源码包与清单一致', () {
        final rows = File('tool/release/native_sources.tsv')
            .readAsLinesSync()
            .where((l) => l.isNotEmpty && !l.startsWith('#'))
            .map((l) => l.split('\t'))
            .where((r) => r[0].split(',').contains(dir))
            .toList();
        final libmpv = rows.where((r) => r[4].startsWith(releases)).toList();
        expect(libmpv, hasLength(1));
        expect(libmpv.single[2], tag);
        expect(libmpv.single[4], lock['sources_url']);
        expect(libmpv.single[5], lock['sources_sha256']);
        // 旧的 2023 版 mpv / FFmpeg 不再随包，也不再单独收源码（都在自建构建的源码包里）。
        expect(rows.where((r) => r[1] == 'mpv' || r[1] == 'FFmpeg'), isEmpty);
      });

      test('许可证声明中的 mpv / FFmpeg 版本与清单一致', () {
        String version(String name) => nativeComponents
            .singleWhere((c) => c.name == name)
            .versions[platform]!;
        expect(version('mpv (libmpv)'), lock['mpv']);
        expect(version('FFmpeg'), lock['ffmpeg']);
        final notices = File('THIRD_PARTY_NOTICES.md').readAsStringSync();
        expect(notices, contains(tag));
      });
    });
  }

  test('Android 的插件工程改用本仓库的构建文件（不执行原包下载旧原生库的 build.gradle）', () {
    final settings = File('android/settings.gradle.kts').readAsStringSync();
    expect(settings, contains('findProject(":media_kit_libs_android_video")'));
    expect(settings, contains('file("media_kit_libs_android_video")'));
    final build = File('android/media_kit_libs_android_video/build.gradle.kts')
        .readAsStringSync();
    expect(build, contains('rootProject.file("libmpv.lock")'));
    expect(build, contains('sha256 mismatch'));
  });

  test('iOS 改用本仓库的替代包（podspec 按 ios/libmpv.lock 下载，不执行原包下载旧原生库的 Makefile）', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec,
      matches(
        RegExp(
          r'\n  media_kit_libs_ios_video:\r?\n    path: ios/media_kit_libs_ios_video\r?\n',
        ),
      ),
    );
    final lock = File('pubspec.lock').readAsStringSync();
    expect(
      lock,
      matches(
        RegExp(
          r'\n  media_kit_libs_ios_video:\r?\n    dependency: "direct main"\r?\n'
          r'    description:\r?\n      path: "ios/media_kit_libs_ios_video"',
        ),
      ),
    );
    const dir = 'ios/media_kit_libs_ios_video/ios';
    final podspec = File(
      '$dir/media_kit_libs_ios_video.podspec',
    ).readAsStringSync();
    expect(podspec, contains("File.expand_path(__dir__), 'fetch_libmpv.sh'"));
    expect(
      podspec,
      contains("s.vendored_frameworks = 'Frameworks/Mpv.xcframework'"),
    );
    expect(podspec, isNot(contains('system("make")')));
    final fetch = File('$dir/fetch_libmpv.sh').readAsStringSync();
    expect(fetch, contains(r'LOCK=$(cd "$HERE/../.." && pwd)/libmpv.lock'));
    expect(fetch, contains('sha256 mismatch'));
    expect(fetch, contains("--proto '=https' --proto-redir '=https'"));
  });
}
