import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/subtitle/subtitle_parser.dart';

import '../../support/l10n.dart';

const _dir = 'test/fixtures/mock_site/video/subs';

List<int> _bytes(String name) => File('$_dir/$name').readAsBytesSync();

Duration _s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

SubtitleDocument _parseFixture(String name, {SubtitleFormat? declared}) =>
    parseSubtitle(decodeSubtitle(_bytes(name)), declared: declared);

void main() {
  group('解码', () {
    test('UTF-8 带 BOM', () {
      final text = decodeSubtitle(_bytes('zh.srt'));
      expect(text, contains('第一段：彩条开始'));
    });

    test('GBK（无 BOM、无 charset）按 GB18030 回退', () {
      final text = decodeSubtitle(_bytes('zh_gbk.srt'));
      expect(text, contains('GBK 字幕：第一段'));
      expect(text, isNot(contains('�')));
    });

    test('合法 UTF-8 不回退', () {
      final bytes = utf8.encode('1\n00:00:00,000 --> 00:00:01,000\n日本語\n');
      expect(decodeSubtitle(bytes), contains('日本語'));
    });

    test('Content-Type 的 charset 优先于回退', () {
      final bytes = latin1.encode(
        '1\n00:00:00,000 --> 00:00:01,000\ncaf\xe9\n',
      );
      expect(
        decodeSubtitle(bytes, contentType: 'text/plain; charset=iso-8859-1'),
        contains('café'),
      );
    });

    test('源声明的 charset 最优先', () {
      final big5 = [0xA4, 0xA4, 0xA4, 0xE5]; // “中文”（Big5）
      final bytes = [
        ...ascii.encode('1\n00:00:00,000 --> 00:00:01,000\n'),
        ...big5,
      ];
      expect(
        decodeSubtitle(
          bytes,
          charset: 'big5',
          contentType: 'text/plain; charset=utf-8',
        ),
        endsWith('中文'),
      );
    });

    test('UTF-16 BOM', () {
      final text = '1\n00:00:00,000 --> 00:00:01,000\nUTF-16 字幕\n';
      final bytes = [0xFF, 0xFE];
      for (final unit in text.codeUnits) {
        bytes
          ..add(unit & 0xFF)
          ..add(unit >> 8);
      }
      final doc = parseSubtitle(decodeSubtitle(bytes));
      expect(doc.cues.single.text, 'UTF-16 字幕');
    });

    test('二进制（含 NUL）拒绝', () {
      expect(
        () => decodeSubtitle([0x31, 0x0A, 0x00, 0x00, 0x41]),
        throwsA(isA<SubtitleFormatException>()),
      );
    });

    test('没有 BOM 的 UTF-16 拒绝（解码后含 NUL）', () {
      final bytes = <int>[];
      for (final unit in 'WEBVTT\n'.codeUnits) {
        bytes
          ..add(unit)
          ..add(0);
      }
      expect(
        () => decodeSubtitle(bytes),
        throwsA(isA<SubtitleFormatException>()),
      );
    });
  });

  group('格式识别', () {
    test('按内容识别', () {
      expect(sniffSubtitleFormat('﻿WEBVTT\n\n'), SubtitleFormat.vtt);
      expect(sniffSubtitleFormat('WEBVTT'), SubtitleFormat.vtt);
      expect(sniffSubtitleFormat('  \n[Script Info]\n'), SubtitleFormat.ass);
      expect(sniffSubtitleFormat('[script info]\n'), SubtitleFormat.ass);
      expect(
        sniffSubtitleFormat('1\r\n00:00:01,000 --> 00:00:02,000\r\nx'),
        SubtitleFormat.srt,
      );
      expect(
        sniffSubtitleFormat('00:00:01,000 --> 00:00:02,000\nx'),
        SubtitleFormat.srt,
      );
    });

    test('识别不了的拒绝', () {
      for (final text in [
        '',
        'WEBVTTX\n',
        '#EXTM3U\n#EXTINF:1,\nseg.ts\n',
        '{"subtitles": []}',
        '<?xml version="1.0"?><tt xmlns="http://www.w3.org/ns/ttml"></tt>',
        '1\nhello\n',
      ]) {
        expect(sniffSubtitleFormat(text), isNull, reason: text);
        expect(
          () => parseSubtitle(text),
          throwsA(isA<SubtitleFormatException>()),
          reason: text,
        );
      }
    });

    test('伪装成 srt 的 HTML 拒绝', () {
      expect(
        () => _parseFixture('bad.srt', declared: SubtitleFormat.srt),
        throwsA(
          isA<SubtitleFormatException>().having(
            (e) => e.message,
            'message',
            saysZh('无法识别的字幕格式'),
          ),
        ),
      );
    });

    test('与声明的格式不符时拒绝', () {
      expect(
        () => _parseFixture('en.vtt', declared: SubtitleFormat.srt),
        throwsA(isA<SubtitleFormatException>()),
      );
      expect(
        _parseFixture('en.vtt', declared: SubtitleFormat.vtt).format,
        SubtitleFormat.vtt,
      );
    });

    test('format 取值', () {
      expect(SubtitleFormat.parse('SRT'), SubtitleFormat.srt);
      expect(SubtitleFormat.parse('ssa'), SubtitleFormat.ass);
      expect(SubtitleFormat.parse('webvtt'), SubtitleFormat.vtt);
      expect(SubtitleFormat.parse('ttml'), isNull);
      expect(SubtitleFormat.parse(null), isNull);
    });
  });

  group('srt', () {
    test('fixture：BOM、CRLF、标签', () {
      final doc = _parseFixture('zh.srt');
      expect(doc.format, SubtitleFormat.srt);
      expect(doc.cues, [
        SubtitleCue(_s(0), _s(2), '第一段：彩条开始'),
        SubtitleCue(
          _s(2),
          _s(4),
          '第二段：画面中间',
          position: SubtitlePosition.top,
          spans: const [
            SubtitleSpan('第二段', italic: true),
            SubtitleSpan('：画面中间'),
          ],
        ),
        SubtitleCue(_s(4), _s(6), '第三段：结尾\n（两行字幕）'),
      ]);
    });

    test('GBK fixture', () {
      final doc = _parseFixture('zh_gbk.srt');
      expect(doc.cues.map((c) => c.text), [
        'GBK 字幕：第一段',
        'GBK 字幕：第二段',
        'GBK 字幕：第三段',
      ]);
    });

    test('宽松的时间写法；无效条目丢弃；按开始时间排序', () {
      final doc = parseSubtitle('''
3
0:00:05.5 --> 0:00:06,25
later

1
00:00:01,000 --> 00:00:02,000
first

2
00:00:03,000 --> 00:00:02,000
end before start

x
00:61:00,000 --> 00:62:00,000
bad minutes

4
00:00:07,000 --> 00:00:08,000

''');
      expect(doc.cues, [
        SubtitleCue(_s(1), _s(2), 'first'),
        SubtitleCue(_s(5.5), _s(6.25), 'later'),
      ]);
    });

    test('只有无效条目时拒绝', () {
      expect(
        () => parseSubtitle('1\n00:00:02,000 --> 00:00:01,000\nx\n'),
        throwsA(isA<SubtitleFormatException>()),
      );
    });
  });

  group('vtt', () {
    test('fixture：头部、NOTE / STYLE、标识、标签、实体', () {
      final doc = _parseFixture('en.vtt');
      expect(doc.cues, [
        SubtitleCue(_s(0), _s(2), 'Color bars & a tone'),
        SubtitleCue(_s(2), _s(4), 'Second part still'),
        SubtitleCue(_s(4), _s(6), 'Last part <end>'),
      ]);
    });

    test('数字实体：控制字符不解码', () {
      final doc = parseSubtitle(
        'WEBVTT\n\n00:00.000 --> 00:01.000\n&#x4E2D;&#25991; &#0; &#xD800;\n',
      );
      expect(doc.cues.single.text, '中文 &#0; &#xD800;');
    });
  });

  group('ass', () {
    test('fixture：覆盖标签、换行、绘图、Comment、[Fonts]', () {
      final doc = _parseFixture('ja.ass');
      expect(doc.format, SubtitleFormat.ass);
      expect(doc.cues, [
        SubtitleCue(_s(0), _s(2), '一つ目, comma kept\nnext line'),
        SubtitleCue(_s(2), _s(4), '二つ目 です'),
        SubtitleCue(_s(4), _s(6), '三つ目'),
      ]);
    });

    test('按 Format 定位列；SSA 的 Marked 列', () {
      final doc = parseSubtitle('''
[Script Info]
ScriptType: v4.00

[Events]
Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: Marked=0,0:00:01.50,0:00:02.00,Default,,0000,0000,0000,,SSA line
''');
      expect(doc.cues.single, SubtitleCue(_s(1.5), _s(2), 'SSA line'));
    });

    test('Text 不是最后一列、绘图模式未结束', () {
      expect(
        () => parseSubtitle('''
[Script Info]
[Events]
Format: Text, Start, End
Dialogue: x,0:00:00.00,0:00:01.00
'''),
        throwsA(isA<SubtitleFormatException>()),
      );
      final doc = parseSubtitle('''
[Script Info]
[Events]
Format: Start, End, Text
Dialogue: 0:00:00.00,0:00:01.00,visible{\\p99999999999999999999999}m 0 0 l 1 1
''');
      expect(doc.cues.single.text, 'visible');
    });
  });

  group('上限', () {
    test('条数上限', () {
      final b = StringBuffer();
      for (var i = 0; i < maxSubtitleCues + 5; i++) {
        final ms = i * 10;
        b.write(
          '${i + 1}\n'
          '${_srtTime(ms)} --> ${_srtTime(ms + 5)}\n'
          'cue $i\n\n',
        );
      }
      final doc = parseSubtitle(b.toString());
      expect(doc.cues.length, maxSubtitleCues);
    });

    test('单条长度上限', () {
      final doc = parseSubtitle(
        '1\n00:00:00,000 --> 00:00:01,000\n${'长' * (maxSubtitleCueLength + 10)}\n',
      );
      expect(doc.cues.single.text.length, maxSubtitleCueLength);
    });
  });

  group('有限样式与位置', () {
    test('SRT：字形标签嵌套、大小写、多余结束标签与未闭合样式', () {
      final cue = parseSubtitle(
        '00:00:00,000 --> 00:00:01,000\n'
        '</i> <B>甲<b><i>乙</b>丙</I></B><font color="red">丁</font>'
        '<U>戊\n己  \n',
      ).cues.single;
      expect(cue.text, '甲乙丙丁戊\n己');
      expect(cue.position, SubtitlePosition.bottom);
      expect(cue.spans, const [
        SubtitleSpan('甲', bold: true),
        // `<B>` 与 `<b>` 嵌套两层：`</b>` 之后仍是粗体，`</I>` 之前仍是斜体。
        SubtitleSpan('乙丙', bold: true, italic: true),
        SubtitleSpan('丁'),
        SubtitleSpan('戊\n己', underline: true),
      ]);
    });

    test('WebVTT 分片：class、忽略其它标签与跨标签的实体', () {
      final segment = parseWebVttSegment(
        'WEBVTT\n\n00:00.000 --> 00:01.000 line:12% align:right\n'
        '<v 灯光师><B.loud.wide>甲<00:00.500><i.soft>乙</i></B>'
        '<c.quiet><u>丙</u></c></v><ruby>丁</ruby>&am<b>p;</b>',
      );
      final cue = segment.cues.single;
      expect(cue.position, SubtitlePosition.top);
      expect(cue.text, '甲乙丙丁&');
      expect(cue.spans, const [
        SubtitleSpan('甲', bold: true),
        SubtitleSpan('乙', bold: true, italic: true),
        SubtitleSpan('丙', underline: true),
        SubtitleSpan('丁&'),
      ]);
    });

    test('WebVTT：line 整数、百分比边界、无效与缺省设置', () {
      for (final (setting, expected) in [
        ('line:0', SubtitlePosition.top),
        ('line:3', SubtitlePosition.top),
        ('line:-1', SubtitlePosition.bottom),
        ('line:0%', SubtitlePosition.top),
        ('line:33.9%,start', SubtitlePosition.top),
        ('line:34%', SubtitlePosition.middle),
        ('line:50%', SubtitlePosition.middle),
        ('line:66%', SubtitlePosition.middle),
        ('line:66.1%', SubtitlePosition.bottom),
        ('line:100%', SubtitlePosition.bottom),
        ('line:-1%', SubtitlePosition.bottom),
        ('line:1.5', SubtitlePosition.bottom),
        ('line:NaN%', SubtitlePosition.bottom),
        ('line:0,invalid', SubtitlePosition.bottom),
        (
          'position:10% align:start size:80% vertical:rl region:r',
          SubtitlePosition.bottom,
        ),
        ('', SubtitlePosition.bottom),
      ]) {
        final cue = parseSubtitle(
          'WEBVTT\n\n00:00.000 --> 00:01.000 $setting\n灯光\n',
        ).cues.single;
        expect(cue.position, expected, reason: setting);
      }
    });

    test(r'ASS：V4+ 默认值、字形覆盖、\r 与首个位置标签', () {
      final doc = parseSubtitle(r'''
[Script Info]
[V4+ Styles]
Format: Alignment, Italic, Name, Underline, Bold
Style: 5,-1,Stage,0,-1
[Events]
Format: Start, End, Style, Text
Dialogue: 0:00:00.00,0:00:01.00,Stage,甲{\an8\an2\b0\i0\u1}乙{\a10\b700}丙{\r}丁{\t(0,100,\b0\i0)}戊
Dialogue: 0:00:01.00,0:00:02.00,Stage,己
Dialogue: 0:00:02.00,0:00:03.00,Missing,庚
''');
      final first = doc.cues.first;
      expect(first.text, '甲乙丙丁戊');
      expect(first.position, SubtitlePosition.top);
      expect(first.spans, const [
        SubtitleSpan('甲', bold: true, italic: true),
        SubtitleSpan('乙', underline: true),
        SubtitleSpan('丙', bold: true, underline: true),
        SubtitleSpan('丁戊', bold: true, italic: true),
      ]);
      expect(doc.cues[1].position, SubtitlePosition.middle);
      expect(doc.cues[1].spans, const [
        SubtitleSpan('己', bold: true, italic: true),
      ]);
      expect(doc.cues[2], SubtitleCue(_s(2), _s(3), '庚'));
    });

    test(r'ASS：V4 样式 Alignment、旧式 \a 与新式 \an', () {
      final doc = parseSubtitle(r'''
[Script Info]
[V4 Styles]
Format: Bold, Name, Underline, Alignment, Italic
Style: 0,Stage,-1,6,-1
[Events]
Format: Start, End, Style, Text
Dialogue: 0:00:00.00,0:00:01.00,Stage,甲
Dialogue: 0:00:01.00,0:00:02.00,Stage,{\a10}乙{\an7\u0}丙{\r}丁
Dialogue: 0:00:02.00,0:00:03.00,Stage,{\an3\a6}戊
''');
      expect(doc.cues.map((cue) => cue.position), [
        SubtitlePosition.top,
        SubtitlePosition.middle,
        SubtitlePosition.bottom,
      ]);
      expect(doc.cues.first.spans, const [
        SubtitleSpan('甲', italic: true, underline: true),
      ]);
      expect(doc.cues[1].spans, const [
        SubtitleSpan('乙', italic: true, underline: true),
        SubtitleSpan('丙', italic: true),
        SubtitleSpan('丁', italic: true, underline: true),
      ]);
    });

    test('片段达到上限后沿用最后一段样式，文字仍按长度上限截断', () {
      final input = '<b>甲</b>乙' * maxSubtitleCueLength;
      final cue = parseSubtitle('00:00:00,000 --> 00:00:01,000\n$input\n')
          .cues
          .single;
      expect(cue.text, '甲乙' * (maxSubtitleCueLength ~/ 2));
      expect(cue.spans, hasLength(maxSubtitleCueSpans));
      expect(cue.spans.first, const SubtitleSpan('甲', bold: true));
      expect(
        cue.spans.last,
        SubtitleSpan(cue.text.substring(maxSubtitleCueSpans - 1)),
      );
      expect(cue.spans.map((span) => span.text).join(), cue.text);
    });

    test('Cue 的值相等包含位置和片段样式', () {
      final cue = SubtitleCue(_s(0), _s(1), '甲');
      final explicit = SubtitleCue(
        _s(0),
        _s(1),
        '甲',
        spans: const [SubtitleSpan('甲')],
      );
      expect(cue, explicit);
      expect(cue.hashCode, explicit.hashCode);
      expect(
        cue,
        isNot(SubtitleCue(_s(0), _s(1), '甲', position: SubtitlePosition.top)),
      );
      expect(
        cue,
        isNot(
          SubtitleCue(
            _s(0),
            _s(1),
            '甲',
            spans: const [SubtitleSpan('甲', bold: true)],
          ),
        ),
      );
    });
  });

  test('未闭合的标签按普通文字保留；闭合的照常去掉', () {
    final doc = parseSubtitle(
      '1\n00:00:00,000 --> 00:00:01,000\n<b>a</b> < c {\\i1}d {\\x\n'
      '2 > 1 <i>e</i>\n',
    );
    expect(doc.cues.single.text, 'a < c d {\\x\n2 > 1 e');
  });

  test(r'ASS 的 \n 是软换行（显示为空格），\N 才换行', () {
    final doc = parseSubtitle(
      '[Script Info]\n[Events]\nFormat: Start, End, Text\n'
      r'Dialogue: 0:00:00.00,0:00:01.00,Hello\nworld\Nnext {unclosed'
      '\n',
    );
    expect(doc.cues.single.text, 'Hello world\nnext {unclosed');
  });

  test('一条很长的 cue 与大量普通 cue：查询正确且不回扫全部', () {
    final b = StringBuffer()
      ..write('[Script Info]\n[Events]\nFormat: Start, End, Text\n')
      ..write('Dialogue: 0:00:00.00,9:00:00.00,watermark\n');
    for (var i = 0; i < maxSubtitleCues - 1; i++) {
      final cs = i * 100; // 每条 1 s
      String t(int c) =>
          '${c ~/ 360000}:${(c ~/ 6000 % 60).toString().padLeft(2, '0')}:'
          '${(c ~/ 100 % 60).toString().padLeft(2, '0')}.'
          '${(c % 100).toString().padLeft(2, '0')}';
      b.write('Dialogue: ${t(cs)},${t(cs + 50)},cue $i\n');
    }
    final doc = parseSubtitle(b.toString());
    expect(doc.textAt(const Duration(milliseconds: 1700)), 'watermark');
    expect(doc.textAt(const Duration(milliseconds: 1200)), 'watermark\ncue 1');
    expect(
      doc.textAt(const Duration(seconds: 5000, milliseconds: 100)),
      'watermark\ncue 5000',
    );
    final sw = Stopwatch()..start();
    for (var i = 0; i < 20000; i++) {
      doc.textAt(Duration(milliseconds: i * 997));
    }
    expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
  });

  group('病态输入', pathologicalMarkupTests);

  group('HLS 字幕分片（parseWebVttSegment，#84）', () {
    test('mock 素材：一条 cue 与 X-TIMESTAMP-MAP', () {
      final text = File('test/fixtures/mock_site/video/hls/sub1.vtt')
          .readAsStringSync();
      final s = parseWebVttSegment(text);
      expect(s.cues, [SubtitleCue(_s(2), _s(4), 'HLS subtitle 2')]);
      expect(s.timestampMap, const WebVttTimestampMap(Duration.zero, 126000));
    });

    test('两项顺序不限、小时可省略；MPEGTS 按 2³³ 取模', () {
      final s = parseWebVttSegment(
        'WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:${mpegTsWrap + 5},LOCAL:01:02.500\n\n'
        '00:01.000 --> 00:02.000\nx\n',
      );
      expect(s.timestampMap, WebVttTimestampMap(_s(62.5), 5));
    });

    test('没有 / 无效的 X-TIMESTAMP-MAP 为 null；头部之外的同名行不算', () {
      for (final header in [
        'WEBVTT',
        'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:00:00:00.000',
        'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:bad,MPEGTS:1',
        'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:00:00.000,MPEGTS:-1',
        'WEBVTT\nX-TIMESTAMP-MAP=LOCAL:00:00.000,MPEGTS:1234567890123456789',
        'WEBVTT\n\nX-TIMESTAMP-MAP=LOCAL:00:00.000,MPEGTS:9',
      ]) {
        expect(
          parseWebVttSegment('$header\n\n00:01.000 --> 00:02.000\nx\n')
              .timestampMap,
          isNull,
          reason: header,
        );
      }
    });

    test('没有 cue 的分片不是错误；NOTE / STYLE 照常跳过', () {
      expect(parseWebVttSegment('WEBVTT\n\n').cues, isEmpty);
      expect(
        parseWebVttSegment(
          'WEBVTT\n\nNOTE a\n\nSTYLE\n::cue {}\n\n00:01.000 --> 00:02.000\n<i>y</i>\n',
        ).cues,
        [
          SubtitleCue(
            _s(1),
            _s(2),
            'y',
            spans: const [SubtitleSpan('y', italic: true)],
          ),
        ],
      );
    });

    test('不是 WebVTT 时拒绝', () {
      for (final text in [
        '',
        '1\n00:00:01,000 --> 00:00:02,000\nsrt\n',
        '<html>',
        'WEBVTTX\n',
      ]) {
        expect(
          () => parseWebVttSegment(text),
          throwsA(isA<SubtitleFormatException>()),
          reason: text,
        );
      }
    });
  });

  group('textAt', () {
    final doc = parseSubtitle('''
1
00:00:00,000 --> 00:00:10,000
long

2
00:00:02,000 --> 00:00:03,000
short

3
00:00:05,000 --> 00:00:06,000
later
''');

    test('按位置取，重叠的按开始时间以换行连接', () {
      expect(doc.textAt(Duration.zero), 'long');
      expect(doc.textAt(_s(2.5)), 'long\nshort');
      expect(doc.textAt(_s(3)), 'long');
      expect(doc.textAt(_s(5.5)), 'long\nlater');
      expect(doc.textAt(_s(10)), '');
      expect(doc.textAt(-_s(1)), '');
    });

    test('cuesAt 返回有序的重叠条目，区间右端不包含', () {
      expect(doc.cuesAt(_s(2.5)), doc.cues.take(2).toList());
      expect(doc.cuesAt(_s(3)), [doc.cues.first]);
      expect(doc.cuesAt(_s(10)), isEmpty);
    });
  });
}

String _srtTime(int ms) {
  final d = Duration(milliseconds: ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)},'
      '${(ms % 1000).toString().padLeft(3, '0')}';
}

/// 审查意见 1：病态的标签输入（大量未闭合的 `<` / `{`）不能让解析耗时超线性。
void pathologicalMarkupTests() {
  for (final (name, text) in [
    (
      'srt：一行 1 MB 的 <',
      '1\n00:00:00,000 --> 00:00:01,000\n${'<' * (1 << 20)}\n',
    ),
    (
      r'srt：一行 1 MB 的 {\',
      '1\n00:00:00,000 --> 00:00:01,000\n${r'{\' * (1 << 19)}\n',
    ),
    (
      'ass：一行 1 MB 的 {',
      '[Script Info]\n[Events]\nFormat: Start, End, Text\n'
          'Dialogue: 0:00:00.00,0:00:01.00,${'{' * (1 << 20)}\n',
    ),
    (
      r'srt：大量未闭合的 <i 与 {\i1 交错',
      '00:00:00,000 --> 00:00:01,000\n${r'<i{\i1' * (1 << 18)}\n',
    ),
  ]) {
    test(name, () {
      final sw = Stopwatch()..start();
      final doc = parseSubtitle(text);
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
      expect(
        doc.cues.single.text.length,
        lessThanOrEqualTo(maxSubtitleCueLength),
      );
    });
  }
  test('srt：百万级 b/i/u 嵌套', () {
    const repetitions = 1 << 20;
    final text =
        '00:00:00,000 --> 00:00:01,000\n'
        '${'<b><i><u>' * repetitions}甲${'</u></i></b>' * repetitions}乙\n';
    final sw = Stopwatch()..start();
    final cue = parseSubtitle(text).cues.single;
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    expect(cue.text, '甲乙');
    expect(cue.spans, const [
      SubtitleSpan('甲', bold: true, italic: true, underline: true),
      SubtitleSpan('乙'),
    ]);
  });
}
