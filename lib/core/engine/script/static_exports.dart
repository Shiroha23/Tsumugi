/// 从脚本源码中静态找出导出名（source-spec §4.1「能力检测」）。
Set<String> staticScriptExports(String source) {
  final cached = _cache.remove(source);
  if (cached != null) {
    _cache[source] = cached;
    return cached;
  }

  final exports = <String>{};
  final scanner = _CommentScanner(source);
  _collectExports(scanner.stripComments(), scanner.literals, exports);
  // 兜底：扫描器误读正则或模板字面量时可能吞掉后面的代码。原始源码中位于行首的
  // 导出声明一律计入，保证常规写法不漏；代价是块注释或模板字面量里行首的导出写法会误报。
  _collectExports(source, scanner.literals, exports, lineStartOnly: true);

  if (_cache.length == 32) _cache.remove(_cache.keys.first);
  return _cache[source] = Set<String>.unmodifiable(exports);
}

void _collectExports(
  String code,
  Map<int, int> literals,
  Set<String> exports, {
  bool lineStartOnly = false,
}) {
  for (final declaration in _exportDeclaration.allMatches(code)) {
    if (lineStartOnly && !_atLineStart(code, declaration.start)) continue;
    final function = declaration[1];
    if (function != null) {
      exports.add(function);
    } else if (declaration[2] != null) {
      var start = declaration.end;
      while (true) {
        final binding = _binding.matchAsPrefix(code, start);
        if (binding != null) exports.add(binding[1]!);
        final end = _nextSeparator(code, literals, start, binding: true);
        if (!code.startsWith(',', end)) break;
        start = end + 1;
      }
    } else {
      var start = declaration.end;
      while (true) {
        final end = _nextSeparator(code, literals, start);
        final name = _exportEntry.firstMatch(code.substring(start, end))?[1];
        if (name != null && name != 'default') exports.add(name);
        if (!code.startsWith(',', end)) break;
        start = end + 1;
      }
    }
  }
}

/// [index] 之前同一行只有空格或制表符。
bool _atLineStart(String code, int index) {
  for (var i = index - 1; i >= 0; i--) {
    final char = code.codeUnitAt(i);
    if (_isLineBreak(char)) return true;
    if (char != 0x20 && char != 0x09) return false;
  }
  return true;
}

final _cache = <String, Set<String>>{};
const _identifier = r'[A-Za-z_$][\w$]*';
final _exportDeclaration = RegExp(
  r'(?<![\w$])export(?:\s+(?:async\s+)?function(?:\s*\*\s*|\s+)('
  '$_identifier)'
  r'|\s+(const|let|var)(?![\w$])|\s*\{)',
);
final _binding = RegExp(
  r'\s*('
  '$_identifier'
  r')(?=\s*(?:[=,;}]|$)|[^\S\r\n\u2028\u2029]*[\r\n\u2028\u2029])',
);
const _quotedName = r'''(?:"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*')''';
final _exportEntry = RegExp(
  r'^\s*(?:(?:'
  '$_identifier'
  r'\s+|'
  '$_quotedName'
  r'\s*)as\s+)?('
  '$_identifier'
  r')\s*$',
);
final _nextDeclaration = RegExp(
  r'\s*(?:(?:const|let|var)\s+[A-Za-z_$\[{]|export\s+(?:async|function|const|let|var|default|class)\s)',
);

/// 找到当前绑定或导出项之后的分隔符。各条 export 独立匹配，
/// 即使初始化表达式的扫描有歧义，也不影响后续导出声明。
int _nextSeparator(
  String code,
  Map<int, int> literals,
  int start, {
  bool binding = false,
}) {
  var depth = 0;
  for (var i = start; i < code.length; i++) {
    final literalEnd = literals[i];
    if (literalEnd != null) {
      i = literalEnd - 1;
      continue;
    }
    final char = code.codeUnitAt(i);
    switch (char) {
      case 0x28: // (
      case 0x5b: // [
      case 0x7b: // {
        depth++;
      case 0x29: // )
      case 0x5d: // ]
      case 0x7d: // }
        if (depth == 0) return i;
        depth--;
      case 0x2c: // ,
      case 0x3b: // ;
        if (depth == 0) return i;
      default:
        if (binding &&
            depth == 0 &&
            _isLineBreak(char) &&
            _nextDeclaration.matchAsPrefix(code, i + 1) != null) {
          return i;
        }
    }
  }
  return code.length;
}

bool _isLineBreak(int char) =>
    char == 0x0a || char == 0x0d || char == 0x2028 || char == 0x2029;

class _CommentScanner {
  _CommentScanner(this.source);

  final String source;
  final literals = <int, int>{};
  final _code = StringBuffer();
  var _copied = 0;
  var _index = 0;

  String stripComments() {
    _scanCode();
    return (_code..write(source.substring(_copied))).toString();
  }

  void _scanCode({bool interpolation = false}) {
    final controlParens = <bool>[];
    var braces = 0;
    var previous = -1;
    var afterControl = false;
    var lineBreak = false;
    while (_index < source.length) {
      final start = _index++;
      final char = source.codeUnitAt(start);
      switch (char) {
        case 0x27: // '
        case 0x22: // "
        case 0x60: // 反引号
          _scanString(char);
          literals[start] = _index;
        case 0x2f: // /
          if (source.startsWith('//', start)) {
            _index++;
            while (_index < source.length &&
                !_isLineBreak(source.codeUnitAt(_index))) {
              _index++;
            }
            _eraseComment(start);
            continue;
          }
          if (source.startsWith('/*', start)) {
            final close = source.indexOf('*/', start + 2);
            // 找不到结尾时保留这段文本，继续寻找后面的声明。
            if (close != -1) {
              _index = close + 2;
              lineBreak = _eraseComment(start) || lineBreak;
              continue;
            }
          }
          final left = previous < 0 ? 0 : source.codeUnitAt(previous);
          final canStartRegex = afterControl || _canStartRegex(previous);
          final end = _regexEnd(
            start,
            ambiguous: !canStartRegex,
            onlyProtectClass: !canStartRegex && !lineBreak && left != 0x7d,
          );
          if (end != null) {
            _index = end;
            // 有歧义时保留其中可能出现的绑定分隔符。
            if (canStartRegex) literals[start] = end;
          }
        case 0x28: // (
          controlParens.add(_controlHeads.contains(_wordBefore(previous)));
        case 0x29: // )
          afterControl = controlParens.isNotEmpty && controlParens.removeLast();
        case 0x7b: // {
          braces++;
        case 0x7d: // }
          if (interpolation && braces == 0) return;
          braces--;
      }
      if (_isLineBreak(char)) {
        lineBreak = true;
      } else if (char > 0x20) {
        previous = _index - 1;
        lineBreak = false;
        if (char != 0x29) afterControl = false;
      }
    }
  }

  void _scanString(int quote) {
    while (_index < source.length) {
      final char = source.codeUnitAt(_index);
      if (char == quote) {
        _index++;
        return;
      }
      // 普通字符串只有显式续行才能跨行。遇到歧义时从下一行恢复。
      if (quote != 0x60 && _isLineBreak(char)) return;
      _index++;
      if (char == 0x5c && _index < source.length) {
        if (source.startsWith('\r\n', _index)) _index++;
        _index++;
      } else if (quote == 0x60 &&
          char == 0x24 &&
          source.startsWith('{', _index)) {
        _index++;
        _scanCode(interpolation: true);
      }
    }
  }

  bool _canStartRegex(int previous) {
    if (previous < 0) return true;
    final left = source[previous];
    if (!_divisionLeft.contains(left)) return true;
    return _regexPrefixWords.contains(_wordBefore(previous));
  }

  String _wordBefore(int previous) {
    var start = previous;
    while (start >= 0 && _wordChars.contains(source[start])) {
      start--;
    }
    return source.substring(start + 1, previous + 1);
  }

  /// 尽量跳过正则中的引号和注释标记，源码仍保留给导出匹配。
  int? _regexEnd(
    int start, {
    required bool ambiguous,
    required bool onlyProtectClass,
  }) {
    var inClass = false;
    var classSlash = false;
    var protectsComment = false;
    var last = start;
    for (var i = start + 1; i < source.length; i++) {
      final char = source.codeUnitAt(i);
      if (_isLineBreak(char)) return null;
      if (char == 0x5c) {
        if (++i == source.length || _isLineBreak(source.codeUnitAt(i))) {
          return null;
        }
        protectsComment = true;
      } else if (char == 0x5b) {
        inClass = true;
      } else if (char == 0x5d) {
        inClass = false;
      } else if (char == 0x2f && !inClass) {
        // 看起来是除法时，仅保护可能被误当成注释的字符组。
        if (onlyProtectClass && !classSlash) return null;
        // 如果起点其实是除法，后面的斜杠可能是注释或正则的起点。
        if (ambiguous &&
            !protectsComment &&
            (source.startsWith('//', i) ||
                source.startsWith('/*', i) ||
                '=+-*!?:,;([{&|<>'.contains(source[last]))) {
          return null;
        }
        return i + 1;
      } else if (char == 0x2f || char == 0x27 || char == 0x22 || char == 0x60) {
        protectsComment = true;
        classSlash = classSlash || (inClass && char == 0x2f);
      }
      if (char > 0x20) last = i;
    }
    return null;
  }

  bool _eraseComment(int start) {
    _code.write(source.substring(_copied, start));
    var lineBreak = false;
    for (var i = start; i < _index; i++) {
      final char = source.codeUnitAt(i);
      final isLineBreak = _isLineBreak(char);
      _code.writeCharCode(isLineBreak ? char : 0x20);
      lineBreak = lineBreak || isLineBreak;
    }
    _copied = _index;
    return lineBreak;
  }
}

const _wordChars =
    r'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_$';
const _divisionLeft = '$_wordChars)]}\'"\x60';
const _controlHeads = {'for', 'if', 'while', 'with'};
const _regexPrefixWords = {
  'await',
  'break',
  'case',
  'continue',
  'debugger',
  'delete',
  'do',
  'else',
  'in',
  'instanceof',
  'of',
  'return',
  'throw',
  'typeof',
  'void',
  'yield',
};
