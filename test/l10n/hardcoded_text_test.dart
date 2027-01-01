import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'cjk_literals.dart';

/// 中文只出现在日志与不会显示给用户的内部错误里的文件。
/// 界面会显示的说明改用 `AppText` 或 `AppLocalizations`，不要把界面文件加进来。
const _logOnly = {
  'lib/core/engine/declarative/declarative_engine.dart',
  'lib/core/engine/expression/expression_engine.dart',
  'lib/core/engine/expression/js_evaluator.dart',
  'lib/core/engine/script/isolate_script_runtime.dart',
  'lib/core/engine/script/sandbox_hardening.dart',
  'lib/core/network/media/hls_download_plan.dart',
  'lib/core/network/media/hls_playlist.dart',
  'lib/core/network/media/media_proxy.dart',
  // 下载失败只存错误码，界面按错误码说明；这里的文字进日志。
  'lib/shared/download/download_library.dart',
  'lib/shared/download/download_manager.dart',
  'lib/shared/download/download_store.dart',
  'lib/shared/download/novel_chapter_codec.dart',
  'lib/shared/download/unit_manifest.dart',
  'lib/shared/download/video_downloader.dart',
  'lib/shared/download/video_manifest.dart',
  'lib/shared/webview/inappwebview_cookie_store.dart',
  'lib/shared/webview/login_storage_capture.dart',
  'lib/shared/webview/origin_cleanup.dart',
  'lib/shared/webview/pending_origins.dart',
  'lib/sources/declarative/declarative_source.dart',
  'lib/sources/model/app/app_data.dart',
  'lib/sources/model/app/app_links.dart',
  'lib/sources/model/app/app_normalization.dart',
};

/// 其余文件里有意保留的中文，写明原文。
const _allowed = {
  // 语言名用它自己的文字写。
  'lib/shared/appearance/appearance_preferences.dart': {'简体中文', '繁體中文'},
  // 会存进数据库或偏好、用来匹配的名称，显示时再换成当前语言。
  'lib/shared/export/export_models.dart': {'默认'},
  'lib/shared/sync/sync_store.dart': {'WebDAV 同步'},
  'lib/shared/video/video_streams.dart': {r'流 ${index + 1}', r'^流 (\d+)$'},
  'lib/features/video/player/video_subtitles.dart': {
    r'字幕 ${index + 1}',
    r'内嵌字幕 ${index + 1}',
    r'^(内嵌)?字幕 (\d+)( \d+)?$',
  },
  // 正文排版：缩进、注音的括号、匹配全角空格。
  'lib/features/novel/reader/novel_layout.dart': {'　　'},
  'lib/shared/export/txt_writer.dart': {'　　'},
  'lib/shared/export/epub_writer.dart': {
    r'（${_styled(s)}）',
    r'<rp>（</rp><rt>$rt</rt><rp>）</rp>',
  },
  'lib/shared/novel/novel_document.dart': {
    '^[\\s\u3000\u00a0\ufeff]+|[\\s\u3000\u00a0\ufeff]+\$',
    '^[\\s\u3000\u00a0\ufeff]+',
    '[\\s\u3000\u00a0\ufeff]+\$',
  },
  // 识别中文字符的范围，不是界面文字。
  'lib/shared/ui/bold_text.dart': {
    r'[\u3000-\u303f\u3400-\u9fff\uff00-\uffef]+',
  },
  // 量行高用的字。
  'lib/features/novel/reader/novel_reader_page.dart': {'章'},
  // 程序错误与日志。
  'lib/core/subtitle/hls_subtitle_loader.dart': {'不是本地媒体代理的地址'},
  'lib/shared/export/novel_export_job.dart': {'导出任务只能运行一次'},
  'lib/shared/ui/adaptive/app_surfaces.dart': {'Windows 的提示没有操作按钮'},
  'lib/shared/webview/inappwebview_page.dart': {
    '[webview] 页面销毁时未能清理网页存储，下次打开时补清',
    '[webview] 无法记录待清理的网页存储 origin',
  },
  'lib/sources/runtime/source_runtime.dart': {'SourceRuntime 已释放'},
  'lib/sources/source_call.dart': {'源调用超时'},
  // 宿主 API 返回给脚本的说明；未被脚本处理时由 script_source 换成 AppText。
  'lib/sources/script/script_host.dart': {'登录令牌的键未在清单中声明。'},
};

/// 去掉两端的引号。
String _body(String literal) => literal.substring(1, literal.length - 1);

void main() {
  test('界面文字都在 ARB 里，代码中没有写死的中文', () {
    final found = <String>[];
    final used = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      final path = file.path.replaceAll(r'\', '/');
      if (file is! File ||
          !path.endsWith('.dart') ||
          path.startsWith('lib/l10n/generated/') ||
          path.endsWith('.g.dart') ||
          path.endsWith('.freezed.dart')) {
        continue;
      }
      for (final literal in cjkLiterals(file.readAsStringSync())) {
        used.add(path);
        if (_logOnly.contains(path)) continue;
        if (_allowed[path]?.contains(_body(literal.text)) ?? false) continue;
        found.add('$path:${literal.line} ${literal.text}');
      }
    }
    expect(found, isEmpty, reason: '改用 context.l10n 或 AppText');
    expect({..._logOnly, ..._allowed.keys}.difference(used), isEmpty);
  });

  test('能找出各种写法的中文', () {
    List<String> texts(String source) => [
      for (final literal in cjkLiterals(source)) literal.text,
    ];
    expect(texts("// '注释'\nfinal a = 'x';"), isEmpty);
    expect(texts("Text('收藏')"), hasLength(1));
    expect(texts(r"Text('a ${ok ? '是' : 'b'} c')"), hasLength(1));
    expect(texts(r"Text('\u6536\u85cf')"), hasLength(1));
    expect(texts('Text("""\n收藏\n""")'), hasLength(1));
  });
}
