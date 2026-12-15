import 'dart:convert';

import '../../sources/runtime/runtime_support.dart';

/// 直接编入测试程序，设备上无需访问仓库文件或网络。
String screenshotSource(String id, {bool fluent = false}) {
  final manifest =
      jsonDecode(fakeManifestJson(id, name: '示例漫画')) as Map<String, dynamic>;
  manifest['app'] = {
    'version': 1,
    'tabs': [
      {'page': 'home', 'title': '首页', 'icon': 'home'},
      if (fluent) {'page': 'categories', 'title': '分类', 'icon': 'category'},
    ],
    'pages': {
      'home': {
        'sections': [
          if (fluent)
            {
              'type': 'banner',
              'data': {
                'request': {'url': '/banners'},
                'list': 'css:li',
                'fields': {'image': 'css:img@src', 'title': 'css:h2@text'},
              },
            },
          {
            'type': fluent ? 'row' : 'list',
            'title': fluent ? '本周热门' : '本周推荐',
            'data': {
              'request': {'url': '/weekly'},
              'list': 'css:li',
              'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
            },
          },
          if (fluent)
            {
              'type': 'ranking',
              'title': '人气排行',
              'data': {
                'request': {'url': '/ranking'},
                'list': 'css:li',
                'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
              },
            },
        ],
      },
      if (fluent)
        'categories': {
          'type': 'feed',
          'layout': 'grid',
          'filters': [
            {
              'key': 'theme',
              'name': '题材',
              'options': [
                {'name': '全部', 'value': ''},
                {'name': '奇幻', 'value': 'fantasy'},
                {'name': '冒险', 'value': 'adventure'},
              ],
            },
          ],
          'data': {
            'request': {'url': '/category?theme={{filter.theme}}'},
            'list': 'css:li',
            'fields': {'id': 'css:a@href', 'title': 'css:a@text'},
          },
        },
    },
  };
  return jsonEncode(manifest);
}
