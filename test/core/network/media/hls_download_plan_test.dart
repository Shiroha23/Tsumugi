import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/network/media/hls_download_plan.dart';
import 'package:tsumugi/core/network/media/hls_playlist.dart';

final _base = Uri.parse('https://video.example.com/show/1/master.m3u8?sig=abc');

void main() {
  group('selectHlsDownload', () {
    test('picks the highest BANDWIDTH, default audio and all subtitles', () {
      final s = selectHlsDownload('''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="日本語",LANGUAGE="ja",URI="a/ja.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",DEFAULT=YES,URI="a/en.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="other",NAME="x",DEFAULT=YES,URI="a/x.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="中文",LANGUAGE="zh",URI="s/zh.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English",LANGUAGE="en",URI="s/en.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="no uri"
#EXT-X-STREAM-INF:BANDWIDTH=500000,RESOLUTION=640x360,AUDIO="aud",SUBTITLES="subs"
low.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,AVERAGE-BANDWIDTH=1500000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="aud",SUBTITLES="subs"
high.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720
same.m3u8
''', _base)!;
      expect(
        s.variant.uri.toString(),
        'https://video.example.com/show/1/high.m3u8',
      );
      expect(s.variant.bandwidth, 2000000);
      expect(s.variant.resolution, '1280x720');
      expect(s.variant.codecs, 'avc1.4d401f,mp4a.40.2');
      expect(s.audio?.name, 'English');
      expect(s.audio?.uri?.path, '/show/1/a/en.m3u8');
      expect([for (final t in s.subtitles) t.name], ['中文', 'English']);
    });

    test('first audio when none is default; muxed audio is not separate', () {
      final s = selectHlsDownload('''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="a1",URI="a1.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="a2",URI="a2.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="muxed",NAME="m",DEFAULT=YES
#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="aud"
v1.m3u8
''', _base)!;
      expect(s.audio?.name, 'a1');
      final muxed = selectHlsDownload('''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="muxed",NAME="m",DEFAULT=YES
#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO="muxed"
v1.m3u8
''', _base)!;
      expect(muxed.audio, isNull);
      expect(muxed.subtitles, isEmpty);
    });

    test('media playlist is not a master', () {
      expect(
        selectHlsDownload(
          '#EXTM3U\n#EXTINF:2,\nseg.ts\n#EXT-X-ENDLIST\n',
          _base,
        ),
        isNull,
      );
    });

    test('大量 URI 属性与未闭合引号在宽松时限内解析', () {
      final attributes = ',URI="' * 166667;
      final text =
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1$attributes\nv.m3u8\n';
      final watch = Stopwatch()..start();
      final selection = selectHlsDownload(text, _base);
      watch.stop();
      expect(selection?.variant.uri, _base.resolve('v.m3u8'));
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('变体与媒体轨共用条目额度，混流轨也计数', () {
      const variant = '#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n';
      const rendition = '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="a"\n';
      const text = '#EXTM3U\n$variant$rendition';
      expect(selectHlsDownload(text, _base, maxEntries: 2), isNotNull);
      expect(
        () => selectHlsDownload(text, _base, maxEntries: 1),
        throwsA(isA<HlsLimitException>()),
      );
      expect(
        () => selectHlsDownload('$text${variant * 999}', _base),
        throwsA(isA<HlsLimitException>()),
      );
    });

    test('主播放列表条目数未超限时仍受展开字节上限约束', () {
      final base = Uri.parse(
        'https://video.example.com/${'p' * 32768}/main.m3u8',
      );
      final text =
          '#EXTM3U\n${'#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n' * 600}';
      expect(
        () => selectHlsDownload(text, base),
        throwsA(isA<HlsLimitException>()),
      );
    });
  });

  group('parseHlsMediaPlaylist', () {
    test('部分分片、预加载提示与密钥不占下载条目额度', () {
      const segments = '''
#EXT-X-PART:DURATION=0.5,URI="p1.m4s"
#EXT-X-PART:DURATION=0.5,URI="p2.m4s"
#EXT-X-PRELOAD-HINT:TYPE=PART,URI="p3.m4s"
#EXTINF:1,
s1.m4s
#EXT-X-KEY:METHOD=AES-128,URI="key.bin"
#EXTINF:1,
s2.m4s
''';
      const text = '#EXTM3U\n$segments';
      final playlist = parseHlsMediaPlaylist(
        '$text#EXT-X-ENDLIST\n',
        _base,
        maxItems: 2,
      );
      expect(playlist.items.map((item) => item.uri.pathSegments.last), [
        's1.m4s',
        's2.m4s',
      ]);
      expect(playlist.items.last.aes?.keyUri, _base.resolve('key.bin'));
      expect(
        () => parseHlsMediaPlaylist(
          '$text#EXTINF:1,\ns3.m4s\n#EXT-X-ENDLIST\n',
          _base,
          maxItems: 2,
        ),
        throwsA(isA<HlsItemLimitException>()),
      );
      expect(
        () => parseHlsMediaPlaylist(
          '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n$segments#EXT-X-ENDLIST\n',
          _base,
          maxItems: 2,
        ),
        throwsA(isA<HlsItemLimitException>()),
      );
    });

    for (final (name, prefix, uri) in [
      ('the first segment', '', 'a.mp4'),
      (
        'a different resource',
        '#EXT-X-BYTERANGE:10@5\n#EXTINF:1,\na.mp4\n',
        'b.mp4',
      ),
      (
        'a whole segment in between',
        '#EXT-X-BYTERANGE:10@5\n#EXTINF:1,\na.mp4\n#EXTINF:1,\na.mp4\n',
        'a.mp4',
      ),
    ]) {
      test('rejects an implicit byte range after $name', () {
        expect(
          () => parseHlsMediaPlaylist(
            '#EXTM3U\n$prefix#EXT-X-BYTERANGE:10\n#EXTINF:1,\n$uri\n#EXT-X-ENDLIST\n',
            _base,
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              '分片的字节区间无效',
            ),
          ),
        );
      });
    }

    test('implicit byte ranges continue on the same resolved URI', () {
      final p = parseHlsMediaPlaylist('''
#EXTM3U
#EXT-X-BYTERANGE:10@5
#EXTINF:1,
a.mp4
#EXT-X-BYTERANGE:20
#EXTINF:1,
https://video.example.com/show/1/a.mp4
#EXT-X-ENDLIST
''', _base);
      expect(p.items.map((i) => i.range), [(5, 10), (15, 20)]);
    });

    test('map attributes cannot select a different URI entry', () {
      final p = parseHlsMediaPlaylist('''
#EXTM3U
#EXTINF:1,
first.mp4
#EXT-X-MAP:X-LABEL="@@0@@",URI="init.mp4",BYTERANGE="10@5"
#EXTINF:1,
second.mp4
#EXT-X-ENDLIST
''', _base);
      expect(p.items[1].kind, HlsItemKind.init);
      expect(p.items[1].uri, _base.resolve('init.mp4'));
      expect(p.items[1].range, (5, 10));
    });

    for (final (name, value, expected) in [
      ('uses the first real BYTERANGE on a map', '10@5', (5, 10)),
      ('ignores and rejects a malformed map BYTERANGE', 'bad', null),
    ]) {
      test(name, () {
        final text =
            '''
#EXTM3U
#EXT-X-MAP:X-LABEL="hint,BYTERANGE=4@9,end",URI="init.mp4",BYTERANGE="$value",BYTERANGE="2@1"
#EXTINF:1,
sample.mp4
#EXT-X-ENDLIST
''';
        final ranges = <(int, int)>[];
        rewriteHlsPlaylist(
          text,
          base: _base,
          onByteRange: (o, n) => ranges.add((o, n)),
          map: (_, _, [_]) => 'local',
        );
        if (expected == null) {
          expect(ranges, isEmpty);
          expect(
            () => parseHlsMediaPlaylist(text, _base),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'message',
                '初始化分片的字节区间无效',
              ),
            ),
          );
        } else {
          expect(ranges, [expected]);
          expect(
            parseHlsMediaPlaylist(text, _base).items.first.range,
            expected,
          );
        }
      });
    }

    test('encrypted map ignores BYTERANGE text inside an attribute', () {
      final p = parseHlsMediaPlaylist('''
#EXTM3U
#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x01
#EXT-X-MAP:X-LABEL="hint,BYTERANGE=4@9,end",URI="init.mp4"
#EXTINF:1,
sample.mp4
#EXT-X-ENDLIST
''', _base);
      final init = p.items.first;
      expect(init.kind, HlsItemKind.init);
      expect(init.aes, isNotNull);
      expect(init.range, isNull);
    });

    test('marker-shaped upstream URIs are resolved as ordinary URIs', () {
      final p = parseHlsMediaPlaylist('''
#EXTM3U
#EXT-X-MAP:X-LABEL="@@99@@",URI="@@98@@"
#EXTINF:1,
@@99@@
#EXT-X-ENDLIST
''', _base);
      expect(p.items.map((i) => i.uri), [
        _base.resolve('@@98@@'),
        _base.resolve('@@99@@'),
      ]);
    });

    test('map without a quoted URI is dropped and rejected', () {
      // 不带引号的 URI 在改写时整行删除，初始化分片数对不上，按不受支持拒绝。
      expect(
        () => parseHlsMediaPlaylist('''
#EXTM3U
#EXT-X-MAP:URI=@@99@@
#EXTINF:1,
sample.mp4
#EXT-X-ENDLIST
''', _base),
        throwsA(isA<HlsUnsupportedException>()),
      );
    });

    test('segments, durations, AES-128, map, byte ranges, discontinuity', () {
      final p = parseHlsMediaPlaylist('''
#EXTM3U
#EXT-X-TARGETDURATION:4
#EXT-X-MEDIA-SEQUENCE:5
#EXT-X-MAP:URI="init.mp4"
#EXTINF:4.004,
seg5.m4s?token=1
#EXT-X-DISCONTINUITY
#EXT-X-BYTERANGE:1000@0
#EXTINF:3.5,title
all.m4s
#EXT-X-BYTERANGE:500
#EXTINF:2,
all.m4s
#EXT-X-KEY:METHOD=AES-128,URI="key.bin"
#EXTINF:2,
enc.ts
#EXT-X-KEY:METHOD=NONE
#EXTINF:1,
https://cdn.example.com/last.ts
#EXT-X-DATERANGE:ID="ad",X-ASSET-LIST="https://ads.example.com/x"
#EXT-X-ENDLIST
''', _base);
      expect(p.mediaSequence, 5);
      expect(p.segmentCount, 5);
      final items = p.items;
      expect(items.first.kind, HlsItemKind.init);
      expect(items.first.uri.path, '/show/1/init.mp4');
      expect(items[1].duration, 4.004);
      expect(items[1].uri.query, 'token=1');
      expect(items[2].discontinuity, isTrue);
      expect(items[2].range, (0, 1000));
      expect(items[3].range, (1000, 500));
      expect(items[4].aes?.keyUri?.path, '/show/1/key.bin');
      // IV 缺省时为媒体序号（第 4 个分片：5 + 3 = 8）。
      expect(items[4].aes?.iv.last, 8);
      expect(items[5].aes, isNull);
      expect(items[5].uri.host, 'cdn.example.com');
    });

    test('live playlists cannot be downloaded', () {
      expect(
        () => parseHlsMediaPlaylist('#EXTM3U\n#EXTINF:2,\nseg.ts\n', _base),
        throwsA(isA<HlsUnsupportedException>()),
      );
    });

    test('SAMPLE-AES and other methods are unsupported', () {
      for (final method in ['SAMPLE-AES', 'SAMPLE-AES-CTR', 'X-CUSTOM']) {
        expect(
          () => parseHlsMediaPlaylist(
            '#EXTM3U\n#EXT-X-KEY:METHOD=$method,URI="k"\n#EXTINF:2,\nseg.ts\n#EXT-X-ENDLIST\n',
            _base,
          ),
          throwsA(isA<HlsUnsupportedException>()),
          reason: method,
        );
      }
    });

    test('AES-128 with byte ranges or missing IV on map is unsupported', () {
      expect(
        () => parseHlsMediaPlaylist(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXT-X-BYTERANGE:10@0\n#EXTINF:2,\nseg.ts\n#EXT-X-ENDLIST\n',
          _base,
        ),
        throwsA(isA<HlsUnsupportedException>()),
      );
      expect(
        () => parseHlsMediaPlaylist(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="k"\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\nseg.ts\n#EXT-X-ENDLIST\n',
          _base,
        ),
        throwsA(isA<HlsUnsupportedException>()),
      );
    });

    test('non-http segment addresses are unsupported', () {
      expect(
        () => parseHlsMediaPlaylist(
          '#EXTM3U\n#EXTINF:2,\nfile:///etc/passwd\n#EXT-X-ENDLIST\n',
          _base,
        ),
        throwsA(isA<HlsUnsupportedException>()),
      );
    });

    test('format errors', () {
      expect(
        () => parseHlsMediaPlaylist('not a playlist', _base),
        throwsFormatException,
      );
      expect(
        () => parseHlsMediaPlaylist('#EXTM3U\nseg.ts\n#EXT-X-ENDLIST\n', _base),
        throwsFormatException,
      );
      expect(
        () => parseHlsMediaPlaylist('#EXTM3U\n#EXT-X-ENDLIST\n', _base),
        throwsFormatException,
      );
    });

    test('大量分片后遇到无效 EXTINF 仍能及时报错', () {
      final segments = '#EXTINF:1,\nseg.ts\n' * 60000;
      final text = '#EXTM3U\n$segments#EXTINF:x,\nlast.ts\n#EXT-X-ENDLIST\n';
      final watch = Stopwatch()..start();
      expect(() => parseHlsMediaPlaylist(text, _base), throwsFormatException);
      watch.stop();
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });

  test('strippedHlsUrl drops query and fragment', () {
    expect(
      strippedHlsUrl(
        Uri.parse('https://cdn.example.com:8443/a/b.ts?sig=1&t=2#x'),
      ),
      'https://cdn.example.com:8443/a/b.ts',
    );
  });

  test('parseHlsAttributes handles quoted commas', () {
    expect(parseHlsAttributes('BANDWIDTH=1,CODECS="a,b",NAME="x=y"'), {
      'BANDWIDTH': '1',
      'CODECS': 'a,b',
      'NAME': 'x=y',
    });
  });

  test('SAMPLE-AES with extra URI attributes is still rejected', () {
    // rewriteHlsPlaylist 会删掉带其他 `…URI=` 属性的整行：不能因此当成没有加密。
    expect(
      () => parseHlsMediaPlaylist(
        '#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k",X-KEYURI="skd://x"\n'
        '#EXTINF:2,\nseg.ts\n#EXT-X-ENDLIST\n',
        _base,
      ),
      throwsA(isA<HlsUnsupportedException>()),
    );
  });

  test('infinite EXTINF is a format error', () {
    for (final d in ['Infinity', '1e400', 'NaN', '-1']) {
      expect(
        () => parseHlsMediaPlaylist(
          '#EXTM3U\n#EXTINF:$d,\nseg.ts\n#EXT-X-ENDLIST\n',
          _base,
        ),
        throwsFormatException,
        reason: d,
      );
    }
  });
}
