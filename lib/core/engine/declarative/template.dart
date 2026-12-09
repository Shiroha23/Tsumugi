/// 模板变量替换（source-spec §3.2）。
library;

// source-spec §3.2：login. 后的键额外接受 loginStorageKeys 字符集中的 `:`、`@`、`/`，
// 其他变量名沿用 [\w.-]+。这里不限制长度：未声明的键（含空键、超长键）
// 与其他未定义变量一样代入空字符串。
final _placeholder = RegExp(r'\{\{\s*(login\.[\w.:@/-]*|[\w.-]+)\s*\}\}');
final _appTemplateKey = RegExp(r'^[A-Za-z0-9_]{1,32}$');

bool isAppTemplateKey(String key) =>
    _appTemplateKey.firstMatch(key)?.end == key.length;

/// 仅完整的单个页面参数模板可以作为原样 URL。
String? wholeUrlParam(String template) {
  final match = _placeholder.matchAsPrefix(template);
  if (match == null || match.end != template.length) return null;
  final name = match.group(1)!;
  if (!name.startsWith('param.')) return null;
  final key = name.substring('param.'.length);
  return isAppTemplateKey(key) ? key : null;
}

/// 把 [template] 中的 `{{name}}` 替换为 [vars] 中的值。
///
/// 值按原样插入，调用方负责编码（例如 `keyword` 在放入 [vars] 前已 URL 编码）。
/// 未定义的变量替换为空字符串，并通过 [onMissing] 报告。
String renderTemplate(
  String template,
  Map<String, String> vars, {
  void Function(String name)? onMissing,
  void Function(String name)? onSubstituted,
}) => template.replaceAllMapped(_placeholder, (m) {
  final name = m.group(1)!;
  final value = vars[name];
  if (value == null) {
    onMissing?.call(name);
  } else {
    onSubstituted?.call(name);
  }
  return value ?? '';
});

/// 把 [ref] 解析为相对 [base] 的绝对地址；无法解析时返回 `null`。
Uri? resolveUrl(Uri base, String ref) {
  final trimmed = ref.trim();
  if (trimmed.isEmpty) return null;
  try {
    return base.resolve(trimmed);
  } on FormatException {
    return null;
  }
}
