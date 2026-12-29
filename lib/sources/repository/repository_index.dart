import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../model/common.dart';
import '../model/manifest.dart';
import 'repository_exception.dart';
import 'repository_http_client.dart';
import '../../core/text/app_text.dart';

/// 客户端支持的索引 `repoVersion`（source-spec §7）。
const supportedRepoVersions = {1};

/// 索引中的一个源条目（source-spec §7）。
final class RepositoryEntry {
  const RepositoryEntry({
    required this.id,
    required this.name,
    required this.type,
    required this.version,
    required this.apiVersion,
    required this.url,
    required this.sha256,
    this.lang,
    this.nsfw = false,
  });

  final String id;
  final String name;
  final MediaType type;
  final String version;
  final int apiVersion;

  /// 清单的绝对地址（已按 index.json 地址解析并检查）。
  final Uri url;

  /// 清单原始字节的 sha256，小写十六进制。
  final String sha256;
  final String? lang;
  final bool nsfw;

  /// 客户端是否支持该条目的 `apiVersion`；不支持时只能浏览，不能安装。
  bool get apiSupported => supportedApiVersions.contains(apiVersion);
}

/// 解析后的仓库索引。
final class RepositoryIndex {
  const RepositoryIndex({
    required this.url,
    required this.repoVersion,
    required this.name,
    required this.entries,
    required this.rawJson,
    required this.sha256,
  });

  /// 规范化后的 index.json 地址。
  final Uri url;
  final int repoVersion;
  final String name;
  final List<RepositoryEntry> entries;

  /// 索引原文（UTF-8）。
  final String rawJson;

  /// 索引原始字节的 sha256。
  final String sha256;

  RepositoryEntry? entry(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }
}

/// 规范化用户输入的仓库地址：去空白与片段、协议与主机小写、去默认端口；
/// 路径为空或以 `/` 结尾时补上 `index.json`。地址无效或不安全时抛出 [RepositoryException]。
Uri normalizeRepositoryUrl(String input, {bool allowLoopbackHttp = false}) {
  final Uri parsed;
  try {
    parsed = Uri.parse(input.trim());
  } on FormatException {
    throw RepositoryException(
      RepositoryErrorKind.invalidUrl,
      AppText(AppTextId.errRepoUrlInvalid, [input]),
    );
  }
  if (!parsed.hasScheme || parsed.host.isEmpty) {
    throw RepositoryException(
      RepositoryErrorKind.invalidUrl,
      AppText(AppTextId.errRepoUrlHttps, [input]),
    );
  }
  checkRepositoryUri(parsed, allowLoopbackHttp: allowLoopbackHttp);
  var path = parsed.path;
  if (path.isEmpty || path.endsWith('/')) {
    path = '${path.isEmpty ? '/' : path}index.json';
  }
  final scheme = parsed.scheme.toLowerCase();
  final defaultPort = scheme == 'https' ? 443 : 80;
  return Uri(
    scheme: scheme,
    host: parsed.host.toLowerCase(),
    port: parsed.hasPort && parsed.port != defaultPort ? parsed.port : null,
    path: path,
    query: parsed.hasQuery ? parsed.query : null,
  );
}

final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');

/// 解析并校验索引原始字节（source-spec §7）。任何一处不合规则整个索引无效。
RepositoryIndex parseRepositoryIndex(
  List<int> bytes,
  Uri indexUrl, {
  bool allowLoopbackHttp = false,
}) {
  Never invalid(AppText message) =>
      throw RepositoryException(RepositoryErrorKind.invalidIndex, message);

  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    invalid(const AppText(AppTextId.errIndexUtf8));
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
  } on FormatException catch (e) {
    invalid(AppText(AppTextId.errIndexJson, [AppTextFormatException.of(e)]));
  }
  if (decoded is! Map<String, dynamic>) {
    invalid(const AppText(AppTextId.errIndexObject));
  }

  final repoVersion = decoded['repoVersion'];
  if (repoVersion is! int) {
    invalid(const AppText(AppTextId.errIndexRepoVersion));
  }
  if (!supportedRepoVersions.contains(repoVersion)) {
    throw RepositoryException(
      RepositoryErrorKind.unsupportedRepoVersion,
      AppText(AppTextId.errIndexNewerApp, [repoVersion]),
    );
  }
  final name = decoded['name'];
  if (name is! String || name.trim().isEmpty) {
    invalid(const AppText(AppTextId.errIndexName));
  }
  final sources = decoded['sources'];
  if (sources is! List) invalid(const AppText(AppTextId.errIndexSources));

  final entries = <RepositoryEntry>[];
  final ids = <String>{};
  for (var i = 0; i < sources.length; i++) {
    final raw = sources[i];
    final where = AppText(AppTextId.errIndexEntry, [i + 1]);
    if (raw is! Map<String, dynamic>) {
      invalid(AppText(AppTextId.errIndexEntryObject, [where]));
    }
    String str(String key) {
      final v = raw[key];
      if (v is! String || v.isEmpty) {
        invalid(AppText(AppTextId.errIndexEntryString, [where, key]));
      }
      return v;
    }

    final id = str('id');
    if (!ids.add(id)) invalid(AppText(AppTextId.errIndexDuplicate, [id]));
    final type =
        MediaType.values.asNameMap()[str('type')] ??
        invalid(AppText(AppTextId.errIndexEntryType, [where, raw['type']]));
    final apiVersion = raw['apiVersion'];
    if (apiVersion is! int) {
      invalid(AppText(AppTextId.errIndexEntryApiVersion, [where]));
    }
    final hash = str('sha256');
    if (!_sha256Pattern.hasMatch(hash)) {
      invalid(AppText(AppTextId.errIndexEntrySha, [where]));
    }
    final Uri url;
    try {
      url = indexUrl.resolve(str('url'));
    } on FormatException {
      invalid(AppText(AppTextId.errIndexEntryUrl, [where]));
    }
    if (!isAllowedRepositoryUri(url, allowLoopbackHttp: allowLoopbackHttp)) {
      invalid(AppText(AppTextId.errIndexEntryHttps, [where, url]));
    }
    final lang = raw['lang'];
    if (lang != null && lang is! String) {
      invalid(AppText(AppTextId.errIndexEntryLang, [where]));
    }
    final nsfw = raw['nsfw'];
    if (nsfw != null && nsfw is! bool) {
      invalid(AppText(AppTextId.errIndexEntryNsfw, [where]));
    }
    entries.add(
      RepositoryEntry(
        id: id,
        name: str('name'),
        type: type,
        version: str('version'),
        apiVersion: apiVersion,
        url: url,
        sha256: hash,
        lang: lang as String?,
        nsfw: nsfw as bool? ?? false,
      ),
    );
  }
  return RepositoryIndex(
    url: indexUrl,
    repoVersion: repoVersion,
    name: name.trim(),
    entries: List.unmodifiable(entries),
    rawJson: text,
    sha256: sha256.convert(bytes).toString(),
  );
}
