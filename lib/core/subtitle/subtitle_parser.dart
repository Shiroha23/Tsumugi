/// 外挂字幕（srt / vtt / ass）的解码、格式识别与解析（architecture §6.4.7）。
///
/// 支持有限的字形样式与竖直位置，忽略特效、内嵌字体与绘图指令。字幕文件来自第三方源，
/// 属于不可信输入：格式按内容识别、条数与单条长度有上限，解析失败抛 [SubtitleFormatException]。
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../encoding/charset_sniffing.dart';
import '../encoding/text_decoding.dart';
import '../../core/text/app_text.dart';

enum SubtitleFormat {
  srt,
  vtt,
  ass;

  /// `SubtitleRef.format` 的取值（不区分大小写；`ssa` 视为 ass）；不认识的返回 null。
  /// 空串与 null 都视为未给出，由调用方（[isBlank]）区分。
  static bool isBlank(String? value) => value == null || value.trim().isEmpty;

  static SubtitleFormat? parse(String? value) =>
      switch (value?.trim().toLowerCase()) {
        'srt' => srt,
        'vtt' || 'webvtt' => vtt,
        'ass' || 'ssa' => ass,
        _ => null,
      };
}

/// 字幕文件不可用（编码、格式、大小或内容）。[message] 面向用户。
class SubtitleFormatException implements Exception {
  const SubtitleFormatException(this.message);

  final AppText message;

  @override
  String toString() => 'SubtitleFormatException: $message';
}

enum SubtitlePosition { bottom, middle, top }

class SubtitleSpan {
  const SubtitleSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;

  @override
  bool operator ==(Object other) =>
      other is SubtitleSpan &&
      other.text == text &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline;

  @override
  int get hashCode => Object.hash(text, bold, italic, underline);

  @override
  String toString() =>
      'SubtitleSpan(${jsonEncode(text)}, bold: $bold, italic: $italic, '
      'underline: $underline)';
}

/// 一条字幕：[start] ≤ 时间 < [end] 时显示 [text]（可含换行）。
class SubtitleCue {
  const SubtitleCue(
    this.start,
    this.end,
    this.text, {
    this.position = SubtitlePosition.bottom,
    this._spans,
  });

  final Duration start;
  final Duration end;
  final String text;
  final SubtitlePosition position;
  final List<SubtitleSpan>? _spans;

  /// 依次连接后的内容等于 [text]。调用者传入时应提供不可变列表。
  List<SubtitleSpan> get spans =>
      _spans ??
      (text.isEmpty ? const [] : List.unmodifiable([SubtitleSpan(text)]));

  @override
  bool operator ==(Object other) =>
      other is SubtitleCue &&
      other.start == start &&
      other.end == end &&
      other.text == text &&
      other.position == position &&
      _sameSpans(other);

  bool _sameSpans(SubtitleCue other) {
    if (identical(_spans, other._spans)) return true;
    final a = spans;
    final b = other.spans;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(start, end, text, position, Object.hashAll(spans));

  @override
  String toString() =>
      'SubtitleCue($start, $end, ${jsonEncode(text)}, '
      'position: ${position.name}, spans: $spans)';
}

/// 解析后的字幕：[cues] 按开始时间排序。
class SubtitleDocument {
  SubtitleDocument(this.format, List<SubtitleCue> cues)
    : cues = List.unmodifiable(cues) {
    while (_leaves < cues.length) {
      _leaves <<= 1;
    }
    _maxEnd = Int64List(2 * _leaves)..fillRange(0, 2 * _leaves, -1);
    for (var i = 0; i < cues.length; i++) {
      _maxEnd[_leaves + i] = cues[i].end.inMicroseconds;
    }
    for (var n = _leaves - 1; n >= 1; n--) {
      _maxEnd[n] = max(_maxEnd[2 * n], _maxEnd[2 * n + 1]);
    }
  }

  final SubtitleFormat format;
  final List<SubtitleCue> cues;

  /// 结束时间（微秒）的最大值线段树：查询只走向仍可能在显示的条目，耗时与结果数成比例
  /// （审查意见：一条很长的 cue 不能让每次查询回扫全部条目）。
  var _leaves = 1;
  late final Int64List _maxEnd;

  /// [position] 时应显示的文字（多条同时显示时按开始时间以换行连接），没有时为空串。
  String textAt(Duration position) =>
      cuesAt(position).map((c) => c.text).join('\n');

  /// [position] 时应显示的 cue，按开始时间排序。
  List<SubtitleCue> cuesAt(Duration position) {
    // 第一条开始时间 > position 的下标。
    var lo = 0, hi = cues.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cues[mid].start <= position) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final active = <SubtitleCue>[];
    _collect(1, 0, _leaves, lo, position.inMicroseconds, active);
    return active;
  }

  /// 在节点 [node]（覆盖 [from, to)）中按下标顺序收集 `< limit` 且结束时间 > [at] 的条目。
  void _collect(
    int node,
    int from,
    int to,
    int limit,
    int at,
    List<SubtitleCue> out,
  ) {
    if (from >= limit || _maxEnd[node] <= at) return;
    if (to - from == 1) {
      out.add(cues[from]);
      return;
    }
    final mid = (from + to) >> 1;
    _collect(2 * node, from, mid, limit, at, out);
    _collect(2 * node + 1, mid, to, limit, at, out);
  }
}

/// 字幕文件大小上限（字节）。
const maxSubtitleBytes = 4 * 1024 * 1024;

/// 最多保留的条数。
const maxSubtitleCues = 20000;

/// 单条文字的最大长度（字符），超出截断。
const maxSubtitleCueLength = 2000;

/// 单条字幕最多保留的样式片段数。
const maxSubtitleCueSpans = 64;

/// 把字幕文件的字节解码为文本（source-spec §2.2「视频字幕」）：[charset]（源声明）→ BOM →
/// [contentType] 的 charset → 合法 UTF-8 → GB18030。含 U+0000 时拒绝（二进制或编码不符）。
String decodeSubtitle(
  List<int> bytes, {
  String? charset,
  String? contentType,
  void Function(String message)? log,
}) {
  final detected = detectCharset(
    bytes,
    override: charset,
    // 未给出 Content-Type 时按纯文本：字幕中没有 HTML <meta>，不做 HTML 预扫描。
    contentType: contentType ?? 'text/plain',
    log: log,
  );
  var encoding = detected.encoding;
  if (detected.source == CharsetSource.fallback && !_isUtf8(bytes)) {
    encoding = 'gb18030';
  }
  final text = decodeBytes(bytes, encoding);
  if (text.contains('\u0000')) {
    throw const SubtitleFormatException(AppText(AppTextId.errSubtitleNotText));
  }
  return text;
}

bool _isUtf8(List<int> bytes) {
  try {
    utf8.decode(bytes);
    return true;
  } on FormatException {
    return false;
  }
}

/// 按内容识别格式（见 [parseSubtitle]），识别不了时返回 null。
SubtitleFormat? sniffSubtitleFormat(String text) {
  final t = _stripBom(text).trimLeft();
  if (RegExp(r'^WEBVTT(?:[ \t\r\n]|$)').hasMatch(t)) return SubtitleFormat.vtt;
  if (t.toLowerCase().startsWith('[script info]')) return SubtitleFormat.ass;
  final lines = t.split(_newline).take(2).map((l) => l.trim()).toList();
  if (lines.isEmpty) return null;
  if (_srtTiming.hasMatch(lines.first)) return SubtitleFormat.srt;
  if (lines.length == 2 &&
      RegExp(r'^\d+$').hasMatch(lines[0]) &&
      _srtTiming.hasMatch(lines[1])) {
    return SubtitleFormat.srt;
  }
  return null;
}

/// 解析字幕文本。格式按内容识别（不信任扩展名与 `Content-Type`）；[declared]（`SubtitleRef.format`）
/// 给出时必须与识别结果一致。识别不了、不一致或没有任何有效条目时抛 [SubtitleFormatException]。
SubtitleDocument parseSubtitle(String text, {SubtitleFormat? declared}) {
  final format = sniffSubtitleFormat(text);
  if (format == null) {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitleFormatUnknown),
    );
  }
  if (declared != null && declared != format) {
    throw SubtitleFormatException(
      AppText(AppTextId.errSubtitleFormatMismatch, [
        declared.name,
        format.name,
      ]),
    );
  }
  final body = _stripBom(text);
  final cues = switch (format) {
    SubtitleFormat.srt => _parseSrt(body),
    SubtitleFormat.vtt => _parseVtt(body),
    SubtitleFormat.ass => _parseAss(body),
  };
  if (cues.isEmpty) {
    throw const SubtitleFormatException(AppText(AppTextId.errSubtitleEmpty));
  }
  // 稳定排序：同一开始时间保持文件中的顺序。
  final indexed = cues.indexed.toList()
    ..sort((a, b) {
      final c = a.$2.start.compareTo(b.$2.start);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return SubtitleDocument(format, [for (final (_, c) in indexed) c]);
}

/// WebVTT \u5934\u90E8\u7684 `X-TIMESTAMP-MAP`\uFF08RFC 8216 \u00A73.5\uFF09\uFF1Acue \u65F6\u95F4 [local] \u5BF9\u5E94 MPEG-TS \u65F6\u95F4 [mpegts]\uFF0890 kHz\uFF09\u3002
class WebVttTimestampMap {
  const WebVttTimestampMap(this.local, this.mpegts);

  final Duration local;

  /// 33 \u4F4D PES \u65F6\u95F4\u6233\uFF08\u5DF2\u5BF9 2\u00B3\u00B3 \u53D6\u6A21\uFF09\u3002
  final int mpegts;

  @override
  bool operator ==(Object other) =>
      other is WebVttTimestampMap &&
      other.local == local &&
      other.mpegts == mpegts;

  @override
  int get hashCode => Object.hash(local, mpegts);

  @override
  String toString() => 'WebVttTimestampMap($local, $mpegts)';
}

/// HLS \u5B57\u5E55\u8F68\u7684\u4E00\u4E2A WebVTT \u5206\u7247\uFF1A[cues] \u4E3A\u5206\u7247\u5185\u7684\u65F6\u95F4\uFF08\u672A\u6362\u7B97\uFF09\uFF0C\u6309\u6587\u4EF6\u4E2D\u7684\u987A\u5E8F\uFF1B\u53EF\u4EE5\u4E3A\u7A7A\u3002
class WebVttSegment {
  const WebVttSegment(this.cues, this.timestampMap);

  final List<SubtitleCue> cues;

  /// \u5934\u90E8\u6CA1\u6709\uFF08\u6216\u65E0\u6CD5\u89E3\u6790\uFF09`X-TIMESTAMP-MAP` \u65F6\u4E3A null\u3002
  final WebVttTimestampMap? timestampMap;
}

/// \u89E3\u6790 HLS \u5B57\u5E55\u8F68\u7684\u4E00\u4E2A\u5206\u7247\uFF08architecture \u00A76.4.7\u300CHLS \u5B57\u5E55\u8F68\u300D\uFF09\uFF1A\u4E0E [parseSubtitle] \u7684 WebVTT \u89C4\u5219\u76F8\u540C\uFF0C
/// \u4F46\u6CA1\u6709 cue \u4E0D\u7B97\u9519\u8BEF\uFF08HLS \u4E2D\u5E38\u89C1\u7A7A\u5206\u7247\uFF09\uFF0C\u5E76\u8BFB\u53D6\u5934\u90E8\u7684 `X-TIMESTAMP-MAP`\u3002
/// \u4E0D\u4EE5 `WEBVTT` \u5F00\u5934\u65F6\u629B [SubtitleFormatException]\u3002
WebVttSegment parseWebVttSegment(String text) {
  final body = _stripBom(text);
  if (sniffSubtitleFormat(body) != SubtitleFormat.vtt) {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitleSegmentNotVtt),
    );
  }
  return WebVttSegment(_parseVtt(body), webVttTimestampMap(body));
}

/// 只读 WebVTT 头部的首个有效映射，不解析 cue。
WebVttTimestampMap? webVttTimestampMap(String text) {
  final lines = LineSplitter.split(_stripBom(text).trimLeft()).iterator;
  if (!lines.moveNext() || !lines.current.startsWith('WEBVTT')) return null;
  while (lines.moveNext()) {
    final line = lines.current;
    final t = line.trim();
    if (t.isEmpty) break;
    if (t.startsWith(_timestampMapHeader)) {
      final map = _timestampMap(t.substring(_timestampMapHeader.length));
      if (map != null) return map;
    }
  }
  return null;
}

const _timestampMapHeader = 'X-TIMESTAMP-MAP=';
final _vttTimeOnly = RegExp('^$_vttTime\$');
final _mpegTsDigits = RegExp(r'^\d{1,18}$');

/// `LOCAL:<cue \u65F6\u95F4>,MPEGTS:<\u6574\u6570>`\uFF08\u4E24\u9879\u987A\u5E8F\u4E0D\u9650\uFF09\uFF1B\u7F3A\u9879\u6216\u65E0\u6548\u65F6\u4E3A null\u3002
WebVttTimestampMap? _timestampMap(String value) {
  Duration? local;
  int? mpegts;
  for (final part in value.split(',')) {
    final p = part.trim();
    if (p.startsWith('LOCAL:')) {
      final m = _vttTimeOnly.firstMatch(p.substring(6).trim());
      if (m != null) local = _time(m[1], m[2], m[3], m[4], 3);
    } else if (p.startsWith('MPEGTS:')) {
      final digits = p.substring(7).trim();
      if (_mpegTsDigits.hasMatch(digits)) {
        mpegts = int.parse(digits) % mpegTsWrap;
      }
    }
  }
  if (local == null || mpegts == null) return null;
  return WebVttTimestampMap(local, mpegts);
}

/// MPEG-TS \u65F6\u95F4\u6233\uFF0890 kHz\uFF09\u7684\u56DE\u7ED5\u5468\u671F\uFF1A2\u00B3\u00B3\u3002
const mpegTsWrap = 1 << 33;

String _stripBom(String s) => s.startsWith('\uFEFF') ? s.substring(1) : s;

final _newline = RegExp(r'\r\n|\r|\n');

/// srt 的时间：`[H…:]MM:SS[,.]mmm`（小时可省略、毫秒 1–3 位）。
const _srtTime = r'(?:(\d+):)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})';
final _srtTiming = RegExp('^$_srtTime\\s*-->\\s*$_srtTime');

/// vtt 的时间：`[HH:]MM:SS.mmm`。
const _vttTime = r'(?:(\d+):)?(\d{2}):(\d{2})\.(\d{3})';
final _vttTiming = RegExp('^$_vttTime[ \\t]+-->[ \\t]+$_vttTime(?:[ \\t]|\$)');

final _vttBlock = RegExp(r'^(?:NOTE(?:[ \t]|$)|(?:STYLE|REGION)$)');

/// 校验无头 HLS 分片的首个块。空正文是合法的空分片。
bool hasWebVttBodyStart(String text) {
  final body = text.trimLeft();
  if (body.isEmpty) return true;
  if (body.startsWith('<')) return false;
  final lines = LineSplitter.split(body).iterator..moveNext();
  final first = lines.current.trim();
  return _vttBlock.hasMatch(first) ||
      _vttTiming.hasMatch(first) ||
      (!first.contains('-->') &&
          lines.moveNext() &&
          _vttTiming.hasMatch(lines.current.trim()));
}

Duration? _time(String? h, String? m, String? s, String? frac, int fracDigits) {
  final hours = h == null ? 0 : int.tryParse(h);
  final minutes = int.tryParse(m ?? '');
  final seconds = int.tryParse(s ?? '');
  final f = int.tryParse(frac ?? '');
  if (hours == null || minutes == null || seconds == null || f == null) {
    return null;
  }
  if (minutes > 59 || seconds > 59 || hours > 99999) return null;
  // 毫秒位数不足 3 位时按小数处理（",5" = 500 ms）。
  final ms = switch (fracDigits) {
    1 => f * 100,
    2 => f * 10,
    _ => f,
  };
  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: ms,
  );
}

(Duration, Duration)? _timing(RegExpMatch m) {
  final start = _time(m[1], m[2], m[3], m[4], m[4]!.length);
  final end = _time(m[5], m[6], m[7], m[8], m[8]!.length);
  if (start == null || end == null || end <= start) return null;
  return (start, end);
}

/// 收集有效条目：文字为空或时间无效的丢弃，超过 [maxSubtitleCues] 的忽略。
class _Cues {
  final list = <SubtitleCue>[];

  bool get full => list.length >= maxSubtitleCues;

  void add(
    Duration start,
    Duration end,
    _CueText body,
    SubtitlePosition position, {
    bool ass = false,
  }) {
    if (full) return;
    final (text, spans) = body.finish(ass: ass);
    if (text.isEmpty) return;
    list.add(SubtitleCue(start, end, text, position: position, spans: spans));
  }
}

const _bold = 1;
const _italic = 2;
const _underline = 4;

/// 去标签时用每个 UTF-16 代码单元的位掩码记录样式，遇到实际带样式的文字才分配。
/// 标签再多也不会增大片段列表，实体与 ASS 转义跨过已移除的标签时仍按原规则解码。
class _CueText {
  _CueText(this._capacity);

  final int _capacity;
  final _buffer = StringBuffer();
  Uint8List? _styles;

  void write(String source, int from, int to, int style) {
    if (from == to) return;
    final offset = _buffer.length;
    _buffer.write(source.substring(from, to));
    if (style != 0) {
      (_styles ??= Uint8List(
        _capacity,
      )).fillRange(offset, _buffer.length, style);
    }
  }

  (String, List<SubtitleSpan>?) finish({required bool ass}) {
    final raw = _buffer.toString();
    final matches = (ass ? _assEscape : _entity).allMatches(raw).iterator;
    var text = raw;
    var styles = _styles;
    if (matches.moveNext()) {
      final decoded = StringBuffer();
      final decodedStyles = styles == null ? null : Uint8List(raw.length);
      var from = 0;
      void copyTo(int to) {
        decodedStyles?.setRange(
          decoded.length,
          decoded.length + to - from,
          styles!,
          from,
        );
        decoded.write(raw.substring(from, to));
        from = to;
      }

      do {
        final match = matches.current;
        final replacement = ass
            ? _decodeAssEscape(match)
            : _decodeEntity(match);
        if (replacement == null) continue;
        copyTo(match.start);
        final offset = decoded.length;
        decoded.write(replacement);
        // 跨样式边界的实体或转义沿用其起始字符的样式。
        decodedStyles?.fillRange(offset, decoded.length, styles![match.start]);
        from = match.end;
      } while (matches.moveNext());
      copyTo(raw.length);
      text = decoded.toString();
      styles = decodedStyles;
    }

    final tidy = StringBuffer();
    final tidyStyles = styles == null ? null : Uint8List(maxSubtitleCueLength);
    var from = 0;
    while (from < text.length && tidy.length < maxSubtitleCueLength) {
      final newline = text.indexOf('\n', from);
      final end = newline < 0 ? text.length : newline;
      final line = text.substring(from, end);
      final left = line.trimLeft();
      final trimmed = left.trimRight();
      if (trimmed.isNotEmpty) {
        if (tidy.isNotEmpty) {
          if (tidyStyles != null) {
            tidyStyles[tidy.length] = tidyStyles[tidy.length - 1];
          }
          tidy.write('\n');
        }
        final length = min(trimmed.length, maxSubtitleCueLength - tidy.length);
        tidyStyles?.setRange(
          tidy.length,
          tidy.length + length,
          styles!,
          from + line.length - left.length,
        );
        tidy.write(trimmed.substring(0, length));
      }
      from = end + 1;
    }
    final result = tidy.toString();
    if (tidyStyles == null || result.isEmpty) return (result, null);

    final spans = <SubtitleSpan>[];
    var start = 0;
    void addSpan(int end) {
      final style = tidyStyles[start];
      spans.add(
        SubtitleSpan(
          result.substring(start, end),
          bold: (style & _bold) != 0,
          italic: (style & _italic) != 0,
          underline: (style & _underline) != 0,
        ),
      );
      start = end;
    }

    for (
      var i = 1;
      i < result.length && spans.length < maxSubtitleCueSpans - 1;
      i++
    ) {
      if (tidyStyles[i] != tidyStyles[start]) addSpan(i);
    }
    addSpan(result.length);
    return (result, List.unmodifiable(spans));
  }
}

/// 按空行切块（每块为若干非空行）。
Iterable<List<String>> _blocks(String text) sync* {
  var block = <String>[];
  for (final line in text.split(_newline)) {
    if (line.trim().isEmpty) {
      if (block.isNotEmpty) yield block;
      block = <String>[];
    } else {
      block.add(line);
    }
  }
  if (block.isNotEmpty) yield block;
}

// ---------------------------------------------------------------------------
// srt

List<SubtitleCue> _parseSrt(String text) {
  final out = _Cues();
  for (final block in _blocks(text)) {
    if (out.full) break;
    // 时间轴在第一行或第二行（第一行为序号）。
    var i = 0;
    RegExpMatch? m = _srtTiming.firstMatch(block[0].trim());
    if (m == null && block.length > 1) {
      m = _srtTiming.firstMatch(block[1].trim());
      i = 1;
    }
    if (m == null) continue;
    final t = _timing(m);
    if (t == null) continue;
    final (body, position) = _scanMarkup(block.skip(i + 1).join('\n'));
    out.add(t.$1, t.$2, body, position);
  }
  return out.list;
}

/// 去掉 srt / vtt 文字中的标签（HTML 风格的 `<…>` 与 ASS 风格的 `{\…}`，都不跨行），再解码字符实体。
///
/// 手写的线性扫描（审查意见：正则在大量未闭合的 `<` / `{` 上耗时超平方）：从某个开头找不到同一行内的
/// 结尾时，记下“到这里为止都没有结尾”，其后的同类开头直接当作普通文字，每个字符最多被扫描常数次。
(_CueText, SubtitlePosition) _scanMarkup(String s, {SubtitlePosition? vtt}) {
  final out = _CueText(s.length);
  // 每种标签只记嵌套深度，深层嵌套不需要栈。
  final depth = [0, 0, 0];
  var style = 0;
  SubtitlePosition? position = vtt;
  _AssTags? tags;
  var noAngleCloseBefore = -1; // 在此下标之前（同一行）没有 '>'
  var noBraceCloseBefore = -1; // 在此下标之前（同一行）没有 '}'
  var literalFrom = 0;
  var i = 0;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    final isAngle = c == 0x3C; // <
    final isBrace =
        c == 0x7B && i + 1 < s.length && s.codeUnitAt(i + 1) == 0x5C; // `{\`
    if (!isAngle && !isBrace) {
      i++;
      continue;
    }
    if ((isAngle && i < noAngleCloseBefore) ||
        (isBrace && i < noBraceCloseBefore)) {
      i++;
      continue;
    }
    final close = isAngle ? 0x3E : 0x7D;
    var j = i + 1;
    while (j < s.length) {
      final d = s.codeUnitAt(j);
      if (d == close || d == 0x0A) break;
      j++;
    }
    if (j < s.length && s.codeUnitAt(j) == close) {
      out.write(s, literalFrom, i, style);
      if (isAngle) {
        final start = i + 1;
        final closing = start < j && s.codeUnitAt(start) == 0x2F; // /
        final name = closing ? start + 1 : start;
        if (name < j &&
            (name + 1 == j ||
                (vtt != null && s.codeUnitAt(name + 1) == 0x2E))) {
          final tag = switch (s.codeUnitAt(name) | 0x20) {
            0x62 => 0, // b
            0x69 => 1, // i
            0x75 => 2, // u
            _ => -1,
          };
          if (tag >= 0) {
            if (closing) {
              if (depth[tag] > 0 && --depth[tag] == 0) style &= ~(1 << tag);
            } else {
              depth[tag]++;
              style |= 1 << tag;
            }
          }
        }
      } else if (position == null) {
        final alignment = tags ??= _AssTags();
        alignment.scan(s, i + 1, j, alignmentOnly: true);
        position = alignment.position;
      }
      i = j + 1;
      literalFrom = i;
    } else {
      if (isAngle) {
        noAngleCloseBefore = j;
      } else {
        noBraceCloseBefore = j;
      }
      i++;
    }
  }
  out.write(s, literalFrom, s.length, style);
  return (out, position ?? SubtitlePosition.bottom);
}

final _entity = RegExp(
  r'&(amp|lt|gt|quot|apos|nbsp|lrm|rlm|#\d{1,7}|#x[0-9a-fA-F]{1,6});',
);

String? _decodeEntity(Match m) {
  final name = m[1]!;
  switch (name) {
    case 'amp':
      return '&';
    case 'lt':
      return '<';
    case 'gt':
      return '>';
    case 'quot':
      return '"';
    case 'apos':
      return "'";
    case 'nbsp':
      return '\u00A0';
    case 'lrm':
      return '\u200E';
    case 'rlm':
      return '\u200F';
  }
  final code = name.startsWith('#x')
      ? int.tryParse(name.substring(2), radix: 16)
      : int.tryParse(name.substring(1));
  // 控制字符、代理项与超出范围的码点不解码。
  if (code == null ||
      code < 0x20 ||
      code > 0x10FFFF ||
      (code >= 0xD800 && code <= 0xDFFF)) {
    return null;
  }
  return String.fromCharCode(code);
}

// ---------------------------------------------------------------------------
// vtt

List<SubtitleCue> _parseVtt(String text) {
  final out = _Cues();
  var first = true;
  for (final block in _blocks(text)) {
    if (out.full) break;
    // 第一块是 WEBVTT 头（及其后的头部行）。
    if (first) {
      first = false;
      if (block[0].trimLeft().startsWith('WEBVTT')) continue;
    }
    final head = block[0].trim();
    if (head.startsWith('NOTE') ||
        head.startsWith('STYLE') ||
        head.startsWith('REGION')) {
      continue;
    }
    // 时间轴在第一行，或第二行（第一行为标识）。
    var i = 0;
    RegExpMatch? m = _vttTiming.firstMatch(head);
    if (m == null && block.length > 1) {
      m = _vttTiming.firstMatch(block[1].trim());
      i = 1;
    }
    if (m == null) continue;
    final t = _timing(m);
    if (t == null) continue;
    final (body, position) = _scanMarkup(
      block.skip(i + 1).join('\n'),
      vtt: _vttPosition(m.input.substring(m.end)),
    );
    out.add(t.$1, t.$2, body, position);
  }
  return out.list;
}

SubtitlePosition _vttPosition(String settings) {
  for (final token in settings.replaceAll('\t', ' ').split(' ')) {
    if (!token.startsWith('line:')) continue;
    final comma = token.indexOf(',', 5);
    if (comma >= 0 &&
        !const {
          'start',
          'center',
          'end',
        }.contains(token.substring(comma + 1))) {
      continue;
    }
    final value = token.substring(5, comma < 0 ? token.length : comma);
    final position = _vttLine(value);
    if (position != null) return position;
  }
  return SubtitlePosition.bottom;
}

SubtitlePosition? _vttLine(String value) {
  final percent = value.endsWith('%');
  final negative = !percent && value.startsWith('-');
  final start = negative ? 1 : 0;
  final end = percent ? value.length - 1 : value.length;
  if (start == end) return null;
  var hasDot = false;
  var nonzero = false;
  for (var i = start; i < end; i++) {
    final c = value.codeUnitAt(i);
    if (c >= 0x30 && c <= 0x39) {
      nonzero |= c != 0x30;
    } else if (c == 0x2E && percent && !hasDot && i > start && i + 1 < end) {
      hasDot = true;
    } else {
      return null;
    }
  }
  if (!percent) {
    return negative && nonzero ? SubtitlePosition.bottom : SubtitlePosition.top;
  }
  final number = double.tryParse(value.substring(0, end));
  if (number == null || number > 100) return null;
  if (number < 34) return SubtitlePosition.top;
  if (number <= 66) return SubtitlePosition.middle;
  return SubtitlePosition.bottom;
}

// ---------------------------------------------------------------------------
// ass / ssa

List<SubtitleCue> _parseAss(String text) {
  final out = _Cues();
  final lines = text.split(_newline);
  final styles = _assStyles(lines);
  var inEvents = false;
  var fields = _defaultAssFormat;
  var textIndex = fields.indexOf('text');
  var startIndex = fields.indexOf('start');
  var endIndex = fields.indexOf('end');
  var styleIndex = fields.indexOf('style');
  for (final raw in lines) {
    if (out.full) break;
    final line = raw.trim();
    if (line.startsWith('[') && line.endsWith(']')) {
      // [Fonts] / [Graphics] 等段整段跳过（不解码内嵌数据）。
      inEvents = line.toLowerCase() == '[events]';
      continue;
    }
    if (!inEvents) continue;
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1);
    if (key == 'format') {
      fields = _assFormat(value);
      textIndex = fields.indexOf('text');
      startIndex = fields.indexOf('start');
      endIndex = fields.indexOf('end');
      styleIndex = fields.indexOf('style');
      continue;
    }
    if (key != 'dialogue') continue; // Comment 等
    // Text 必须是最后一列（其中可以有逗号）。
    if (textIndex != fields.length - 1 || startIndex < 0 || endIndex < 0) {
      continue;
    }
    final parts = _splitN(value, fields.length);
    if (parts == null) continue;
    final start = _assTime(parts[startIndex]);
    final end = _assTime(parts[endIndex]);
    if (start == null || end == null || end <= start) continue;
    final (style, alignment) =
        (styleIndex < 0 ? null : styles[parts[styleIndex].trim()]) ??
        (0, SubtitlePosition.bottom);
    final (body, position) = _scanAssText(parts[textIndex], style, alignment);
    out.add(start, end, body, position, ass: true);
  }
  return out.list;
}

List<String> _assFormat(String value) => [
  for (final field in value.split(',')) field.trim().toLowerCase(),
];

Map<String, (int, SubtitlePosition)> _assStyles(List<String> lines) {
  final styles = <String, (int, SubtitlePosition)>{};
  var inStyles = false;
  var legacy = false;
  var name = -1, bold = -1, italic = -1, underline = -1, alignment = -1;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('[') && line.endsWith(']')) {
      final section = line.toLowerCase();
      legacy = section == '[v4 styles]';
      inStyles = legacy || section == '[v4+ styles]';
      name = -1;
      continue;
    }
    if (!inStyles) continue;
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1);
    if (key == 'format') {
      final fields = _assFormat(value);
      name = fields.indexOf('name');
      bold = fields.indexOf('bold');
      italic = fields.indexOf('italic');
      underline = fields.indexOf('underline');
      alignment = fields.indexOf('alignment');
    } else if (key == 'style' && name >= 0) {
      final parts = value.split(',');
      if (name >= parts.length) continue;
      int? numberAt(int index) => index >= 0 && index < parts.length
          ? int.tryParse(parts[index].trim(), radix: 10)
          : null;
      final style =
          (numberAt(bold) == -1 ? _bold : 0) |
          (numberAt(italic) == -1 ? _italic : 0) |
          (numberAt(underline) == -1 ? _underline : 0);
      final position = _assAlignment(numberAt(alignment), legacy: legacy);
      styles[parts[name].trim()] = (style, position ?? SubtitlePosition.bottom);
    }
  }
  return styles;
}

SubtitlePosition? _assAlignment(int? value, {required bool legacy}) {
  if (value == null) return null;
  if (value >= 1 && value <= 3) return SubtitlePosition.bottom;
  if (legacy) {
    if (value >= 5 && value <= 7) return SubtitlePosition.top;
    if (value >= 9 && value <= 11) return SubtitlePosition.middle;
  } else {
    if (value >= 4 && value <= 6) return SubtitlePosition.middle;
    if (value >= 7 && value <= 9) return SubtitlePosition.top;
  }
  return null;
}

const _defaultAssFormat = [
  'layer',
  'start',
  'end',
  'style',
  'name',
  'marginl',
  'marginr',
  'marginv',
  'effect',
  'text',
];

/// 按逗号切成 [n] 段，最后一段包含其余全部内容；段数不足时返回 null。
List<String>? _splitN(String s, int n) {
  final out = <String>[];
  var from = 0;
  for (var i = 0; i < n - 1; i++) {
    final comma = s.indexOf(',', from);
    if (comma < 0) return null;
    out.add(s.substring(from, comma));
    from = comma + 1;
  }
  out.add(s.substring(from));
  return out;
}

final _assTimeRe = RegExp(r'^(\d+):(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$');

/// `H:MM:SS.cc`（百分之一秒）。
Duration? _assTime(String s) {
  final m = _assTimeRe.firstMatch(s.trim());
  if (m == null) return null;
  final frac = m[4] ?? '0';
  return _time(m[1], m[2], m[3], frac, frac.length);
}

final _assEscape = RegExp(r'\\[Nnh]');

String _decodeAssEscape(Match match) => switch (match[0]) {
  r'\N' => '\n',
  r'\h' => '\u00A0',
  _ => ' ',
};

class _AssTags {
  _AssTags([this.defaults = 0]) : style = defaults;

  final int defaults;
  int style;
  bool drawing = false;
  SubtitlePosition? position;

  /// 覆盖块只扫描一次。括号里的字形和位置指令属于动画等未支持的效果。
  void scan(String s, int from, int end, {bool alignmentOnly = false}) {
    var depth = 0;
    for (var i = from; i < end; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x28) depth++; // (
      if (c == 0x29 && depth > 0) depth--; // )
      if (c != 0x5C || i + 1 == end) continue; // \
      final command = s.codeUnitAt(i + 1);
      if (alignmentOnly && command != 0x61) continue; // a
      // 保留原有的绘图指令过滤规则，包括括号中的 \p。
      if (depth > 0 && command != 0x70) continue;

      var arg = i + 2;
      final modernAlignment =
          command == 0x61 && arg < end && s.codeUnitAt(arg) == 0x6E; // an
      if (modernAlignment) arg++;
      var next = arg;
      final negative = next < end && s.codeUnitAt(next) == 0x2D;
      if (negative && command != 0x70) next++;
      final digits = next;
      var number = 0;
      while (next < end) {
        final digit = s.codeUnitAt(next) - 0x30;
        if (digit < 0 || digit > 9) break;
        // 样式只需区分 0、1、正数与有限的对齐值，避免超长数字溢出。
        number = min(1000, number * 10 + digit);
        next++;
      }
      final hasNumber = next > digits;
      if (command == 0x70) {
        // p
        if (hasNumber) drawing = number > 0;
        i = next - 1;
        continue;
      }
      while (next < end && s.codeUnitAt(next) <= 0x20) {
        next++;
      }
      i = next - 1;
      if (next < end && s.codeUnitAt(next) != 0x5C) continue;
      if (command == 0x72 && !hasNumber && !negative) {
        // r
        style = defaults;
        continue;
      }
      if (!hasNumber) continue;
      if (negative) number = -number;
      switch (command) {
        case 0x61: // a
          if (!alignmentOnly || modernAlignment) {
            position ??= _assAlignment(number, legacy: !modernAlignment);
          }
        case 0x62: // b
          _set(_bold, number > 0);
        case 0x69: // i
          if (number == 0 || number == 1) _set(_italic, number == 1);
        case 0x75: // u
          if (number == 0 || number == 1) _set(_underline, number == 1);
      }
    }
  }

  void _set(int bit, bool enabled) {
    style = enabled ? style | bit : style & ~bit;
  }
}

/// 去掉 `{…}` 覆盖标签与绘图指令。没有 `}` 的 `{` 之后全部按普通文字处理。
(_CueText, SubtitlePosition) _scanAssText(
  String s,
  int style,
  SubtitlePosition alignment,
) {
  final out = _CueText(s.length);
  final tags = _AssTags(style);
  var from = 0;
  while (true) {
    final open = s.indexOf('{', from);
    final close = open < 0 ? -1 : s.indexOf('}', open + 1);
    if (close < 0) break; // 其后没有完整的覆盖标签
    if (!tags.drawing) out.write(s, from, open, tags.style);
    tags.scan(s, open + 1, close);
    from = close + 1;
  }
  if (!tags.drawing) out.write(s, from, s.length, tags.style);
  return (out, tags.position ?? alignment);
}
