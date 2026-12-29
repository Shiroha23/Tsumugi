import 'dart:math' show max;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/video/subtitle_providers.dart';
import '../../../sources/model/content.dart';
import 'video_playback.dart';
import '../../../l10n/l10n.dart';

/// 播放页的字幕选择（architecture §5.2「字幕」、§6.4.7）。
sealed class SubtitleChoice {
  const SubtitleChoice();
}

class SubtitleChoiceOff extends SubtitleChoice {
  const SubtitleChoiceOff();

  @override
  bool operator ==(Object other) => other is SubtitleChoiceOff;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'SubtitleChoiceOff()';
}

/// `content.subtitles[index]`。
class SubtitleChoiceExternal extends SubtitleChoice {
  const SubtitleChoiceExternal(this.index);

  final int index;

  @override
  bool operator ==(Object other) =>
      other is SubtitleChoiceExternal && other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => 'SubtitleChoiceExternal($index)';
}

/// HLS 流自带的字幕轨：按标签匹配（换清晰度后轨道编号会变）。
class SubtitleChoiceEmbedded extends SubtitleChoice {
  const SubtitleChoiceEmbedded(this.label);

  final String label;

  @override
  bool operator ==(Object other) =>
      other is SubtitleChoiceEmbedded && other.label == label;

  @override
  int get hashCode => label.hashCode;

  @override
  String toString() => 'SubtitleChoiceEmbedded($label)';
}

/// 播放器报告的一条内嵌字幕轨（media_kit `SubtitleTrack` 的子集）。
@immutable
class EmbeddedSubtitle {
  const EmbeddedSubtitle(this.id, {this.title, this.language});

  final String id;
  final String? title;
  final String? language;

  @override
  bool operator ==(Object other) =>
      other is EmbeddedSubtitle &&
      other.id == id &&
      other.title == title &&
      other.language == language;

  @override
  int get hashCode => Object.hash(id, title, language);
}

String? _nonEmpty(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

final _unnamedSubtitle = RegExp(r'^(内嵌)?字幕 (\d+)( \d+)?$');

/// 字幕标签在界面上的文字。标签会记进偏好并用来匹配，不随语言变化。
String subtitleText(AppLocalizations l10n, String label) {
  final match = _unnamedSubtitle.firstMatch(label);
  if (match == null) return label;
  final number = match[2]!;
  return (match[1] == null
          ? l10n.subtitleNumber(number)
          : l10n.embeddedSubtitleNumber(number)) +
      (match[3] ?? '');
}

/// 外挂字幕的标签：`lang`，缺省为“字幕 n”。
String externalSubtitleLabel(List<SubtitleRef> subtitles, int index) =>
    _nonEmpty(subtitles[index].lang) ?? '字幕 ${index + 1}';

String _embeddedBaseLabel(List<EmbeddedSubtitle> tracks, int index) =>
    _nonEmpty(tracks[index].title) ??
    _nonEmpty(tracks[index].language) ??
    '内嵌字幕 ${index + 1}';

/// 内嵌字幕轨的标签：名称 → 语言 → “内嵌字幕 n”。与前面的轨道同名时附上序号（“zh 2”），
/// 以便区分、分别选择（FFmpeg 只报告语言，同语言的多条轨道很常见）。
String embeddedSubtitleLabel(List<EmbeddedSubtitle> tracks, int index) {
  final base = _embeddedBaseLabel(tracks, index);
  var n = 1;
  for (var i = 0; i < index; i++) {
    if (_sameLabel(_embeddedBaseLabel(tracks, i), base)) n++;
  }
  return n == 1 ? base : '$base $n';
}

bool _sameLabel(String? a, String b) =>
    a != null && a.trim().toLowerCase() == b.trim().toLowerCase();

/// [tracks] 中与 [label] 相符的轨道下标：先按标签（含序号），再按名称或语言（不区分大小写），没有时为 -1。
int matchEmbeddedSubtitle(List<EmbeddedSubtitle> tracks, String label) {
  for (var i = 0; i < tracks.length; i++) {
    if (_sameLabel(embeddedSubtitleLabel(tracks, i), label)) return i;
  }
  for (var i = 0; i < tracks.length; i++) {
    final t = tracks[i];
    if (_sameLabel(embeddedSubtitleLabel(tracks, i), label) ||
        _sameLabel(t.title, label) ||
        _sameLabel(t.language, label)) {
      return i;
    }
  }
  return -1;
}

/// 按记住的选择 [preference] 选字幕：关闭 → 关闭；标签 → 标签相同的外挂字幕 → 相符的内嵌轨；
/// 没有记录或找不到时选第一条可用的外挂字幕（跳过 [failed] 中加载失败的），没有则关闭。
///
/// 记住的标签没有对应的外挂字幕、而轨道列表尚未确定（[embeddedKnown] 为 false）时先关闭，
/// 等轨道列表确定后再决定：它可能是内嵌轨，不应先去取一条外挂字幕。
SubtitleChoice pickSubtitle({
  required SubtitlePreference? preference,
  required List<SubtitleRef> external,
  required List<EmbeddedSubtitle> embedded,
  bool embeddedKnown = true,
  Set<int> failed = const {},
}) {
  switch (preference) {
    case SubtitleOff():
      return const SubtitleChoiceOff();
    case SubtitleLabel(:final label):
      for (var i = 0; i < external.length; i++) {
        if (!failed.contains(i) &&
            _sameLabel(externalSubtitleLabel(external, i), label)) {
          return SubtitleChoiceExternal(i);
        }
      }
      final i = matchEmbeddedSubtitle(embedded, label);
      if (i >= 0) {
        return SubtitleChoiceEmbedded(embeddedSubtitleLabel(embedded, i));
      }
      if (!embeddedKnown) return const SubtitleChoiceOff();
    case null:
  }
  for (var i = 0; i < external.length; i++) {
    if (!failed.contains(i)) return SubtitleChoiceExternal(i);
  }
  return const SubtitleChoiceOff();
}

/// 用户选择 [choice] 时应记住的偏好。
SubtitlePreference subtitlePreferenceFor(
  SubtitleChoice choice,
  List<SubtitleRef> external,
) => switch (choice) {
  SubtitleChoiceOff() => const SubtitleOff(),
  SubtitleChoiceExternal(:final index) => SubtitleLabel(
    externalSubtitleLabel(external, index),
  ),
  SubtitleChoiceEmbedded(:final label) => SubtitleLabel(label),
};

/// 当前应显示的字幕：外挂字幕按播放位置取，内嵌轨取播放器报告的文字（media_kit 的 `sub-text`）。
class VideoSubtitleController extends ValueNotifier<List<SubtitleCue>> {
  VideoSubtitleController({
    required this.playback,
    required Stream<List<String>> embeddedText,
  }) : super(const []) {
    playback.addListener(_update);
    _subscription = embeddedText.listen((t) {
      _embedded = t.isEmpty ? '' : t.first;
      _update();
    });
  }

  final ValueListenable<VideoPlaybackState> playback;
  late final StreamSubscription<List<String>> _subscription;
  SubtitleDocument? _document;
  bool _showEmbedded = false;
  String _embedded = '';
  String? _notice;
  Timer? _noticeTimer;

  /// iOS：字幕加载失败的原因写在字幕的位置（ios.md §4.6），5 s 后消失，
  /// 改选字幕时立即消失。
  void showNotice(String text) {
    _noticeTimer?.cancel();
    _notice = text;
    _noticeTimer = Timer(const Duration(seconds: 5), () {
      _notice = null;
      _update();
    });
    _update();
  }

  void _clearNotice() {
    _noticeTimer?.cancel();
    _notice = null;
  }

  /// 显示外挂字幕 [document]。
  void showDocument(SubtitleDocument document) {
    _clearNotice();
    _document = document;
    _showEmbedded = false;
    _update();
  }

  /// 显示内嵌轨的文字。
  void showEmbedded() {
    _clearNotice();
    _document = null;
    _showEmbedded = true;
    _update();
  }

  /// 不显示（关闭，或外挂字幕加载中）。
  void hide() {
    _clearNotice();
    _document = null;
    _showEmbedded = false;
    _update();
  }

  void _update() {
    final text = _showEmbedded ? _embedded.trim() : '';
    final next = _notice != null
        ? [SubtitleCue(Duration.zero, Duration.zero, _notice!)]
        : _showEmbedded
        ? [if (text.isNotEmpty) SubtitleCue(Duration.zero, Duration.zero, text)]
        : _document?.cuesAt(playback.value.position) ?? const <SubtitleCue>[];
    if (!listEquals(value, next)) value = List.unmodifiable(next);
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    playback.removeListener(_update);
    _subscription.cancel().ignore();
    super.dispose();
  }
}

/// 画面顶部、中部与底部的字幕（白字黑边），不拦截手势。字号随画面高度变化。
class VideoSubtitleOverlay extends StatelessWidget {
  const VideoSubtitleOverlay({
    super.key,
    required this.cues,
    this.minBottom = 0,
    this.compact = false,
  });

  final ValueListenable<List<SubtitleCue>> cues;

  /// 底部字幕至少离画面下边这么多，免得压到控件。
  final double minBottom;

  /// 画中画小窗：没有顶栏与底栏要让，四周只留 8。
  final bool compact;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final size = (height * 0.055).clamp(14.0, 36.0).toDouble();
        return ValueListenableBuilder<List<SubtitleCue>>(
          valueListenable: cues,
          builder: (context, value, _) {
            if (value.isEmpty) return const SizedBox.shrink();
            final style = TextStyle(
              fontSize: size,
              height: 1.25,
              fontWeight: FontWeight.w500,
            );
            final groups = <SubtitlePosition, List<SubtitleCue>>{};
            for (final cue in value) {
              (groups[cue.position] ??= []).add(cue);
            }
            final barSpace = compact ? 8.0 : height * 0.06 + 40;
            return Stack(
              children: [
                for (final position in SubtitlePosition.values)
                  if (groups[position] case final group?)
                    _buildGroup(
                      position,
                      group,
                      style,
                      size,
                      barSpace,
                      MediaQuery.paddingOf(context).top,
                    ),
              ],
            );
          },
        );
      },
    ),
  );

  Widget _buildGroup(
    SubtitlePosition position,
    List<SubtitleCue> group,
    TextStyle style,
    double size,
    double barSpace,
    double topInset,
  ) {
    final (alignment, key) = switch (position) {
      SubtitlePosition.bottom => (
        Alignment.bottomCenter,
        'video-subtitle-text',
      ),
      SubtitlePosition.middle => (
        Alignment.center,
        'video-subtitle-middle-text',
      ),
      SubtitlePosition.top => (Alignment.topCenter, 'video-subtitle-top-text'),
    };
    final spans = <TextSpan>[
      for (final (i, cue) in group.indexed) ...[
        if (i > 0) const TextSpan(text: '\n'),
        for (final span in cue.spans)
          TextSpan(
            text: span.text,
            style: TextStyle(
              fontWeight: span.bold ? FontWeight.bold : null,
              fontStyle: span.italic ? FontStyle.italic : null,
              decoration: span.underline ? TextDecoration.underline : null,
            ),
          ),
      ],
    ];
    return Align(
      alignment: alignment,
      child: Padding(
        // 留出控件顶栏与底栏的高度。
        padding: EdgeInsets.fromLTRB(
          compact ? 8 : 24,
          position == SubtitlePosition.top ? barSpace + topInset : 0,
          compact ? 8 : 24,
          position == SubtitlePosition.bottom ? max(barSpace, minBottom) : 0,
        ),
        child: Stack(
          children: [
            Text.rich(
              TextSpan(children: spans),
              textAlign: TextAlign.center,
              style: style.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size / 7
                  ..strokeJoin = StrokeJoin.round
                  ..color = Colors.black,
                // 下划线在描边层画成黑色粗线，填充层再画白线，与文字的描边一致。
                decorationColor: Colors.black,
                decorationThickness: 3,
              ),
            ),
            Text.rich(
              TextSpan(children: spans),
              key: ValueKey(key),
              textAlign: TextAlign.center,
              style: style.copyWith(
                color: Colors.white,
                decorationColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
