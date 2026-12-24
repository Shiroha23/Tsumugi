// iOS 原生控件小样的页面（#169 第 5 步，architecture §4.8.3）。只供 integration_test 使用，
// 不在 lib/ 里，不会进入发布产物。
import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

class NativeControlsPage extends StatefulWidget {
  const NativeControlsPage({
    super.key,
    this.showEvents = false,
    required this.brightness,
    this.native = true,
    this.controls = true,
  });
  final Brightness brightness;

  /// 把收到的回调显示在页面上，供从外部读取。
  final bool showEvents;

  /// 浮在内容上的原生标签栏与导航按钮。
  final bool native;

  /// 随列表滚动的原生控件。
  final bool controls;

  @override
  State<NativeControlsPage> createState() => NativeControlsPageState();
}

class NativeControlsPageState extends State<NativeControlsPage> {
  int tab = 0;
  int segment = 1;
  bool enabled = true;
  double value = 0.4;
  final events = <String>[];
  final _log = ValueNotifier(0);

  void _add(String event) {
    events.add(event);
    _log.value++;
  }

  /// Flutter 收到的指针事件，用来区分「触摸没到」与「到了但原生控件没反应」。
  final pointers = <String>[];
  final scroll = ScrollController();
  final navigator = GlobalKey<NavigatorState>();
  final observer = CNTabBarRouteObserver();

  @override
  Widget build(BuildContext context) => CupertinoApp(
    navigatorKey: navigator,
    navigatorObservers: [observer],
    debugShowCheckedModeBanner: false,
    theme: CupertinoThemeData(brightness: widget.brightness),
    home: Builder(builder: _home),
  );

  Widget _home(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => pointers.add('down ${event.position}'),
      onPointerUp: (event) => pointers.add('up ${event.position}'),
      onPointerCancel: (event) => pointers.add('cancel ${event.position}'),
      child: CupertinoPageScaffold(
        child: Stack(
          children: [
            CustomScrollView(
              controller: scroll,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, padding.top + 60, 16, 12),
                  sliver: SliverToBoxAdapter(child: _controls(context)),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.62,
                        ),
                    itemCount: 60,
                    itemBuilder: (context, index) => index == 0
                        ? CNContextMenu(
                            key: const Key('context'),
                            showsPreview: true,
                            previewCornerRadius: 10,
                            items: const [
                              CNPopupMenuItem(
                                label: '继续阅读',
                                icon: CNSymbol('book'),
                              ),
                              CNPopupMenuItem(
                                label: '复制链接',
                                icon: CNSymbol('link'),
                              ),
                              CNPopupMenuDivider(),
                              CNPopupMenuItem(
                                label: '取消收藏',
                                icon: CNSymbol('bookmark.slash'),
                                isDestructive: true,
                              ),
                            ],
                            onSelected: (path) => _add('context $path'),
                            child: _cover(context, index),
                          )
                        : _cover(context, index),
                  ),
                ),
                const SliverPadding(padding: EdgeInsets.only(bottom: 130)),
              ],
            ),
            if (widget.native) ...[
              Positioned(top: padding.top, left: 16, child: _back()),
              Positioned(top: padding.top, right: 16, child: _actions()),
              Positioned(left: 0, right: 0, bottom: 0, child: _tabBar()),
            ],
          ],
        ),
      ),
    );
  }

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
        '示例作品 $index',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: CupertinoTheme.of(context).textTheme.textStyle
            .copyWith(fontSize: 13),
      ),
    ],
  );

  Widget _back() => SizedBox.square(
    dimension: 44,
    child: CNButton.icon(
      key: const Key('back'),
      icon: const CNSymbol('chevron.backward', size: 17),
      semanticLabel: '返回',
      onPressed: () => _add('back'),
    ),
  );

  Widget _actions() => Row(
    children: [
      CNPopupMenuButton.icon(
        key: const Key('menu'),
        buttonIcon: const CNSymbol('ellipsis', size: 17),
        semanticLabel: '更多',
        items: const [
          CNPopupMenuItem(
            label: '全部暂停',
            icon: CNSymbol('pause'),
            checked: true,
          ),
          CNPopupMenuItem(
            label: '清空',
            icon: CNSymbol('trash'),
            isDestructive: true,
          ),
        ],
        onSelected: (index) => _add('menu $index'),
      ),
      const SizedBox(width: 8),
      CNGlassButtonGroup(
        key: const Key('group'),
        spacing: 0,
        buttons: [
          CNButtonData.icon(
            icon: const CNSymbol('shippingbox', size: 17),
            onPressed: () => _add('group 0'),
          ),
          CNButtonData.icon(
            icon: const CNSymbol('plus', size: 17),
            onPressed: () => _add('group 1'),
          ),
        ],
      ),
    ],
  );

  Widget _tabBar() => CNTabBar(
    key: const Key('tabs'),
    currentIndex: tab,
    onTap: (index) => setState(() {
      tab = index;
      _add('tab $index');
    }),
    items: const [
      CNTabBarItem(
        label: '收藏',
        icon: CNSymbol('bookmark'),
        activeIcon: CNSymbol('bookmark.fill'),
      ),
      CNTabBarItem(
        label: '源',
        icon: CNSymbol('square.grid.2x2'),
        activeIcon: CNSymbol('square.grid.2x2.fill'),
      ),
      CNTabBarItem(
        label: '我的',
        icon: CNSymbol('person'),
        activeIcon: CNSymbol('person.fill'),
      ),
    ],
    searchItem: CNTabBarSearchItem(
      placeholder: '搜索收藏和所有源',
      automaticallyActivatesSearch: false,
      onSearchActiveChanged: (active) => _add('search $active'),
    ),
  );

  Widget _controls(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      Text(
        '收藏',
        style: CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle,
      ),
      // 对照：同一种触摸在 Flutter 按钮上有没有反应。
      CupertinoButton(
        key: const Key('flutter'),
        onPressed: () => _add('flutter'),
        child: const Text('Flutter 按钮'),
      ),
      if (widget.showEvents)
        ListenableBuilder(
          listenable: _log,
          builder: (context, _) => Text('事件：${events.join('、')}'),
        ),
      if (widget.controls) ...[
        CNSegmentedControl(
          key: const Key('segments'),
          labels: const ['全部', '漫画', '小说', '视频', '已下载'],
          selectedIndex: segment,
          semanticLabel: '类型',
          onValueChanged: (index) => setState(() {
            segment = index;
            _add('segment $index');
          }),
        ),
        Row(
          children: [
            const Expanded(child: Text('自动同步')),
            CNSwitch(
              key: const Key('switch'),
              value: enabled,
              semanticLabel: '自动同步',
              onChanged: (next) => setState(() {
                enabled = next;
                _add('switch $next');
              }),
            ),
          ],
        ),
        CNSlider(
          key: const Key('slider'),
          value: value,
          semanticLabel: '页码',
          onChanged: (next) => setState(() => value = next),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: CNButton(
                key: const Key('primary'),
                label: '继续阅读 · 第 12 话',
                config: const CNButtonConfig(
                  style: CNButtonStyle.borderedProminent,
                  minHeight: 50,
                ),
                onPressed: () => _add('primary'),
              ),
            ),
            SizedBox.square(
              dimension: 50,
              child: CNButton.icon(
                icon: const CNSymbol('bookmark.fill', size: 20),
                semanticLabel: '收藏',
                config: const CNButtonConfig(style: CNButtonStyle.tinted),
                onPressed: () => _add('bookmark'),
              ),
            ),
          ],
        ),
      ],
    ],
  );
}
