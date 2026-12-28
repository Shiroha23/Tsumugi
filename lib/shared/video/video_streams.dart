import '../../sources/model/content.dart';
import '../../l10n/l10n.dart';

/// 可以播放的流（清晰度）：跳过 DASH（暂不支持，architecture §6.4.3）。
List<StreamRef> playableStreams(VideoContent content) => [
  for (final s in content.streams)
    if (s.type != StreamType.dash) s,
];

/// 清晰度的名称：`quality`，缺省为“流 n”（从 1 开始）。会存进下载记录并用来匹配，
/// 不随语言变化；显示时用 [streamText]。
String streamLabel(List<StreamRef> streams, int index) {
  final q = streams[index].quality?.trim();
  return q == null || q.isEmpty ? '流 ${index + 1}' : q;
}

final _unnamedStream = RegExp(r'^流 (\d+)$');

/// [streamLabel] 在界面上的文字。
String streamText(AppLocalizations l10n, String label) =>
    switch (_unnamedStream.firstMatch(label)?.group(1)) {
      null => label,
      final number => l10n.streamNumber(number),
    };

/// 换集后选用的流：与 [preferredLabel] 同名的，否则第一个。[streams] 为空时返回 -1。
int pickStream(List<StreamRef> streams, String? preferredLabel) {
  if (streams.isEmpty) return -1;
  if (preferredLabel != null) {
    for (var i = 0; i < streams.length; i++) {
      if (streamLabel(streams, i) == preferredLabel) return i;
    }
  }
  return 0;
}
