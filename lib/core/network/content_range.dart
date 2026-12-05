final _contentRange = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$');

/// 解析 206 的字节区间。总长度为字面量 `*` 时，第三项为 null。
(int, int, int?)? parseContentRange(String? value) {
  final match = _contentRange.firstMatch(value?.trim() ?? '');
  if (match == null) return null;
  final start = int.tryParse(match[1]!);
  final end = int.tryParse(match[2]!);
  final totalText = match[3]!;
  final total = totalText == '*' ? null : int.tryParse(totalText);
  const maxTotal = 9007199254740992; // 2^53
  if (start == null ||
      end == null ||
      end < start ||
      (totalText != '*' &&
          (total == null || total <= end || total > maxTotal))) {
    return null;
  }
  return (start, end, total);
}
