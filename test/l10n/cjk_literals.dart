/// 一个含中文的字符串字面量。
typedef CjkLiteral = ({int start, int end, int line, String text});

final _escapedCjk = RegExp(r'\\u\{?[4-9][0-9a-fA-F]{3}');
final _cjk = RegExp('[\u3000-\u303f\u3400-\u9fff\uff00-\uffef]');

/// 找出 [source] 里含中文的字符串字面量；注释不算，插值里嵌套的字符串并入外层。
List<CjkLiteral> cjkLiterals(String source) {
  final found = <CjkLiteral>[];
  late int Function(int, {required bool nested}) code;

  int string(int i) {
    final quote = source[i];
    final delimiter = source.startsWith(quote * 3, i) ? quote * 3 : quote;
    final raw =
        i > 0 &&
        source[i - 1] == 'r' &&
        (i == 1 || !RegExp(r'\w').hasMatch(source[i - 2]));
    var j = i + delimiter.length;
    while (j < source.length) {
      if (source.startsWith(delimiter, j)) return j + delimiter.length;
      if (!raw && source[j] == r'\') {
        j += 2;
      } else if (!raw && source.startsWith(r'${', j)) {
        j = code(j + 2, nested: true);
      } else {
        j++;
      }
    }
    return source.length;
  }

  code = (int i, {required bool nested}) {
    var depth = 0;
    while (i < source.length) {
      if (source.startsWith('//', i)) {
        final end = source.indexOf('\n', i);
        i = end < 0 ? source.length : end;
        continue;
      }
      if (source.startsWith('/*', i)) {
        final end = source.indexOf('*/', i + 2);
        i = end < 0 ? source.length : end + 2;
        continue;
      }
      final char = source[i];
      if (char == "'" || char == '"') {
        final end = string(i);
        final text = source.substring(i, end);
        if (!nested && (_cjk.hasMatch(text) || _escapedCjk.hasMatch(text))) {
          found.add((
            start: i,
            end: end,
            line: '\n'.allMatches(source.substring(0, i)).length + 1,
            text: text,
          ));
        }
        i = end;
        continue;
      }
      if (nested) {
        if (char == '{') depth++;
        if (char == '}' && depth-- == 0) return i + 1;
      }
      i++;
    }
    return i;
  };
  code(0, nested: false);
  return found;
}
