import 'dart:convert';

import '../../sources/runtime/runtime_support.dart';

/// 直接编入测试程序，设备上无需访问仓库文件或网络。
String screenshotSource(String id) {
  final manifest =
      jsonDecode(fakeManifestJson(id, name: '示例漫画')) as Map<String, dynamic>;
  manifest['app'] = {
    'version': 1,
    'tabs': [
      {'page': 'home', 'title': '首页', 'icon': 'home'},
    ],
    'pages': {
      'home': {
        'sections': [
          {
            'type': 'list',
            'title': '本周推荐',
            'data': {
              'request': {'url': '/weekly'},
              'list': 'css:li',
              'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
            },
          },
        ],
      },
    },
  };
  return jsonEncode(manifest);
}
