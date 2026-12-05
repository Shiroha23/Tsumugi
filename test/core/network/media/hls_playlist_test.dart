import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/media/hls_playlist.dart';

void main() {
  final base = Uri.parse('http://video.example.com/show/1/hls/index.m3u8');
  final seen = <(Uri?, HlsUriKind)>[];
  final aesSeen = <HlsAes128?>[];
  String map(Uri? uri, HlsUriKind kind, [HlsAes128? aes]) {
    seen.add((uri, kind));
    aesSeen.add(aes);
    return 'http://127.0.0.1:1/t/${seen.length - 1}';
  }

  setUp(() {
    seen.clear();
    aesSeen.clear();
  });

  group('hlsHasEndList', () {
    test('只认去掉首尾空白后完整匹配的标签行', () {
      expect(hlsHasEndList('#EXTM3U\n#EXT-X-ENDLIST\n'), isTrue);
      expect(hlsHasEndList('#EXTM3U\n\n \t#EXT-X-ENDLIST\t \n\n'), isTrue);
      expect(hlsHasEndList('#EXTM3U\r\n #EXT-X-ENDLIST \r\n'), isTrue);
      expect(hlsHasEndList('#EXTM3U\r #EXT-X-ENDLIST \rseg.ts'), isTrue);
      expect(hlsHasEndList('#EXTM3U\n#EXT-X-ENDLIST'), isTrue);
      expect(hlsHasEndList('#EXTM3U\nseg.ts\n'), isFalse);
      expect(
        hlsHasEndList(
          '#EXTM3U\n#EXT-X-ENDLISTX\n# EXT-X-ENDLIST\n'
          '#EXT-X-ENDLIST extra\nseg.ts#EXT-X-ENDLIST\n',
        ),
        isFalse,
      );
    });

    test('百万行空白上为线性时间', () {
      for (final blank in ['\n', ' \n']) {
        final text = '#EXTM3U\n${blank * 1000000}x';
        final watch = Stopwatch()..start();
        final endList = hlsHasEndList(text);
        watch.stop();
        expect(endList, isFalse);
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      }
    });
  });

  test('rewriteHlsPlaylist 在线性时间内处理大量空行与超长无效字节区间', () {
    final text =
        '#EXTM3U\n${'\n' * 1000000}'
        '#EXT-X-BYTERANGE:${'9' * 1000000}x\n#EXTINF:1,\nseg.ts\n';
    final watch = Stopwatch()..start();
    final out = rewriteHlsPlaylist(
      text,
      base: base,
      map: (uri, kind, [aes]) => uri.toString(),
      onByteRange: (_, _) => fail('无效字节区间应被忽略'),
    );
    watch.stop();
    expect(out, endsWith('#EXTINF:1,\n${base.resolve('seg.ts')}\n'));
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('地址上限计入 URI 属性和 null 地址，恰好达上限时改写结果不变', () {
    const text =
        '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n'
        '#EXT-X-BYTERANGE:10@0\n#EXTINF:1,\na.ts\n#EXTINF:1,\nb.ts\n';
    final expected = rewriteHlsPlaylist(text, base: base, map: map);
    seen.clear();
    aesSeen.clear();
    expect(
      rewriteHlsPlaylist(text, base: base, map: map, maxUris: 4),
      expected,
    );
    expect(seen, [
      (base.resolve('init.mp4'), HlsUriKind.init),
      (null, HlsUriKind.media),
      (base.resolve('b.ts'), HlsUriKind.media),
    ]);
    seen.clear();
    aesSeen.clear();
    expect(
      () => rewriteHlsPlaylist(text, base: base, map: map, maxUris: 3),
      throwsA(isA<HlsLimitException>()),
    );
    expect(seen, hasLength(2));
  });

  test('长基址下百万行短相对地址触发上限并及时拒绝', () {
    final longBase = Uri.parse('http://video.example.com/${'p' * 4096}/a.m3u8');
    final text = '#EXTM3U\n${'a\n' * 1000000}';
    final watch = Stopwatch()..start();
    expect(
      () => rewriteHlsPlaylist(text, base: longBase, map: map, maxUris: 10),
      throwsA(isA<HlsLimitException>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    expect(seen, hasLength(10));
  });

  test('条数未超限时长基址仍触发展开字节上限，正常基址可改写', () {
    const maxUris = 20000;
    const segmentCount = 19000;
    final longBase = Uri.parse('http://video.example.com/${'p' * 4096}/a.m3u8');
    final normalBase = Uri.parse(
      'http://video.example.com/${'p' * 260}/a.m3u8',
    );
    final playlist = StringBuffer('#EXTM3U\n');
    for (var i = 0; i < segmentCount; i++) {
      playlist.writeln('s$i.ts');
    }
    final text = playlist.toString();
    final watch = Stopwatch()..start();
    expect(
      () =>
          rewriteHlsPlaylist(text, base: longBase, map: map, maxUris: maxUris),
      throwsA(isA<HlsLimitException>()),
    );
    watch.stop();
    expect(watch.elapsed, lessThan(const Duration(seconds: 15)));
    expect(seen.length, inInclusiveRange(1, 5000));

    seen.clear();
    aesSeen.clear();
    rewriteHlsPlaylist(text, base: normalBase, map: map, maxUris: maxUris);
    expect(seen, hasLength(segmentCount));
    expect(seen.last.$1, normalBase.resolve('s18999.ts'));
  });

  test('分片轮换 AES-128 密钥时，密钥也计入地址数上限', () {
    const maxUris = 20000;
    final playlist = StringBuffer('#EXTM3U\n');
    for (var i = 0; i <= maxUris ~/ 2; i++) {
      playlist.writeln('#EXT-X-KEY:METHOD=AES-128,URI="k$i.bin"');
      playlist.writeln('s$i.ts');
    }
    expect(
      () => rewriteHlsPlaylist(
        playlist.toString(),
        base: base,
        map: map,
        maxUris: maxUris,
      ),
      throwsA(isA<HlsLimitException>()),
    );
    expect(seen, hasLength(maxUris ~/ 2));
  });

  test('未使用的 AES-128 密钥不计数，复用的密钥只计一次', () {
    const text =
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="unused.bin"\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\na.ts\nb.ts\n';
    rewriteHlsPlaylist(text, base: base, map: map, maxUris: 3);
    expect(seen, hasLength(2));
    expect(aesSeen.map((aes) => aes?.keyUri), [
      base.resolve('key.bin'),
      base.resolve('key.bin'),
    ]);
  });

  test('首次使用 AES-128 密钥时计入展开字节上限', () {
    final text =
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="${'k' * 512}"\na.ts\n';
    expect(
      () => rewriteHlsPlaylist(text, base: base, map: map, maxUriBytes: 512),
      throwsA(isA<HlsLimitException>()),
    );
    expect(seen, isEmpty);
  });

  test('未加密：分片、初始化分片与字节区间都被改写并基于最终地址解析', () {
    const text = '''
#EXTM3U
#EXT-X-VERSION:7
#EXT-X-TARGETDURATION:2
#EXT-X-MAP:URI="/init.mp4",BYTERANGE="100@0"
#EXTINF:2.0,
seg0.ts
#EXT-X-BYTERANGE:500@100
#EXTINF:2.0,
https://cdn.example.com/seg1.ts?x=1
#EXT-X-ENDLIST
''';
    final out = rewriteHlsPlaylist(text, base: base, map: map);
    expect(seen, [
      (Uri.parse('http://video.example.com/init.mp4'), HlsUriKind.init),
      (
        Uri.parse('http://video.example.com/show/1/hls/seg0.ts'),
        HlsUriKind.media,
      ),
      (Uri.parse('https://cdn.example.com/seg1.ts?x=1'), HlsUriKind.media),
    ]);
    expect(aesSeen, everyElement(isNull));
    expect(
      out,
      contains('#EXT-X-MAP:URI="http://127.0.0.1:1/t/0",BYTERANGE="100@0"'),
    );
    expect(out, contains('#EXT-X-BYTERANGE:500@100'));
    expect(out, isNot(contains('example.com')));
  });

  test('AES-128：密钥行不输出，分片带上密钥地址与 IV（显式或媒体序号）', () {
    const text = '''
#EXTM3U
#EXT-X-MEDIA-SEQUENCE:7
#EXT-X-KEY:METHOD=AES-128,URI="k1.bin"
#EXTINF:2,
a.ts
#EXTINF:2,
b.ts
#EXT-X-KEY:METHOD=AES-128,URI="/k2.bin",IV=0x0102
#EXT-X-MAP:URI="init.mp4"
#EXTINF:2,
c.ts
#EXT-X-KEY:METHOD=NONE
#EXTINF:2,
d.ts
''';
    final out = rewriteHlsPlaylist(text, base: base, map: map);
    expect(out, isNot(contains('AES-128')));
    expect(out, contains('#EXT-X-KEY:METHOD=NONE'));
    expect(out, isNot(contains('example.com')));
    final k1 = Uri.parse('http://video.example.com/show/1/hls/k1.bin');
    final k2 = Uri.parse('http://video.example.com/k2.bin');
    List<int> iv(int last, [int prev = 0]) => [
      ...List.filled(14, 0),
      prev,
      last,
    ];
    expect(seen.map((e) => e.$1?.pathSegments.last), [
      'a.ts',
      'b.ts',
      'init.mp4',
      'c.ts',
      'd.ts',
    ]);
    expect(aesSeen[0], HlsAes128(k1, Uint8List.fromList(iv(7))));
    expect(aesSeen[1], HlsAes128(k1, Uint8List.fromList(iv(8))));
    expect(aesSeen[2], HlsAes128(k2, Uint8List.fromList(iv(2, 1))));
    expect(aesSeen[3], HlsAes128(k2, Uint8List.fromList(iv(2, 1))));
    expect(aesSeen[4], isNull);
  });

  test('AES-128 与字节区间、无效 IV：分片不支持（null 地址）', () {
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k.bin"\n'
      '#EXT-X-BYTERANGE:10@0\n#EXTINF:1,\na.ts\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="k.bin",IV=0xZZ\n#EXTINF:1,\nb.ts\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="k.bin"\n#EXT-X-MAP:URI="i.mp4"\n',
      base: base,
      map: map,
    );
    expect(seen, [(null, HlsUriKind.media), (null, HlsUriKind.media)]);
  });

  test('SAMPLE-AES 等其他加密方式：密钥地址照常改写，由播放器经代理取得', () {
    final out = rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k.bin"\n#EXTINF:1,\na.ts\n',
      base: base,
      map: map,
    );
    expect(seen.first.$2, HlsUriKind.key);
    expect(aesSeen, everyElement(isNull));
    expect(
      out,
      contains('#EXT-X-KEY:METHOD=SAMPLE-AES,URI="http://127.0.0.1:1/t/0"'),
    );
  });

  test('字幕 EXT-X-MEDIA 标记为字幕播放列表', () {
    rewriteHlsPlaylist(
      '#EXTM3U\n'
      '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="ja",URI="s.m3u8"\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="ja",URI="a.m3u8"\n',
      base: base,
      map: map,
    );
    expect(seen.map((e) => e.$2), [
      HlsUriKind.subtitlePlaylist,
      HlsUriKind.playlist,
    ]);
  });

  group('parseHlsAttributes', () {
    test('引号内的逗号与等号；同名取第一个；畸形部分忽略', () {
      expect(
        parseHlsAttributes(
          'TYPE=SUBTITLES, NAME="a,b=c",bad,lower=1,TYPE=AUDIO,URI="u"',
        ),
        {'TYPE': 'SUBTITLES', 'NAME': 'a,b=c', 'URI': 'u'},
      );
      // 引号未闭合：其后都不可信。
      expect(parseHlsAttributes('A=1,NAME="x,URI=y'), {'A': '1'});
      expect(parseHlsAttributes(''), isEmpty);
    });

    test('畸形长串上为线性时间（审查意见：正则会超平方）', () {
      final watch = Stopwatch()..start();
      final long = 'A' * 2000000;
      expect(parseHlsAttributes(long), isEmpty);
      expect(parseHlsAttributes('X=1,$long'), {'X': '1'});
      expect(parseHlsAttributes('${'A-' * 500000}=1'), hasLength(1));
      // 一行百万字符的 EXT-X-MEDIA 照常改写。
      rewriteHlsPlaylist(
        '#EXTM3U\n#EXT-X-MEDIA:$long\n',
        base: base,
        map: map,
        onSubtitleRendition: (_) {},
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });

  test('hlsPreferredSubtitleGroup：BANDWIDTH 最高的变体引用的组（相同时取先出现的）', () {
    expect(
      hlsPreferredSubtitleGroup(
        '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=100,SUBTITLES="low"\nlow.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900,SUBTITLES="high"\nhigh.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900,SUBTITLES="later"\nlater.m3u8\n',
      ),
      'high',
    );
    expect(
      hlsPreferredSubtitleGroup(
        '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n',
      ),
      isNull,
    );
    expect(hlsPreferredSubtitleGroup('#EXTM3U\n#EXTINF:1,\na.ts\n'), isNull);
  });

  group('onSubtitleRendition（#84：字幕轨不交给播放器）', () {
    test('字幕轨整行不输出，地址照常登记并连同名称 / 语言报告；其他 EXT-X-MEDIA 不变', () {
      final found = <HlsSubtitleRendition>[];
      final out = rewriteHlsPlaylist(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="中文",LANGUAGE="zh",URI="s/zh.m3u8"\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="ja",URI="a.m3u8"\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="no uri"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="a",SUBTITLES="s"\nv.m3u8\n',
        base: base,
        map: map,
        onSubtitleRendition: found.add,
      );
      expect(found, hasLength(1));
      expect(found.single.name, '中文');
      expect(found.single.language, 'zh');
      expect(seen.first.$2, HlsUriKind.subtitlePlaylist);
      expect(
        seen.first.$1,
        Uri.parse('http://video.example.com/show/1/hls/s/zh.m3u8'),
      );
      expect(found.single.url, 'http://127.0.0.1:1/t/0');
      expect(out, isNot(contains('SUBTITLES,')));
      expect(out, contains('#EXT-X-MEDIA:TYPE=AUDIO'));
      // 变体的 SUBTITLES 属性保留（FFmpeg 找不到组时忽略）。
      expect(out, contains('SUBTITLES="s"'));
    });

    test('不给回调时与之前相同：字幕轨照常输出', () {
      final out = rewriteHlsPlaylist(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="ja",URI="s.m3u8"\n',
        base: base,
        map: map,
      );
      expect(out, contains('#EXT-X-MEDIA:TYPE=SUBTITLES'));
    });

    test('TYPE 按属性解析：引号内的“TYPE=SUBTITLES”不算', () {
      final found = <HlsSubtitleRendition>[];
      final out = rewriteHlsPlaylist(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:NAME="x,TYPE=SUBTITLES",TYPE=AUDIO,GROUP-ID="a",URI="a.m3u8"\n',
        base: base,
        map: map,
        onSubtitleRendition: found.add,
      );
      expect(found, isEmpty);
      expect(seen.single.$2, HlsUriKind.playlist);
      expect(out, contains('TYPE=AUDIO'));
    });

    test('名称 / 语言去掉控制字符与方向控制符，最多 64 个字符，空的为 null', () {
      final rlo = String.fromCharCode(0x202E);
      final bell = String.fromCharCode(7);
      final found = <HlsSubtitleRendition>[];
      rewriteHlsPlaylist(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME=" a${rlo}b$bell ",LANGUAGE="$rlo",URI="1.m3u8"\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="${'字' * 100}",URI="2.m3u8"\n',
        base: base,
        map: map,
        onSubtitleRendition: found.add,
      );
      expect(found[0].name, 'ab');
      expect(found[0].language, isNull);
      expect(found[1].name, '字' * HlsSubtitleRendition.maxLabelLength);
    });
  });

  test('主播放列表：变体与 EXT-X-MEDIA 被标记为子播放列表', () {
    const text =
        '#EXTM3U\r\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="ja",URI="audio/ja.m3u8"\r\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1000,AUDIO="a"\r\n'
        'low/index.m3u8\r\n'
        '#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=100,URI="iframe.m3u8"\r\n';
    final out = rewriteHlsPlaylist(text, base: base, map: map);
    expect(seen.map((e) => e.$2), [
      HlsUriKind.playlist,
      HlsUriKind.playlist,
      HlsUriKind.playlist,
    ]);
    expect(
      seen[1].$1,
      Uri.parse('http://video.example.com/show/1/hls/low/index.m3u8'),
    );
    expect(out, isNot(contains('example.com')));
    expect(out, isNot(contains('\r')));
  });

  test('onByteRange 不报告无效区间，仍映射分片与初始化分片', () {
    final ranges = <(int, int)>[];
    final kinds = <HlsUriKind>[];
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-MAP:URI="i.mp4",BYTERANGE="0@0"\n'
      '#EXT-X-BYTERANGE:2@9007199254740991\n#EXTINF:1,\na.mp4\n'
      '#EXT-X-BYTERANGE:9999999999999999999999@0\n#EXTINF:1,\nb.mp4\n',
      base: base,
      onByteRange: (o, n) => ranges.add((o, n)),
      map: (uri, kind, [aes]) {
        expect(uri, isNotNull);
        kinds.add(kind);
        return 'local';
      },
    );
    expect(ranges, isEmpty);
    expect(kinds, [HlsUriKind.init, HlsUriKind.media, HlsUriKind.media]);
  });

  test('onByteRange：分片与初始化分片的区间（省略起点时接着上一个区间）', () {
    final ranges = <(int, int, HlsUriKind)>[];
    (int, int)? pending;
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-MAP:URI="i.mp4",BYTERANGE="700@50"\n'
      '#EXT-X-MAP:URI="j.mp4",BYTERANGE="30"\n'
      '#EXT-X-BYTERANGE:100@1000\n#EXTINF:1,\na.mp4\n'
      '#EXT-X-BYTERANGE:200\n#EXTINF:1,\na.mp4\n'
      '#EXTINF:1,\nb.mp4\n',
      base: base,
      onByteRange: (o, n) => pending = (o, n),
      map: (uri, kind, [aes]) {
        if (pending case (final o, final n)?) ranges.add((o, n, kind));
        pending = null;
        return map(uri, kind, aes);
      },
    );
    expect(ranges, [
      (50, 700, HlsUriKind.init),
      (0, 30, HlsUriKind.init),
      (1000, 100, HlsUriKind.media),
      (1100, 200, HlsUriKind.media),
    ]);
    expect(seen, hasLength(4 + 1));
  });

  test('只有 STREAM-INF 之后的第一行是子播放列表', () {
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n\na.m3u8\n#EXTINF:1,\nb.ts\n',
      base: base,
      map: map,
    );
    expect(seen.map((e) => e.$2), [HlsUriKind.playlist, HlsUriKind.media]);
  });

  test('可能带其他地址的标签与普通注释被删除', () {
    const text = '''
#EXTM3U
# comment with http://evil.example.net/
#EXT-X-SESSION-DATA:DATA-ID="x",URI="http://evil.example.net/data.json"
#EXT-X-CONTENT-STEERING:SERVER-URI="http://evil.example.net/steer"
#EXT-X-DATERANGE:ID="ad",START-DATE="2026-01-01T00:00:00Z",X-ASSET-URI="http://evil.example.net/ad.m3u8"
#EXT-X-DATERANGE:ID="ad2",START-DATE="2026-01-01T00:00:00Z",X-ASSET-LIST="http://evil.example.net/ads.json"
#EXT-X-DEFINE:NAME="host",VALUE="http://evil.example.net"
#EXT-X-CUE-OUT:30
#EXT-X-PRELOAD-HINT:TYPE=PART,URI="part.mp4"
#EXT-X-FOO:uri=http://evil.example.net/
#EXTINF:1,
a.ts
''';
    final out = rewriteHlsPlaylist(text, base: base, map: map);
    expect(out, isNot(contains('evil')));
    expect(out, isNot(contains('comment')));
    expect(seen.map((e) => e.$1?.path), [
      '/show/1/hls/part.mp4',
      '/show/1/hls/a.ts',
    ]);
    expect(seen.map((e) => e.$2), [HlsUriKind.part, HlsUriKind.media]);
  });

  test('SERVER-URI 不被当作 URI 属性改写', () {
    final out = rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-UNKNOWN:SERVER-URI="http://evil.example.net/",URI="x"\n',
      base: base,
      map: map,
    );
    expect(out.trim(), '#EXTM3U');
  });

  test('无法解析的地址以 null 交给 map', () {
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXTINF:1,\nhttp://[::1\n',
      base: base,
      map: map,
    );
    expect(seen.single, (null, HlsUriKind.media));
  });

  test('非 http(s) 地址原样解析后交给 map（由调用方拒绝）', () {
    rewriteHlsPlaylist(
      '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k"\n#EXTINF:1,\nfile:///etc/passwd\n',
      base: base,
      map: map,
    );
    expect(seen.map((e) => e.$1?.scheme), ['skd', 'file']);
  });

  test('不是播放列表时抛出 FormatException', () {
    expect(
      () => rewriteHlsPlaylist('<MPD/>', base: base, map: map),
      throwsFormatException,
    );
    expect(
      rewriteHlsPlaylist('﻿\n#EXTM3U\n', base: base, map: map),
      '#EXTM3U\n',
    );
  });

  test('looksLikeWebVtt：WEBVTT 之后必须是空白或结尾', () {
    final nl = String.fromCharCode(10);
    final cr = String.fromCharCode(13);
    final tab = String.fromCharCode(9);
    const bom = [0xEF, 0xBB, 0xBF];
    for (final ok in [
      'WEBVTT',
      'WEBVTT$nl$nl',
      'WEBVTT - x$nl',
      'WEBVTT$tab',
      'WEBVTT$cr$nl',
    ]) {
      expect(looksLikeWebVtt(utf8.encode(ok)), isTrue, reason: ok);
    }
    expect(looksLikeWebVtt([...bom, ...utf8.encode('WEBVTT$nl')]), isTrue);
    expect(looksLikeWebVtt([...bom, ...utf8.encode('WEBVTT')]), isTrue);
    for (final bad in ['WEBVTTbroken', 'WEBVTT-x', ' WEBVTT', 'WEBVT', '']) {
      expect(looksLikeWebVtt(utf8.encode(bad)), isFalse, reason: bad);
    }
  });

  test('looksLikeHlsPlaylist', () {
    expect(looksLikeHlsPlaylist(utf8.encode('#EXTM3U\n')), isTrue);
    expect(
      looksLikeHlsPlaylist([0xEF, 0xBB, 0xBF, ...utf8.encode(' \n#EXTM3U')]),
      isTrue,
    );
    expect(looksLikeHlsPlaylist(utf8.encode('#EXTM3')), isFalse);
    expect(looksLikeHlsPlaylist([0x47, 0x40, 0x11]), isFalse);
  });
}
