/// HLS 字幕轨（WebVTT）的取回与解析（architecture §6.4.7「HLS 字幕轨」，#84）。
///
/// 字幕轨不交给播放器：本地媒体代理改写主播放列表时登记它（`MediaProxySession.subtitleTracks`），
/// 这里经**回环地址**请求同一会话的代理地址取字幕播放列表与分片，因此主机白名单（含每一跳重定向）、
/// Cookie、限速、播放列表大小上限、`prepareTimeout` 与 WebVTT 文件头识别都与播放器的请求相同；
/// 本地来源会话（离线回放）同样适用。只请求与字幕播放列表同一会话（同一端口、同一令牌）的回环地址。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import '../network/content_range.dart';
import '../network/media/hls_playlist.dart';
import '../network/network_exception.dart';
import '../network/source_http_client.dart' show NetCancellation;
import 'subtitle_loader.dart' show isolateThreshold;
import 'subtitle_parser.dart';
import '../../core/text/app_text.dart';

export '../network/media/hls_playlist.dart' show maxHlsSubtitleSegmentBytes;

/// 字幕播放列表的大小上限（与代理的播放列表上限相同）。
const maxHlsSubtitlePlaylistBytes = 4 * 1024 * 1024;

/// 一条字幕轨最多的分片与 MAP 地址数（含重复地址）。
const maxHlsSubtitleSegments = 10000;

/// 一条字幕轨所有分片合计的大小上限；超过时停止再取，已取到的照常显示。
const maxHlsSubtitleTotalBytes = 8 * 1024 * 1024;

/// 每个请求（字幕播放列表或分片）的总时限。
const hlsSubtitleRequestTimeout = Duration(seconds: 30);

// 映射通常来自紧邻区间；限制回查次数，避免跨过大量无映射或失败的区间。
const _maxLookbackRanges = 8;
const _lookbackTimeout = Duration(seconds: 10);

/// 字幕播放列表中的一个分片：[start] 为它在播放列表时间轴上的开始时间（前面分片 `EXTINF` 之和）。
class HlsSubtitleSegment {
  const HlsSubtitleSegment(
    this.url,
    this.start, {
    this.range,
    this.initialization,
  });

  final Uri url;
  final Duration start;
  final (int, int)? range;
  final (Uri, (int, int)?)? initialization;

  @override
  bool operator ==(Object other) =>
      other is HlsSubtitleSegment &&
      other.url == url &&
      other.start == start &&
      other.range == range &&
      other.initialization == initialization;

  @override
  int get hashCode => Object.hash(url, start, range, initialization);

  @override
  String toString() => 'HlsSubtitleSegment($url, $start)';
}

/// 解析（代理改写过的）字幕子播放列表：每个 URI 行一个分片，地址基于 [base] 解析；
/// 没有区间且使用相同初始化部分的重复地址只保留第一个。
/// 不是播放列表、分片地址行超过 [maxSegments] 个或展开后的地址总字节数超限时抛 [SubtitleFormatException]。
List<HlsSubtitleSegment> parseHlsSubtitlePlaylist(
  String text,
  Uri base, {
  int maxSegments = maxHlsSubtitleSegments,
}) {
  if (text.contains('\x00')) {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitlePlaylistInvalid),
    );
  }
  final entries = <(Uri?, (int, int)?)>[];
  (int, int)? range;
  var segmentCount = 0;
  final String rewritten;
  try {
    rewritten = rewriteHlsPlaylist(
      text,
      base: base,
      maxUriBytes: defaultMaxHlsUriBytes,
      subtitleMediaPlaylist: true,
      onByteRange: (o, n) => range = (o, n),
      map: (uri, kind, [aes]) {
        final currentRange = range;
        range = null;
        if (kind != HlsUriKind.media && kind != HlsUriKind.init) return '';
        if (++segmentCount > maxSegments) {
          throw SubtitleFormatException(
            AppText(AppTextId.errSubtitleSegmentCount, [maxSegments]),
          );
        }
        entries.add((aes == null ? uri : null, currentRange));
        return '\x00${entries.length - 1}';
      },
    );
  } on HlsLimitException catch (e) {
    throw SubtitleFormatException(e.message);
  } on FormatException {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitlePlaylistOrRange),
    );
  }
  (Uri, (int, int)?) entryOf(String value) {
    final (url, range) = entries[int.parse(value.substring(1))];
    // 无效地址保留为失败分片，仍占用原来的播放时间。
    return (url ?? base.replace(path: '/invalid'), range);
  }

  final out = <HlsSubtitleSegment>[];
  final seen = <(Uri, (Uri, (int, int)?)?)>{};
  (Uri, (int, int)?)? initialization;
  var at = Duration.zero;
  Duration? pending;
  for (final line in LineSplitter.split(rewritten)) {
    if (line.startsWith('#')) {
      if (line.startsWith('#EXT-X-MAP:')) {
        final attributes = parseHlsAttributes(line.substring(11));
        initialization = entryOf(attributes['URI']!);
      } else if (line.startsWith('#EXTINF:')) {
        final value = line.substring(8).split(',').first.trim();
        final seconds = double.tryParse(value);
        pending = seconds == null || !seconds.isFinite || seconds < 0
            ? Duration.zero
            : Duration(microseconds: (seconds * 1e6).round());
      }
      continue;
    }
    final (url, range) = entryOf(line);
    if (range != null || seen.add((url, initialization))) {
      out.add(
        HlsSubtitleSegment(
          url,
          at,
          range: range,
          initialization: initialization,
        ),
      );
    }
    at += pending ?? Duration.zero;
    pending = null;
  }
  return out;
}

/// 分片内的 cue 时间 [cue] → 播放位置（mpv 的 `time-pos`）。
///
/// RFC 8216 §3.5：MPEG-TS 时间 = cue − `LOCAL` + `MPEGTS` / 90000（没有 [map] 时 `LOCAL` 与 `MPEGTS` 都按 0）。
/// mpv 的位置 = PTS − [presentationStart]（`demuxer-start-time`）。33 位时间戳回绕：差值按 2³³ / 90 kHz
/// 的周期折回到离 0 最近的值。
Duration hlsCueTime(
  Duration cue,
  WebVttTimestampMap? map,
  Duration presentationStart,
) {
  // 以 90 kHz 计算：cue 精确到毫秒（1 ms = 90），开始时间按微秒换算后取整。
  final localMs = map?.local.inMilliseconds ?? 0;
  final mpegts = map?.mpegts ?? 0;
  final startTicks = (presentationStart.inMicroseconds * 9 / 100).round();
  var t = (cue.inMilliseconds - localMs) * 90 + mpegts - startTicks;
  t %= mpegTsWrap; // Dart 的 % 结果非负
  if (t >= mpegTsWrap ~/ 2) t -= mpegTsWrap;
  return Duration(microseconds: (t * 100 / 9).round());
}

/// 取回并解析一条 HLS 字幕轨，返回换算到播放位置的时间轴（architecture §6.4.7）。
///
/// [playlist] 为会话登记的字幕播放列表代理地址（必须是回环地址）。分片从 [position] 所在的那个开始向后取，
/// 再取前面的；最多 [concurrency] 个同时请求。每取完一批（间隔不少于 [progressInterval]）调用一次 [onProgress]。
///
/// 限制：字幕播放列表 [maxHlsSubtitlePlaylistBytes]；分片 [maxSegmentBytes]（超过时跳过该分片）；合计
/// [maxTotalBytes]（按实际读到的字节计，含失败分片已读的部分与并发中的读取）与 [maxSubtitleCues] 条
/// （达到时停止再取）；每个请求 [requestTimeout]（超时即断开连接）。错误与日志中的地址不含会话令牌。
/// 字幕播放列表取不到或无效时抛 [NetworkException] / [SubtitleFormatException]；单个分片失败时跳过，
/// 全部失败时抛第一个错误。[cancellation] 取消时中止全部请求并抛 [NetworkErrorKind.cancelled]。
Future<SubtitleDocument> loadHlsSubtitles(
  Uri playlist, {
  required Duration presentationStart,
  Duration position = Duration.zero,
  NetCancellation? cancellation,
  void Function(SubtitleDocument document)? onProgress,
  int maxSegments = maxHlsSubtitleSegments,
  int maxSegmentBytes = maxHlsSubtitleSegmentBytes,
  int maxTotalBytes = maxHlsSubtitleTotalBytes,
  Duration requestTimeout = hlsSubtitleRequestTimeout,
  int concurrency = 4,
  Duration progressInterval = const Duration(milliseconds: 300),
  void Function(String message)? log,
}) async {
  if (!_isLoopback(playlist) || playlist.pathSegments.length != 3) {
    throw ArgumentError.value(playlist, 'playlist', '不是本地媒体代理的地址');
  }
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..autoUncompress = false
    ..connectionTimeout = requestTimeout;
  bool isCancelled() => cancellation?.isCancelled ?? false;
  final pendingRequests = <void Function()>{};
  cancellation?.whenCancelled.then((_) {
    for (final cancel in pendingRequests) {
      cancel();
    }
    client.close(force: true);
  });
  NetworkException cancelledError() =>
      NetworkException(NetworkErrorKind.cancelled, uri: _redact(playlist));
  try {
    if (isCancelled()) throw cancelledError();
    final (playlistBytes, _) = await _get(
      client,
      playlist,
      maxHlsSubtitlePlaylistBytes,
      requestTimeout,
      pendingRequests: pendingRequests,
    );
    if (isCancelled()) throw cancelledError();
    if (!looksLikeHlsPlaylist(playlistBytes)) {
      throw const SubtitleFormatException(
        AppText(AppTextId.errSubtitlePlaylistInvalid),
      );
    }
    final segments = parseHlsSubtitlePlaylist(
      utf8.decode(playlistBytes, allowMalformed: true),
      playlist,
      maxSegments: maxSegments,
    );
    final order = hlsSubtitleFetchOrder(segments, position);
    final forwardRanges = <String, List<int>>{};
    final earlierRanges = <String, List<int>>{};
    final forwardBatches = <List<int>>[];
    final earlierBatches = <List<int>>[];
    for (final index in order) {
      final segment = segments[index];
      final earlier = index < order.first;
      final batches = earlier ? earlierBatches : forwardBatches;
      if (segment.range == null) {
        batches.add([index]);
      } else {
        final groupedRanges = earlier ? earlierRanges : forwardRanges;
        groupedRanges
            .putIfAbsent(_resourceOf(segment.url), () {
              final batch = <int>[];
              batches.add(batch);
              return batch;
            })
            .add(index);
      }
    }
    final cues = <SubtitleCue>{};
    final budget = _Budget(maxTotalBytes);
    final inits = <(Uri, (int, int)?), Future<(String, WebVttTimestampMap?)>>{};
    final readyInits = <(Uri, (int, int)?), (String, WebVttTimestampMap?)>{};
    final fileMaps = <Uri, WebVttTimestampMap?>{};
    final previousMaps = <String, WebVttTimestampMap>{};
    final lookedBack = <String>{};
    var succeeded = 0;
    var stopped = false;
    Object? firstError;
    StackTrace? firstStack;
    var lastEmit = DateTime.now();
    var lastEmittedCueCount = 0;

    Future<String> fetchText(
      Uri url,
      (int, int)? range, {
      bool prefix = false,
      Duration? timeout,
    }) async {
      if (isCancelled()) throw cancelledError();
      if (!_sameSession(url, playlist)) {
        throw const SubtitleFormatException(
          AppText(AppTextId.errSubtitleSegmentUrl),
        );
      }
      final (bytes, type) = await _get(
        client,
        url,
        prefix ? range!.$2 : maxSegmentBytes,
        timeout ?? requestTimeout,
        pendingRequests: pendingRequests,
        budget: budget,
        range: range,
        prefix: prefix,
      );
      final text = await _decodeSegment(bytes, type, prefix: prefix);
      final size = utf8.encode(text).length;
      budget.charge(max(0, size - bytes.length));
      if (size > maxSegmentBytes) {
        throw SubtitleFormatException(_tooLarge(maxSegmentBytes));
      }
      return text;
    }

    Future<(String, WebVttTimestampMap?)> fetchInit(
      (Uri, (int, int)?) init, {
      Duration? timeout,
    }) async {
      if (readyInits[init] case final header?) return header;
      final text = await fetchText(init.$1, init.$2, timeout: timeout);
      if (!hasHlsWebVttHeader(text)) {
        throw const SubtitleFormatException(
          AppText(AppTextId.errSubtitleInitNotVtt),
        );
      }
      return readyInits[init] = (text.trimRight(), webVttTimestampMap(text));
    }

    SubtitleDocument build() {
      final list = [
        for (final c in cues)
          if (c.end > Duration.zero) c,
      ];
      // 稳定排序：同一开始时间保持取得的顺序。
      final indexed = list.indexed.toList()
        ..sort((a, b) {
          final c = a.$2.start.compareTo(b.$2.start);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      return SubtitleDocument(SubtitleFormat.vtt, [
        for (final (_, c) in indexed) c,
      ]);
    }

    void emitProgress({bool force = false}) {
      final now = DateTime.now();
      if (onProgress != null &&
          cues.length != lastEmittedCueCount &&
          !isCancelled() &&
          (force ||
              lastEmittedCueCount == 0 ||
              now.difference(lastEmit) >= progressInterval)) {
        lastEmit = now;
        lastEmittedCueCount = cues.length;
        onProgress(build());
      }
    }

    Future<WebVttTimestampMap?> lookBack(String resource) async {
      final earlier = earlierRanges[resource];
      if (earlier == null || !lookedBack.add(resource)) return null;
      final clock = Stopwatch()..start();
      Duration remaining() {
        final left = _lookbackTimeout - clock.elapsed;
        return left < requestTimeout ? left : requestTimeout;
      }

      for (final index in earlier.take(_maxLookbackRanges)) {
        if (isCancelled() || stopped || remaining() <= Duration.zero) break;
        final segment = segments[index];
        try {
          final init = segment.initialization;
          final header = init == null
              ? null
              : await fetchInit(init, timeout: remaining());
          final timeout = remaining();
          if (isCancelled() || stopped || timeout <= Duration.zero) break;
          final raw = await fetchText(
            segment.url,
            segment.range,
            timeout: timeout,
          );
          final fragment = hlsWebVttFragment(raw, allowHeaderless: true);
          final map = webVttTimestampMap(fragment) ?? header?.$2;
          if (map != null && !isCancelled() && remaining() > Duration.zero) {
            return map;
          }
        } on _BudgetExhausted {
          rethrow;
        } on Object {
          // 回查只寻找映射；失败的区间交给之后的正常补取处理。
        }
      }
      return null;
    }

    Future<void> loadSegment(
      HlsSubtitleSegment segment, {
      required bool forward,
    }) async {
      if (budget.exhausted) {
        log?.call('HLS subtitles: total size limit reached');
        stopped = true;
        return;
      }
      try {
        final init = segment.initialization;
        final header = init == null
            ? null
            : await inits.putIfAbsent(init, () => fetchInit(init));
        if (isCancelled() || stopped) return;
        final range = segment.range;
        final url = segment.url;
        final resource = _resourceOf(url);
        if (range != null &&
            range.$1 != 0 &&
            header == null &&
            !fileMaps.containsKey(url)) {
          final prefix = await fetchText(url, (
            0,
            min(hlsSubtitleProbeBytes, maxSegmentBytes),
          ), prefix: true);
          if (!hasHlsWebVttHeader(prefix)) {
            throw const SubtitleFormatException(
              AppText(AppTextId.errSubtitleNotVtt),
            );
          }
          fileMaps[url] = webVttTimestampMap(prefix);
        }
        if (isCancelled() || stopped) return;
        final raw = await fetchText(segment.url, range);
        if (isCancelled() || stopped) return;
        final text = hlsWebVttFragment(
          raw,
          allowHeaderless: range != null || header != null,
        );
        final ownMap = webVttTimestampMap(text);
        var fallback = header?.$2;
        if (range != null) {
          if (range.$1 == 0 && header == null) fileMaps[url] = ownMap;
          fallback ??= previousMaps[resource];
          if (ownMap == null && fallback == null && forward) {
            fallback = await lookBack(resource);
          }
          fallback ??= fileMaps[url];
        }
        if (isCancelled() || stopped) return;
        final (complete, added) = completeHlsWebVtt(
          raw,
          text,
          initialization: header,
          ownMap: ownMap,
          fallback: fallback,
          maxBytes: maxSegmentBytes,
        );
        budget.charge(added);
        final parsed = await _parseSegment(complete);
        if (isCancelled() || stopped) return;
        if ((range == null ? null : parsed.timestampMap) case final map?) {
          previousMaps[resource] = map;
        }
        succeeded++;
        final map = parsed.timestampMap;
        for (final c in parsed.cues) {
          if (cues.length >= maxSubtitleCues) {
            stopped = true;
            break;
          }
          cues.add(
            SubtitleCue(
              hlsCueTime(c.start, map, presentationStart),
              hlsCueTime(c.end, map, presentationStart),
              c.text,
              position: c.position,
              spans: c.spans,
            ),
          );
        }
        emitProgress();
      } on _BudgetExhausted {
        log?.call('HLS subtitles: total size limit reached');
        stopped = true;
        firstError ??= SubtitleFormatException(_trackTooLarge(maxTotalBytes));
        return;
      } on Object catch (e, st) {
        if (isCancelled()) return;
        log?.call('HLS subtitle segment failed: $e');
        if (firstError == null) {
          firstError = e;
          firstStack = st;
        }
      }
    }

    Future<void> loadBatches(
      List<List<int>> batches, {
      required bool forward,
    }) async {
      var next = 0;
      Future<void> worker() async {
        while (!stopped && !isCancelled() && next < batches.length) {
          final batch = batches[next++];
          // 补取时按时间顺序处理同资源的区间，避免从较晚区间继承。
          for (final index in forward ? batch : batch.reversed) {
            if (stopped || isCancelled()) return;
            await loadSegment(segments[index], forward: forward);
          }
        }
      }

      await Future.wait([
        for (var i = 0; i < concurrency.clamp(1, 16); i++) worker(),
      ]);
    }

    await loadBatches(forwardBatches, forward: true);
    if (earlierBatches.isNotEmpty) {
      emitProgress(force: true);
      previousMaps.clear();
      await loadBatches(earlierBatches, forward: false);
    }
    if (isCancelled()) throw cancelledError();
    if (succeeded == 0 && firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack ?? StackTrace.current);
    }
    return build();
  } on Object {
    if (isCancelled()) throw cancelledError();
    rethrow;
  } finally {
    client.close(force: true);
  }
}

/// 取分片的顺序（下标）：从 [position] 所在的分片（开始时间不晚于它的最后一个）向后，再从它之前的向前。
List<int> hlsSubtitleFetchOrder(
  List<HlsSubtitleSegment> segments,
  Duration position,
) {
  var at = 0;
  for (var i = 0; i < segments.length; i++) {
    if (segments[i].start <= position) at = i;
  }
  return [
    for (var i = at; i < segments.length; i++) i,
    for (var i = at - 1; i >= 0; i--) i,
  ];
}

Future<String> _decodeSegment(
  Uint8List bytes,
  String? contentType, {
  required bool prefix,
}) {
  // 文件头探测可能截断最后一个 UTF-8 字符，完整分片则必须能严格解码。
  String decode() => prefix
      ? decodeSubtitle(bytes, contentType: contentType)
      : decodeHlsWebVtt(bytes);
  return bytes.length > isolateThreshold
      ? Isolate.run(decode)
      : Future.sync(decode);
}

Future<WebVttSegment> _parseSegment(String text) {
  WebVttSegment parse() => parseWebVttSegment(text);
  return text.length > isolateThreshold
      ? Isolate.run(parse)
      : Future.sync(parse);
}

final _webVttHeader = RegExp(r'^\uFEFF?WEBVTT(?:[ \t\r\n]|$)');
final _webVttFirstLine = RegExp(r'\r\n?|\n');
final _webVttMetadata = RegExp(r'^X-TIMESTAMP-MAP=');

bool hasHlsWebVttHeader(String text) => _webVttHeader.hasMatch(text);

String decodeHlsWebVtt(List<int> bytes) {
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitleSegmentUtf8),
    );
  }
  if (text.contains('\x00')) {
    throw const SubtitleFormatException(AppText(AppTextId.errSubtitleNotText));
  }
  return text;
}

/// 给区间或使用 MAP 的片段补签名，以便读取该片自带的映射。
String hlsWebVttFragment(String raw, {required bool allowHeaderless}) {
  if (hasHlsWebVttHeader(raw)) return raw;
  if (!allowHeaderless) {
    throw const SubtitleFormatException(
      AppText(AppTextId.errSubtitleSegmentNotVtt),
    );
  }
  final body = raw.trimLeft();
  if (hasHlsWebVttHeader(body)) return body;
  if (_webVttMetadata.hasMatch(body)) {
    final lineEnd = _webVttFirstLine.firstMatch(body)?.start ?? body.length;
    final mapLine = body.substring(0, lineEnd);
    final cues = _afterTimestampMap(body);
    final fragment = 'WEBVTT\n$mapLine\n\n$cues';
    if (webVttTimestampMap(fragment) != null && hasWebVttBodyStart(cues)) {
      return fragment;
    }
  } else if (hasWebVttBodyStart(body)) {
    return 'WEBVTT\n\n$body';
  }
  throw const SubtitleFormatException(
    AppText(AppTextId.errSubtitleSegmentNotVtt),
  );
}

String _afterTimestampMap(String body) {
  final firstLine = _webVttFirstLine.firstMatch(body);
  return firstLine == null ? '' : body.substring(firstLine.end).trimLeft();
}

/// 拼接后的字幕超出单片上限。
final class HlsWebVttSizeException extends SubtitleFormatException {
  const HlsWebVttSizeException(super.message);
}

/// 拼接 MAP 和分片。返回文本和原始响应之外计入预算的字节数。
(String, int) completeHlsWebVtt(
  String raw,
  String fragment, {
  (String, WebVttTimestampMap?)? initialization,
  WebVttTimestampMap? ownMap,
  WebVttTimestampMap? fallback,
  required int maxBytes,
}) {
  var text = fragment;
  var applied = ownMap;
  if (initialization != null && !hasHlsWebVttHeader(raw.trimLeft())) {
    var body = raw.trimLeft();
    if (_webVttMetadata.hasMatch(body)) body = _afterTimestampMap(body);
    final (header, map) = initialization;
    if (header.length + 2 + body.length > maxBytes) {
      throw HlsWebVttSizeException(_tooLarge(maxBytes));
    }
    text = '$header\n\n$body';
    applied = map;
  }
  final effective = ownMap ?? fallback;
  if (effective != null && applied != effective) {
    final newline = _webVttFirstLine.firstMatch(text);
    final at = newline?.start ?? text.length;
    final local = effective.local.inMilliseconds;
    String pad(int n, int width) => n.toString().padLeft(width, '0');
    final time =
        '${pad(local ~/ 3600000, 2)}:${pad(local ~/ 60000 % 60, 2)}:'
        '${pad(local ~/ 1000 % 60, 2)}.${pad(local % 1000, 3)}';
    text =
        '${text.substring(0, at)}\nX-TIMESTAMP-MAP=LOCAL:$time,'
        'MPEGTS:${effective.mpegts}${text.substring(at)}';
  }
  if (text.length > maxBytes) {
    throw HlsWebVttSizeException(_tooLarge(maxBytes));
  }
  final bytes = utf8.encode(text).length;
  if (bytes > maxBytes) throw HlsWebVttSizeException(_tooLarge(maxBytes));
  return (text, text == raw ? 0 : max(0, bytes - utf8.encode(raw).length));
}

bool _isLoopback(Uri url) =>
    url.scheme == 'http' &&
    !url.hasQuery &&
    (InternetAddress.tryParse(url.host)?.isLoopback ?? false);

final _subtitleResourceName = RegExp(r'^sub-\d+\.vtt$');

String _resourceOf(Uri url) {
  final name = url.pathSegments.lastOrNull;
  return name != null && _subtitleResourceName.hasMatch(name)
      ? name
      : url.toString();
}

/// [url] 与字幕播放列表 [playlist] 属于同一会话：同一回环地址与端口、同一令牌，路径为 `<令牌>/<编号>/<文件名>`。
bool _sameSession(Uri url, Uri playlist) =>
    _isLoopback(url) &&
    url.host == playlist.host &&
    url.port == playlist.port &&
    url.pathSegments.length == 3 &&
    url.pathSegments.first == playlist.pathSegments.first;

/// 一条字幕轨共用的字节预算：按读到的每一块扣减。
class _Budget {
  _Budget(this.remaining);

  int remaining;

  bool get exhausted => remaining <= 0;

  void charge(int bytes) {
    if (bytes > remaining) {
      remaining = 0;
      throw _BudgetExhausted();
    }
    remaining -= bytes;
  }
}

class _BudgetExhausted implements Exception {}

/// 去掉代理地址中的会话令牌（错误与日志用）：`/<令牌>/<编号>/<文件名>` → `/-/<编号>/<文件名>`。
Uri _redact(Uri url) => url.pathSegments.length == 3
    ? url.replace(pathSegments: ['-', ...url.pathSegments.skip(1)])
    : url.replace(path: '/-');

/// GET [url]（不跟随重定向）：要求完整响应 200 或匹配区间的 206，状态不符抛 [NetworkErrorKind.http]；
/// 超过 [maxBytes]（`Content-Length` 或实际读取）
/// 抛 [SubtitleFormatException]；[budget] 不够时抛 [_BudgetExhausted]；整个请求超过 [timeout] 抛
/// [NetworkErrorKind.timeout]。任何一种失败都立即取消响应体的读取（dart:io 随之关闭该连接），不在后台继续读。
Future<(Uint8List, String?)> _get(
  HttpClient client,
  Uri url,
  int maxBytes,
  Duration timeout, {
  required Set<void Function()> pendingRequests,
  _Budget? budget,
  (int, int)? range,
  bool prefix = false,
}) async {
  if (range != null && range.$2 > maxBytes) {
    throw SubtitleFormatException(_tooLarge(maxBytes));
  }
  final shown = _redact(url);
  final result = Completer<(Uint8List, String?)>();
  HttpClientRequest? request;
  StreamSubscription<List<int>>? body;
  void finish(Object error) {
    if (result.isCompleted) return;
    result.completeError(error);
    body?.cancel().ignore();
    request?.abort();
  }

  NetworkException connectionError(Object e) => NetworkException(
    NetworkErrorKind.connection,
    message: e is SocketException ? 'socket error' : e.runtimeType.toString(),
    uri: shown,
  );

  void cancel() =>
      finish(NetworkException(NetworkErrorKind.cancelled, uri: shown));
  pendingRequests.add(cancel);
  final timer = Timer(
    timeout,
    () => finish(
      NetworkException(
        NetworkErrorKind.timeout,
        message: 'not loaded within ${timeout.inSeconds} s',
        uri: shown,
      ),
    ),
  );
  () async {
    try {
      final req = request = await client.getUrl(url);
      if (result.isCompleted) return req.abort();
      req.followRedirects = false;
      req.headers.set(hlsSubtitleRequestHeader, '1');
      if (range case (final o, final n)) {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$o-${o + n - 1}');
      }
      final res = await req.close();
      if (result.isCompleted) {
        res.listen(null).cancel().ignore();
        return;
      }
      final whole =
          range == null || (prefix && res.statusCode == HttpStatus.ok);
      final expected = whole ? HttpStatus.ok : HttpStatus.partialContent;
      if (res.statusCode != expected) {
        res.listen(null).cancel().ignore();
        return finish(
          NetworkException(
            NetworkErrorKind.http,
            message: 'HTTP ${res.statusCode}',
            uri: shown,
            status: res.statusCode,
          ),
        );
      }
      int? expectedLength;
      if (range != null && !whole) {
        final cr = parseContentRange(
          res.headers.value(HttpHeaders.contentRangeHeader),
        );
        final (o, n) = range;
        if (cr == null ||
            cr.$1 != o ||
            (cr.$2 != o + n - 1 &&
                !(prefix && cr.$3 == cr.$2 + 1 && cr.$2 < o + n))) {
          res.listen(null).cancel().ignore();
          return finish(
            const SubtitleFormatException(
              AppText(AppTextId.errSubtitleRangeInvalid),
            ),
          );
        }
        expectedLength = cr.$2 - o + 1;
      }
      if (res.contentLength > maxBytes) {
        res.listen(null).cancel().ignore();
        return finish(SubtitleFormatException(_tooLarge(maxBytes)));
      }
      final type = res.headers.value(HttpHeaders.contentTypeHeader);
      final out = BytesBuilder(copy: false);
      body = res.listen(
        (chunk) {
          if (result.isCompleted) return;
          try {
            budget?.charge(chunk.length);
          } on _BudgetExhausted catch (e) {
            return finish(e);
          }
          if (out.length + chunk.length > maxBytes) {
            return finish(SubtitleFormatException(_tooLarge(maxBytes)));
          }
          if (expectedLength != null &&
              out.length + chunk.length > expectedLength) {
            return finish(
              const SubtitleFormatException(
                AppText(AppTextId.errSubtitleRangeInvalid),
              ),
            );
          }
          out.add(chunk);
        },
        onError: (Object e) => finish(connectionError(e)),
        onDone: () {
          if (expectedLength != null && out.length != expectedLength) {
            return finish(
              const SubtitleFormatException(
                AppText(AppTextId.errSubtitleRangeIncomplete),
              ),
            );
          }
          if (!result.isCompleted) result.complete((out.takeBytes(), type));
        },
        cancelOnError: true,
      );
    } on Object catch (e) {
      finish(connectionError(e));
    }
  }();
  try {
    return await result.future;
  } finally {
    timer.cancel();
    pendingRequests.remove(cancel);
  }
}

AppText _trackTooLarge(int maxBytes) =>
    AppText(AppTextId.errSubtitleTrackMb, [maxBytes ~/ (1024 * 1024)]);

AppText _tooLarge(int maxBytes) => maxBytes >= 1024 * 1024
    ? AppText(AppTextId.errSubtitleSegmentMb, [maxBytes ~/ (1024 * 1024)])
    : AppText(AppTextId.errSubtitleSegmentKb, [maxBytes ~/ 1024]);
