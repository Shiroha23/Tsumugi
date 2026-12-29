import '../../l10n/l10n.dart';

String _two(int v) => v.toString().padLeft(2, '0');

/// 本地时间的「今天 21:40」「昨天 09:16」；更早的给出日期与时间。
String friendlyTime(DateTime time, AppLocalizations l10n) {
  final t = time.toLocal();
  final now = DateTime.now();
  final clock = '${_two(t.hour)}:${_two(t.minute)}';
  final day = DateTime(t.year, t.month, t.day);
  if (day == DateTime(now.year, now.month, now.day)) return l10n.todayAt(clock);
  if (day == DateTime(now.year, now.month, now.day - 1)) {
    return l10n.yesterdayAt(clock);
  }
  return '${t.year}-${_two(t.month)}-${_two(t.day)} $clock';
}
