// ios/media_kit_libs_ios_video/ios/fetch_libmpv.sh（iOS 构建时安装自建 libmpv，architecture §6.4.6 第 2 项）的行为：
// 用放在缓存中的本地 zip 夹具运行脚本（不访问网络），检查安装、缓存命中、损坏后重装、坏 zip 被拒且原有安装保留、
// 锁被占用时超时失败、清理其他修订的缓存。
//
// 需要 bash / shasum / python3 与真正的符号链接：在 Windows 上跳过（CI 的检查任务在 Linux 上运行）。
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

const tag = 'libmpv-ios-0.42.0-ff8.1.3-r1';
const xc = '$tag/Mpv.xcframework';
const releases =
    'https://github.com/Shiroha23/Tsumugi-libmpv/releases/download/';

/// 结构与 Release 相同的小 zip；[extra] 追加条目，[dropSimulator] 去掉模拟器切片。
List<int> fixtureZip({
  List<(String, int)> extra = const [],
  bool dropSimulator = false,
}) {
  final archive = Archive();
  void add(String name, String content, {int mode = 0x81A4}) =>
      archive.add(ArchiveFile.string(name, content)..mode = mode);
  add('$tag/BUILD_INFO.txt', 'info');
  add('$xc/Info.plist', 'xcframework plist');
  for (final slice in [
    'ios-arm64',
    if (!dropSimulator) 'ios-arm64_x86_64-simulator',
  ]) {
    add('$xc/$slice/Mpv.framework/Mpv', 'binary $slice');
    add('$xc/$slice/Mpv.framework/Info.plist', 'plist $slice');
  }
  for (final (name, mode) in extra) {
    add(name, 'x', mode: mode);
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  final skip = Platform.isWindows ? '需要真正的符号链接（在 Linux / macOS 上运行）' : null;
  late Directory root;
  late Directory pkg;

  Directory fw() => Directory('${pkg.path}/Frameworks');
  File cachedZip() => File('${pkg.path}/.cache/$tag.zip');

  /// 把 [zip] 放进缓存，并写一份以它的 sha256 为准的清单。
  void useZip(List<int> zip) {
    cachedZip()
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(zip);
    File('${root.path}/ios/libmpv.lock').writeAsStringSync(
      'tag\t$tag\n'
      'zip_url\t$releases$tag/$tag.zip\n'
      'zip_sha256\t${sha256.convert(zip)}\n',
    );
  }

  Future<ProcessResult> run({Map<String, String>? env}) =>
      Process.run('bash', ['${pkg.path}/fetch_libmpv.sh'], environment: env);

  List<String> stagingDirs() => pkg
      .listSync()
      .map((e) => e.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
      .where((n) => n.startsWith('.Frameworks.'))
      .toList();

  setUp(() {
    root = Directory.systemTemp.createTempSync('fetch_libmpv');
    pkg = Directory('${root.path}/ios/pkg/ios')..createSync(recursive: true);
    File('ios/media_kit_libs_ios_video/ios/fetch_libmpv.sh')
        .copySync('${pkg.path}/fetch_libmpv.sh');
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('经符号链接的插件目录运行（CocoaPods 的方式）时仍找到应用的 ios/libmpv.lock', () async {
    useZip(fixtureZip());
    // 与 Flutter 相同的布局：ios/.symlinks/plugins/<插件> → 插件包根目录。
    final plugins = Directory('${root.path}/ios/.symlinks/plugins')
      ..createSync(recursive: true);
    Link('${plugins.path}/media_kit_libs_ios_video')
        .createSync('${root.path}/ios/pkg');
    final r = await Process.run('bash', [
      '${plugins.path}/media_kit_libs_ios_video/ios/fetch_libmpv.sh',
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(
      File(
        '${plugins.path}/media_kit_libs_ios_video/ios/Frameworks/.symlinks/mpv/ios/Mpv.framework/Mpv',
      ).readAsStringSync(),
      'binary ios-arm64',
    );
  }, skip: skip);

  test('安装、缓存命中、损坏后从缓存重装，并清理其他修订', () async {
    useZip(fixtureZip());
    File('${pkg.path}/.cache/libmpv-ios-0.41.0-ff8.0.0-r1.zip')
        .writeAsStringSync('old');
    var r = await run();
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('ready'));
    expect(
      File('${fw().path}/Mpv.xcframework/ios-arm64/Mpv.framework/Mpv')
          .readAsStringSync(),
      'binary ios-arm64',
    );
    expect(
      Link('${fw().path}/.symlinks/mpv/ios-simulator').targetSync(),
      '../../Mpv.xcframework/ios-arm64_x86_64-simulator',
    );
    expect(
      File('${fw().path}/Mpv.xcframework/BUILD_INFO.txt').existsSync(),
      isFalse,
    );
    expect(
      Directory('${pkg.path}/.cache')
          .listSync()
          .map((e) => e.path.split('/').last),
      ['$tag.zip'],
    );

    r = await run();
    expect(r.exitCode, 0);
    expect(r.stdout, isNot(contains('ready')), reason: '已安装时不重装');

    File('${fw().path}/Mpv.xcframework/ios-arm64/Mpv.framework/Mpv')
        .writeAsStringSync('');
    Link('${fw().path}/.symlinks/mpv/ios-simulator')
      ..deleteSync()
      ..createSync('../../Mpv.xcframework/ios-arm64');
    r = await run();
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('ready'));
    expect(
      File('${fw().path}/Mpv.xcframework/ios-arm64/Mpv.framework/Mpv')
          .readAsStringSync(),
      'binary ios-arm64',
    );
    expect(
      Link('${fw().path}/.symlinks/mpv/ios-simulator').targetSync(),
      '../../Mpv.xcframework/ios-arm64_x86_64-simulator',
    );
    expect(stagingDirs(), isEmpty);
  }, skip: skip);

  for (final (name, zip) in [
    ('缺少模拟器切片', () => fixtureZip(dropSimulator: true)),
    ('含 .. 的路径', () => fixtureZip(extra: [('$xc/../../evil.txt', 0x81A4)])),
    ('符号链接条目', () => fixtureZip(extra: [('$xc/link', 0xA1FF)])),
    (
      '条目过多',
      () => fixtureZip(
        extra: [for (var i = 0; i < 300; i++) ('$xc/f$i', 0x81A4)],
      ),
    ),
  ]) {
    test('坏的 zip 被拒绝，原有安装保留：$name', () async {
      useZip(fixtureZip());
      expect((await run()).exitCode, 0);
      final before = File('${fw().path}/.libmpv-manifest').readAsStringSync();

      useZip(zip());
      final r = await run();
      expect(r.exitCode, isNot(0));
      expect(r.stderr, contains('fetch_libmpv.sh:'));
      expect(File('${fw().path}/.libmpv-manifest').readAsStringSync(), before);
      expect(stagingDirs(), isEmpty);
      expect(File('${root.path}/ios/evil.txt').existsSync(), isFalse);
      expect(File('${pkg.path}/evil.txt').existsSync(), isFalse);
    }, skip: skip);
  }

  test('锁被其他进程持有时等待超时并失败；持有进程退出后锁自动释放', () async {
    useZip(fixtureZip());
    // 与脚本相同的 flock：持有进程被杀后由内核释放，没有需要接管的残留锁。
    final holder = await Process.start('python3', [
      '-c',
      'import fcntl, sys, time\n'
          'f = open(sys.argv[1], "a")\n'
          'fcntl.flock(f, fcntl.LOCK_EX)\n'
          'print("locked", flush=True)\n'
          'time.sleep(60)',
      '${pkg.path}/.fetch_libmpv.lock',
    ]);
    try {
      await holder.stdout
          .transform(const SystemEncoding().decoder)
          .firstWhere((l) => l.contains('locked'));
      final r = await run(env: {'TSUMUGI_LIBMPV_LOCK_WAIT': '2'});
      expect(r.exitCode, isNot(0));
      expect(r.stderr, contains('timed out'));
      expect(fw().existsSync(), isFalse);
    } finally {
      holder.kill(ProcessSignal.sigkill);
      await holder.exitCode;
    }
    final r = await run(env: {'TSUMUGI_LIBMPV_LOCK_WAIT': '5'});
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(fw().existsSync(), isTrue);
  }, skip: skip);

  test('并发的首次安装互斥：都成功，只安装一次，不留临时文件', () async {
    useZip(fixtureZip());
    final results = await Future.wait([for (var i = 0; i < 4; i++) run()]);
    for (final r in results) {
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    expect(results.where((r) => '${r.stdout}'.contains('ready')), hasLength(1));
    expect(stagingDirs(), isEmpty);
    expect((await run()).stdout, isNot(contains('ready')));
  }, skip: skip);
}
