// 真机试用页：uikit_tab_bar 的系统标签栏与搜索变形动画（#169 第 5 步）。
// 只在 ios-native-controls-trial 分支上，不合并。
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
// 包的非原生回退用框架自带的 Cupertino，要另外给它本地化。
import 'package:flutter/cupertino.dart'
    as framework
    show DefaultCupertinoLocalizations;
import 'package:uikit_tab_bar/uikit_tab_bar.dart';

void main() => runApp(const SearchTrialApp());

class SearchTrialApp extends StatefulWidget {
  const SearchTrialApp({super.key});

  @override
  State<SearchTrialApp> createState() => _SearchTrialAppState();
}

class _SearchTrialAppState extends State<SearchTrialApp> {
  static const _tabs = {'library': '收藏', 'sources': '源', 'me': '我的'};
  static const _titles = ['星之栖处', '星空列车', '星海拾光', '北方的灯塔', '第七个夏天', '白昼航线'];

  var _tab = 'library';
  var _lastTab = 'library';
  var _query = '';
  var _dark = false;
  var _shrink = false;
  var _autoFocus = true;
  final _events = <String>[];
  final _bar = UIKitTabBarController();

  @override
  void initState() {
    super.initState();
    if (Platform.environment['SEARCH_DEMO'] == '1') _demo();
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  /// 模拟器录屏用：自己开关搜索两次。
  Future<void> _demo() async {
    await Future<void>.delayed(const Duration(seconds: 5));
    for (var i = 0; i < 2; i++) {
      await _bar.activateSearch();
      await Future<void>.delayed(const Duration(seconds: 3));
      await _bar.setSearchText('星空');
      await Future<void>.delayed(const Duration(seconds: 2));
      await _bar.dismissSearch();
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  void _log(String event) => setState(() {
    _events.add(event);
    if (_events.length > 4) _events.removeAt(0);
  });

  @override
  Widget build(BuildContext context) => CupertinoApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: const [
      framework.DefaultCupertinoLocalizations.delegate,
    ],
    theme: CupertinoThemeData(
      brightness: _dark ? Brightness.dark : Brightness.light,
    ),
    home: Builder(builder: _home),
  );

  Widget _home(BuildContext context) => UIKitTabScaffold(
    controller: _bar,
    tabBar: UIKitTabBar(
      tabs: const [
        UIKitTab(
          id: 'library',
          label: '收藏',
          icon: UIKitTabIcon.symbol('bookmark.fill'),
          fallbackIcon: Icon(CupertinoIcons.bookmark),
        ),
        UIKitTab(
          id: 'sources',
          label: '源',
          icon: UIKitTabIcon.symbol('square.grid.2x2.fill'),
          fallbackIcon: Icon(CupertinoIcons.square_grid_2x2),
        ),
        UIKitTab(
          id: 'me',
          label: '我的',
          icon: UIKitTabIcon.symbol('person.fill'),
          fallbackIcon: Icon(CupertinoIcons.person),
        ),
      ],
      searchTab: UIKitSearchTab(
        label: '搜索',
        placeholder: '搜索收藏和所有源',
        automaticallyActivatesSearch: _autoFocus,
        fallbackIcon: const Icon(CupertinoIcons.search),
        onChanged: (text) => setState(() => _query = text),
        onSubmitted: (text) => _log('提交 $text'),
        onActiveChanged: (active) {
          // 关闭搜索后回到原来的标签。
          if (!active && _tab == 'search') _tab = _lastTab;
          if (!active) _query = '';
          _log(active ? '搜索打开' : '搜索关闭');
        },
      ),
      selectedId: _tab,
      minimizeBehavior: _shrink
          ? UIKitTabBarMinimizeBehavior.onScrollDown
          : UIKitTabBarMinimizeBehavior.never,
      style: UIKitTabBarStyle(
        tintColor: CupertinoColors.systemBlue.resolveFrom(context),
        brightness: _dark ? Brightness.dark : Brightness.light,
      ),
      // 模拟器核对用：每次布局变化都写进日志。
      onGeometryChanged: (g) => debugPrint(
        'GEO ${DateTime.now().millisecondsSinceEpoch} field=${g.searchFieldRect} bar=${g.barRect} hits=${g.hitRects}',
      ),
      onSelected: (id) {
        if (id != 'search') _lastTab = id;
        _tab = id;
        _log(id == 'search' ? '点搜索' : '点${_tabs[id]}');
      },
      onReselect: (id) => _log('再点${_tabs[id] ?? '搜索'}'),
    ),
    body: CupertinoPageScaffold(
      child: Builder(
        builder: (context) => _tab == 'search'
            ? _results(context)
            : _covers(context, _tabs[_tab]!),
      ),
    ),
  );

  Widget _results(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final found = [
      for (var i = 0; i < 30; i++) '${_titles[i % _titles.length]} ${i + 1}',
    ].where((title) => title.contains(_query)).toList();
    return ListView(
      padding: EdgeInsets.fromLTRB(16, padding.top + 12, 16, padding.bottom),
      children: [
        Text(
          _query.isEmpty ? '搜索' : '“$_query”的搜索结果',
          style: CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle,
        ),
        if (found.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 24), child: Text('没有结果')),
        for (final title in found)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(title),
          ),
      ],
    );
  }

  Widget _covers(BuildContext context, String title) {
    final padding = MediaQuery.paddingOf(context);
    return CustomScrollView(
      key: PageStorageKey(title),
      primary: true,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, padding.top + 12, 16, 12),
          sliver: SliverToBoxAdapter(child: _panel(context, title)),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, padding.bottom),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 16,
              crossAxisSpacing: 12,
              childAspectRatio: 0.62,
            ),
            itemCount: 60,
            itemBuilder: (context, index) => _cover(context, index),
          ),
        ),
      ],
    );
  }

  Widget _panel(BuildContext context, String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        title,
        style: CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle,
      ),
      Text('事件：${_events.join('、')}'),
      _switch('深色', _dark, (v) => _dark = v),
      _switch('点搜索直接弹键盘', _autoFocus, (v) => _autoFocus = v),
      _switch('下滑时缩小标签栏', _shrink, (v) => _shrink = v),
      CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (context) => const CupertinoPageScaffold(
              navigationBar: CupertinoNavigationBar(middle: Text('下级页')),
              child: Center(child: Text('从左边滑动返回，看标签栏是否正常')),
            ),
          ),
        ),
        child: const Text('打开下级页'),
      ),
    ],
  );

  Widget _switch(String label, bool value, ValueChanged<bool> onChanged) => Row(
    children: [
      Expanded(child: Text(label)),
      CupertinoSwitch(
        value: value,
        onChanged: (next) => setState(() => onChanged(next)),
      ),
    ],
  );

  Widget _cover(BuildContext context, int index) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                HSVColor.fromAHSV(1, index * 47 % 360, 0.75, 0.95).toColor(),
                HSVColor.fromAHSV(1, index * 83 % 360, 0.85, 0.5).toColor(),
              ],
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        _titles[index % _titles.length],
        maxLines: 1,
        style: CupertinoTheme.of(context).textTheme.textStyle
            .copyWith(fontSize: 13),
      ),
    ],
  );
}
