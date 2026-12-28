import 'dart:convert';
import 'dart:typed_data';

import '../../../core/text/app_text.dart';

/// 播放列表中一个地址的用途，决定本地媒体代理如何处理它的响应（architecture §6.4）。
enum HlsUriKind {
  /// 子播放列表（`EXT-X-STREAM-INF` 之后的行、音视频 `EXT-X-MEDIA` / `EXT-X-I-FRAME-STREAM-INF`
  /// / `EXT-X-RENDITION-REPORT` 的 `URI`）。
  playlist,

  /// 字幕子播放列表（`EXT-X-MEDIA:TYPE=SUBTITLES` 的 `URI`），其中的分片为 WebVTT。
  subtitlePlaylist,

  /// 分片（`EXTINF` 之后的 URI 行）。
  media,

  /// 初始化分片（`EXT-X-MAP`）。
  init,

  /// 部分分片（`EXT-X-PART` / `EXT-X-PRELOAD-HINT`）。
  part,

  /// 密钥（`EXT-X-KEY` / `EXT-X-SESSION-KEY`）。
  key,
}

/// 分片的 AES-128 加密参数（`EXT-X-KEY:METHOD=AES-128`，RFC 8216 §5.2）。
///
/// 代理自己解密这类分片，播放器拿到的是明文，因此改写后的播放列表中不再有对应的 `EXT-X-KEY`。
class HlsAes128 {
  const HlsAes128(this.keyUri, this.iv);

  /// 密钥地址；无法解析时为 null。
  final Uri? keyUri;

  /// 16 字节 IV：标签给出的 `IV`，否则为分片的媒体序号（大端）。
  final Uint8List iv;

  @override
  bool operator ==(Object other) =>
      other is HlsAes128 && other.keyUri == keyUri && _sameBytes(other.iv, iv);

  @override
  int get hashCode => Object.hash(keyUri, Object.hashAll(iv));
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 主播放列表中的一条字幕轨（`EXT-X-MEDIA:TYPE=SUBTITLES`），见 [rewriteHlsPlaylist] 的 `onSubtitleRendition`。
class HlsSubtitleRendition {
  const HlsSubtitleRendition({
    required this.url,
    this.name,
    this.language,
    this.groupId,
  });

  /// 字幕子播放列表经 `map` 换成的地址（代理地址）。
  final String url;

  /// `NAME` / `LANGUAGE`：去掉控制字符与方向控制符、首尾空白，最多 [maxLabelLength] 个字符；为空时为 null。
  final String? name;
  final String? language;

  /// `GROUP-ID`（原样，仅用于与变体的 `SUBTITLES` 属性比较）。
  final String? groupId;

  static const maxLabelLength = 64;

  @override
  bool operator ==(Object other) =>
      other is HlsSubtitleRendition &&
      other.url == url &&
      other.name == name &&
      other.language == language &&
      other.groupId == groupId;

  @override
  int get hashCode => Object.hash(url, name, language, groupId);

  @override
  String toString() => 'HlsSubtitleRendition($url, $name, $language)';
}

/// 主播放列表中播放器会选的变体（`BANDWIDTH` 最高的，相同时取先出现的；mpv 默认 `hls-bitrate=max`）
/// 引用的字幕组（`SUBTITLES` 属性）；没有变体或该变体不引用字幕组时为 null。
String? hlsPreferredSubtitleGroup(String master) {
  String? group;
  var best = -1;
  for (final raw in const LineSplitter().convert(master)) {
    final line = raw.trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final a = parseHlsAttributes(line.substring('#EXT-X-STREAM-INF:'.length));
    final bandwidth = int.tryParse(a['BANDWIDTH'] ?? '') ?? 0;
    if (bandwidth > best) {
      best = bandwidth;
      group = a['SUBTITLES'];
    }
  }
  return group;
}

/// 把 [uri]（无法解析或不受支持时为 null）换成播放器应当请求的地址。
/// [aes] 非 null 时该地址的内容需要由调用方按 AES-128 解密后再交给播放器。
typedef HlsUriMapper = String Function(
  Uri? uri,
  HlsUriKind kind, [
  HlsAes128? aes,
]);

/// 播放列表的地址数、地址总字节数或条目数超过上限。
class HlsLimitException implements Exception {
  const HlsLimitException(this.message);

  final AppText message;

  @override
  String toString() => 'HlsLimitException: $message';
}

/// 2 万个 300 字节的地址约 6 MiB，留出余量，同时限制长基址反复展开的开销。
const defaultMaxHlsUriBytes = 16 * 1024 * 1024;

/// 字幕层发给回环代理的请求标记，仅用于领取带共享头部的字幕数据。
const hlsSubtitleRequestHeader = 'x-tsumugi-subtitle';

/// 用于确认资源格式和读取文件开头的时间映射。
const hlsSubtitleProbeBytes = 1024;

/// HLS 字幕单片及初始化部分的大小上限。
const maxHlsSubtitleSegmentBytes = 1024 * 1024;

/// 解析前按基址与引用的长度累计估算展开后的地址总字节数。
final class HlsUriByteBudget {
  HlsUriByteBudget(Uri base, {this.maxBytes = defaultMaxHlsUriBytes})
    : _baseLength = base.toString().length,
      _remaining = maxBytes;

  final int maxBytes;
  final int _baseLength;
  int _remaining;

  static final _possiblyEscaped = RegExp(r'[^A-Za-z0-9._~-]+');

  void check(String reference) {
    // 计入整个基址，即使引用是绝对地址；为解析时补入的路径分隔符留出余量。
    _charge(_baseLength + reference.length + 3);
    // 百分号编码每个 ASCII 字节最多占 3 个字符。非 ASCII 的 UTF-16 单元最多按 9 个计。
    for (final match in _possiblyEscaped.allMatches(reference)) {
      var extra = 0;
      for (var i = match.start; i < match.end; i++) {
        extra += reference.codeUnitAt(i) < 0x80 ? 2 : 8;
      }
      _charge(extra);
    }
  }

  void _charge(int bytes) {
    _remaining -= bytes;
    if (_remaining < 0) {
      throw HlsLimitException(AppText(AppTextId.errPlaylistBytes, [maxBytes]));
    }
  }
}

/// 字节是否以 HLS 播放列表开头（可带 UTF-8 BOM 与前导空白）。
bool looksLikeHlsPlaylist(List<int> head) => _startsWithText(head, '#EXTM3U');

/// 是否有单独一行的 `#EXT-X-ENDLIST` 标签（允许首尾空白）。
bool hlsHasEndList(String text) =>
    LineSplitter.split(text).any((line) => line.trim() == '#EXT-X-ENDLIST');

/// 字节是否以 WebVTT 文件头开头（可带 UTF-8 BOM）：`WEBVTT` 之后必须是空格、制表符、换行或结尾
/// （与解析器的格式识别一致，`WEBVTTX` 不算）。
bool looksLikeWebVtt(List<int> head) {
  if (!_startsWithText(head, 'WEBVTT', skipSpace: false)) return false;
  final bom = head.length >= 3 && head[0] == 0xEF && head[1] == 0xBB;
  final next = (bom ? 3 : 0) + 6;
  return head.length <= next || _isSpace(head[next]);
}

bool _startsWithText(List<int> head, String tag, {bool skipSpace = true}) {
  var i = 0;
  if (head.length >= 3 &&
      head[0] == 0xEF &&
      head[1] == 0xBB &&
      head[2] == 0xBF) {
    i = 3;
  }
  while (skipSpace && i < head.length && _isSpace(head[i])) {
    i++;
  }
  if (head.length - i < tag.length) return false;
  for (var j = 0; j < tag.length; j++) {
    if (head[i + j] != tag.codeUnitAt(j)) return false;
  }
  return true;
}

bool _isSpace(int b) => b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D;

/// 改写 HLS 播放列表（RFC 8216），让播放器只会请求 [map] 给出的地址。
///
/// - 只保留 [_keptTags] 中的标签（其余标签、普通注释整行删除）：未知标签可能用任意属性名携带地址
///   （如 `EXT-X-DATERANGE` 的 `X-ASSET-LIST`），无法可靠改写；
/// - 每个 URI 行与保留标签中的 `URI="…"` 属性都基于 [base]（播放列表的最终地址，即重定向之后）
///   解析后交给 [map]；改写后仍含有其他 `…URI=` 属性的行同样删除；
/// - `EXT-X-KEY:METHOD=AES-128` 不输出，其后的分片与初始化分片带上 [HlsAes128] 交给 [map]
///   （由代理解密）。AES-128 与 `EXT-X-BYTERANGE` 同时出现时，分片以 null 地址交给 [map]（不支持）。
///   其他加密方式（`SAMPLE-AES` 等）的 `EXT-X-KEY` 原样改写，密钥由播放器经代理取得。
///
/// [onByteRange] 在分片（`EXT-X-BYTERANGE`）或初始化分片（`EXT-X-MAP` 的 `BYTERANGE`）以字节区间引用资源时，
/// 于交给 [map] 之前收到该区间（起点, 长度）；`EXT-X-BYTERANGE` 省略起点时须接在同一资源的上一分片区间之后
/// （RFC 8216 §4.3.2.2），`EXT-X-MAP` 省略起点时为 0。无效区间不报告。
/// [subtitleMediaPlaylist] 只改写字幕子播放列表使用的分片、MAP 和密钥，并拒绝无效的区间与 MAP。
///
/// [onSubtitleRendition] 给出时，字幕轨（`EXT-X-MEDIA:TYPE=SUBTITLES`）整行不输出：其 `URI` 照常以
/// [HlsUriKind.subtitlePlaylist] 交给 [map]，结果连同名称 / 语言交给 [onSubtitleRendition]（没有 `URI` 的忽略）。
/// 播放器因此看不到字幕轨，由应用自己取（architecture §6.4.7，#84）。
///
/// [maxUris] 统计 URI 行、参与改写的 `URI` 属性和实际用到的 AES-128 密钥地址（每个标签最多一次）。
/// [maxUriBytes] 限制展开后的地址总字节数；只给出 [maxUris] 时使用 [defaultMaxHlsUriBytes]。
/// 超过任一上限时，在解析该地址前抛出 [HlsLimitException]。
/// 输入不是播放列表（首个非空行不是 `#EXTM3U`）时抛出 [FormatException]。
String rewriteHlsPlaylist(
  String text, {
  required Uri base,
  required HlsUriMapper map,
  int? maxUris,
  int? maxUriBytes,
  void Function(int offset, int length)? onByteRange,
  void Function(HlsSubtitleRendition rendition)? onSubtitleRendition,
  bool subtitleMediaPlaylist = false,
}) {
  final lines = LineSplitter.split(
    text,
    text.startsWith('﻿') ? 1 : 0,
  ).map((line) => line.trim()).where((line) => line.isNotEmpty).iterator;
  if (!lines.moveNext() || lines.current != '#EXTM3U') {
    throw const FormatException('not an HLS playlist');
  }
  final out = ['#EXTM3U'];
  final byteLimit =
      maxUriBytes ?? (maxUris == null ? null : defaultMaxHlsUriBytes);
  final uriBudget = byteLimit == null
      ? null
      : HlsUriByteBudget(base, maxBytes: byteLimit);
  var uriCount = 0;
  var nextIsPlaylist = false;
  var sequence = 0;
  // 当前生效的 AES-128 密钥：(按需解析的密钥地址, 显式 IV)。
  (Uri? Function(), Uint8List?)? aes;
  var unsupportedAes = false;
  String? byteRange;
  // 紧邻的上一媒体分片有有效区间时，记录它的地址与区间终点（不含）。
  (Uri, int)? previousRange;

  void checkUriLimit(String reference) {
    if (maxUris != null && ++uriCount > maxUris) {
      throw HlsLimitException(AppText(AppTextId.errPlaylistUris, [maxUris]));
    }
    uriBudget?.check(reference);
  }

  Uri? resolveUri(String reference) {
    checkUriLimit(reference);
    return _resolve(base, reference);
  }

  HlsAes128? aesFor(int seq) => switch (aes) {
    null => null,
    (final key, final iv) => HlsAes128(key(), iv ?? _sequenceIv(seq)),
  };

  while (lines.moveNext()) {
    final line = lines.current;
    if (!line.startsWith('#')) {
      checkUriLimit(line);
      final uri = _resolve(base, line);
      if (nextIsPlaylist) {
        out.add(map(uri, HlsUriKind.playlist));
      } else {
        final prior = previousRange;
        final offset = prior != null && prior.$1 == uri ? prior.$2 : null;
        final value = byteRange;
        final range = value == null ? null : _byteRange(value, offset);
        if (subtitleMediaPlaylist && value != null && range == null) {
          throw const FormatException('字幕分片的字节区间无效');
        }
        if (subtitleMediaPlaylist && range != null) {
          // 改写后的同一资源可能因 MAP 不同得到不同地址，使用已算出的显式起点。
          out[out.lastIndexWhere((l) => l.startsWith('#EXT-X-BYTERANGE:'))] =
              '#EXT-X-BYTERANGE:${range.$2}@${range.$1}';
        }
        previousRange = uri != null && range != null
            ? (uri, range.$1 + range.$2)
            : null;
        if (aes != null && (byteRange != null || unsupportedAes)) {
          out.add(map(null, HlsUriKind.media));
        } else {
          if (range case (final o, final n)?) onByteRange?.call(o, n);
          out.add(map(uri, HlsUriKind.media, aesFor(sequence)));
        }
        sequence++;
      }
      nextIsPlaylist = false;
      byteRange = null;
      continue;
    }
    final colon = line.indexOf(':');
    final tag = colon < 0 ? line : line.substring(0, colon);
    if (!_keptTags.contains(tag)) continue;
    if (subtitleMediaPlaylist &&
        (_uriKindOf[tag] == HlsUriKind.playlist ||
            _uriKindOf[tag] == HlsUriKind.part ||
            tag == '#EXT-X-STREAM-INF' ||
            tag == '#EXT-X-MEDIA')) {
      continue;
    }
    if (tag == '#EXT-X-STREAM-INF') nextIsPlaylist = true;
    if (tag == '#EXT-X-MEDIA-SEQUENCE') {
      sequence = int.tryParse(line.substring(colon + 1).trim()) ?? 0;
    }
    if (tag == '#EXT-X-BYTERANGE') {
      byteRange = colon < 0 ? '' : line.substring(colon + 1);
    }
    if (tag == '#EXT-X-KEY') {
      final method = _attribute(line, 'METHOD');
      if (method == 'NONE') {
        aes = null;
        unsupportedAes = false;
      } else if (method == 'AES-128') {
        final uriValue = _uriAttribute.firstMatch(line)?.group(2);
        final ivText = _attribute(line, 'IV');
        final iv = ivText == null ? null : _parseIv(ivText);
        // 密钥随用到它的分片交给 map，第一次解析时才扣额度。
        late final key = uriValue == null ? null : resolveUri(uriValue);
        aes = (() => key, iv);
        // 显式 IV 无法解析、或缺少 URI：之后的分片不支持。
        unsupportedAes = uriValue == null || (ivText != null && iv == null);
        continue; // 由代理解密，不交给播放器
      } else {
        aes = null;
        unsupportedAes = false;
      }
    }
    final mapAttributes = tag == '#EXT-X-MAP' && colon >= 0
        ? parseHlsAttributes(line.substring(colon + 1))
        : const <String, String>{};
    final mapByteRange = mapAttributes['BYTERANGE'];
    if (subtitleMediaPlaylist && tag == '#EXT-X-MAP') {
      final uris = _uriAttribute.allMatches(line).iterator;
      final uri = uris.moveNext() ? uris.current[2] : null;
      if (uri == null ||
          uri.isEmpty ||
          uri != mapAttributes['URI'] ||
          uris.moveNext() ||
          _anyUriAttribute.hasMatch(line.replaceAll(_uriAttribute, '')) ||
          (mapByteRange != null && _byteRange(mapByteRange, 0) == null) ||
          (aes != null &&
              (aes.$2 == null || unsupportedAes || mapByteRange != null))) {
        throw const FormatException('字幕初始化分片无效');
      }
    }
    if (tag == '#EXT-X-MAP' && aes != null) {
      // 加密的初始化分片：按 RFC 8216 必须有显式 IV。
      final (key, iv) = aes;
      final uriValue = _uriAttribute.firstMatch(line)?.group(2);
      if (iv == null || unsupportedAes || uriValue == null) continue;
      if (mapByteRange != null) continue;
      final uri = resolveUri(uriValue);
      out.add(
        '#EXT-X-MAP:URI="${map(uri, HlsUriKind.init, HlsAes128(key(), iv))}"',
      );
      continue;
    }
    if (tag == '#EXT-X-PART' && aes != null) continue; // 低延迟分片暂不支持加密
    if (colon < 0) {
      out.add(line);
      continue;
    }
    final subtitleMedia =
        tag == '#EXT-X-MEDIA' &&
        parseHlsAttributes(line.substring(colon + 1))['TYPE'] == 'SUBTITLES';
    if (subtitleMedia && onSubtitleRendition != null) {
      final a = parseHlsAttributes(line.substring(colon + 1));
      if (a['URI'] case final uriValue?) {
        onSubtitleRendition(
          HlsSubtitleRendition(
            url: map(resolveUri(uriValue), HlsUriKind.subtitlePlaylist),
            name: _label(a['NAME']),
            language: _label(a['LANGUAGE']),
            groupId: a['GROUP-ID'],
          ),
        );
      }
      continue;
    }
    final kind = switch (tag) {
      '#EXT-X-MEDIA' when subtitleMedia => HlsUriKind.subtitlePlaylist,
      _ => _uriKindOf[tag] ?? HlsUriKind.media,
    };
    final rewritten = line.replaceAllMapped(_uriAttribute, (m) {
      final uri = resolveUri(m[2]!);
      if ((mapByteRange == null ? null : _byteRange(mapByteRange, 0))
          case (final o, final n)?) {
        onByteRange?.call(o, n);
      }
      return '${m[1]}URI="${map(uri, kind)}"';
    });
    // 剩下的部分（去掉刚写入的 URI 值）若还有别的 `…URI=` 属性，整行删除。
    final rest = rewritten.replaceAll(_quotedUriAttribute, '');
    if (_anyUriAttribute.hasMatch(rest)) continue;
    out.add(rewritten);
  }
  return '${out.join('\n')}\n';
}

/// `<n>[@<o>]` → (起点, 长度)；省略起点时为 [defaultOffset]，无效时为 null。
(int, int)? _byteRange(String value, int? defaultOffset) {
  final m = RegExp(r'^\s*(\d+)(?:@(\d+))?\s*$').firstMatch(value);
  if (m == null) return null;
  final n = int.tryParse(m[1]!);
  final o = m[2] == null ? defaultOffset : int.tryParse(m[2]!);
  // 先做减法校验上界，避免起点加长度溢出。
  const maxEnd = 9007199254740992; // 2^53
  if (n == null || o == null || n <= 0 || o < 0 || o > maxEnd - n) {
    return null;
  }
  return (o, n);
}

/// 属性值（去掉引号）；没有该属性时为 null。
String? _attribute(String line, String name) {
  final m = RegExp('[:,]$name=("[^"]*"|[^,]*)').firstMatch(line);
  if (m == null) return null;
  final v = m.group(1)!;
  return v.startsWith('"') ? v.substring(1, v.length - 1) : v;
}

/// RFC 8216 §4.2 的属性列表：`NAME=value`（值可为带引号的字符串），以逗号分隔；带引号的值去掉引号，
/// 引号内的逗号与等号不会被当成新的属性；同名时取第一个。名称不是 `[A-Z0-9-]+` 的、没有 `=` 的、
/// 引号未闭合的属性忽略。逐字符扫描一遍（线性时间：播放列表来自外部，正则在畸形长串上可能耗时超平方）。
Map<String, String> parseHlsAttributes(String list) {
  final out = <String, String>{};
  final n = list.length;
  var i = 0;
  while (i < n) {
    final keyStart = i;
    while (i < n && list.codeUnitAt(i) != _eq && list.codeUnitAt(i) != _comma) {
      i++;
    }
    if (i >= n || list.codeUnitAt(i) == _comma) {
      i++; // 没有 `=`：跳过这一段
      continue;
    }
    final key = list.substring(keyStart, i).trim();
    i++; // `=`
    String? value;
    if (i < n && list.codeUnitAt(i) == _quote) {
      final close = list.indexOf('"', i + 1);
      if (close < 0) break; // 引号未闭合：其后都不可信
      value = list.substring(i + 1, close);
      i = close + 1;
      while (i < n && list.codeUnitAt(i) != _comma) {
        i++;
      }
    } else {
      final valueStart = i;
      while (i < n && list.codeUnitAt(i) != _comma) {
        i++;
      }
      value = list.substring(valueStart, i).trim();
    }
    i++; // `,`
    if (_attributeName.hasMatch(key)) out.putIfAbsent(key, () => value!);
  }
  return out;
}

const _eq = 0x3D, _comma = 0x2C, _quote = 0x22;
final _attributeName = RegExp(r'^[A-Z0-9-]+$');

/// 控制字符（C0 / C1 / DEL）与方向控制符（LRM / RLM、嵌入 / 覆盖 / 隔离）。
bool _isLabelNoise(int c) =>
    c < 0x20 ||
    (c >= 0x7f && c <= 0x9f) ||
    c == 0x200e ||
    c == 0x200f ||
    (c >= 0x202a && c <= 0x202e) ||
    (c >= 0x2066 && c <= 0x2069);

/// 显示用的名称：去掉控制字符、方向控制符与首尾空白，最多
/// [HlsSubtitleRendition.maxLabelLength] 个字符；为空时为 null。
String? _label(String? value) {
  if (value == null) return null;
  final runes = [
    for (final c in value.runes)
      if (!_isLabelNoise(c)) c,
  ];
  final s = String.fromCharCodes(
    runes.take(HlsSubtitleRendition.maxLabelLength),
  ).trim();
  return s.isEmpty ? null : s;
}

/// `0x` 开头、最多 32 位十六进制数，左侧补零为 16 字节；无效时为 null。
Uint8List? _parseIv(String text) {
  final m = RegExp(r'^0[xX]([0-9a-fA-F]{1,32})$').firstMatch(text.trim());
  if (m == null) return null;
  final hex = m.group(1)!.padLeft(32, '0');
  return Uint8List.fromList([
    for (var i = 0; i < 32; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

Uint8List _sequenceIv(int sequence) {
  final iv = Uint8List(16);
  var v = sequence;
  for (var i = 15; i >= 8 && v > 0; i--) {
    iv[i] = v & 0xFF;
    v >>= 8;
  }
  return iv;
}

Uri? _resolve(Uri base, String value) {
  try {
    return base.resolve(value.trim());
  } on FormatException {
    return null;
  }
}

/// 属性列表中名为 `URI` 的属性（前面是 `:` 或 `,`，避免匹配 `SERVER-URI`）。
final _uriAttribute = RegExp(r'([:,])URI="([^"]*)"');
final _quotedUriAttribute = RegExp(r'[:,]URI="[^"]*"');
final _anyUriAttribute = RegExp('URI\\s*=', caseSensitive: false);

/// 保留的标签：RFC 8216 中播放器需要、且地址只出现在 `URI` 属性或下一行的标签。
/// 不保留：`EXT-X-DATERANGE`（插播广告等用任意属性携带地址）、`EXT-X-SESSION-DATA`、
/// `EXT-X-CONTENT-STEERING`、`EXT-X-DEFINE`（变量替换会改变地址）、`EXT-X-SKIP` 以及非标准标签。
const _keptTags = {
  '#EXTM3U',
  '#EXT-X-VERSION',
  '#EXT-X-INDEPENDENT-SEGMENTS',
  '#EXT-X-START',
  '#EXTINF',
  '#EXT-X-BYTERANGE',
  '#EXT-X-DISCONTINUITY',
  '#EXT-X-KEY',
  '#EXT-X-MAP',
  '#EXT-X-PROGRAM-DATE-TIME',
  '#EXT-X-GAP',
  '#EXT-X-BITRATE',
  '#EXT-X-PART',
  '#EXT-X-TARGETDURATION',
  '#EXT-X-MEDIA-SEQUENCE',
  '#EXT-X-DISCONTINUITY-SEQUENCE',
  '#EXT-X-ENDLIST',
  '#EXT-X-PLAYLIST-TYPE',
  '#EXT-X-I-FRAMES-ONLY',
  '#EXT-X-PART-INF',
  '#EXT-X-SERVER-CONTROL',
  '#EXT-X-PRELOAD-HINT',
  '#EXT-X-RENDITION-REPORT',
  '#EXT-X-MEDIA',
  '#EXT-X-STREAM-INF',
  '#EXT-X-I-FRAME-STREAM-INF',
  '#EXT-X-SESSION-KEY',
};

const _uriKindOf = {
  '#EXT-X-KEY': HlsUriKind.key,
  '#EXT-X-SESSION-KEY': HlsUriKind.key,
  '#EXT-X-MEDIA': HlsUriKind.playlist,
  '#EXT-X-I-FRAME-STREAM-INF': HlsUriKind.playlist,
  '#EXT-X-RENDITION-REPORT': HlsUriKind.playlist,
  '#EXT-X-MAP': HlsUriKind.init,
  '#EXT-X-PART': HlsUriKind.part,
  '#EXT-X-PRELOAD-HINT': HlsUriKind.part,
};
