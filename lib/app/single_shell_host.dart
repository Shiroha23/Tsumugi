import 'package:flutter/widgets.dart';

/// 让 StatefulNavigationShell 同一时刻只出现在一个路由里。
///
/// Windows 上源应用、详情等页面与外壳（收藏 / 源管理 / 设置）是根导航器上的同级页面：
/// 打开源应用时外壳页被移除并播放退出动画；在动画结束前回到收藏，新的外壳页会在旧页
/// 还在屏幕上时插入，两者都带 go_router 的同一个 GlobalKey，导致
/// 「Multiple widgets used the same GlobalKey」。这里只让最早挂上的宿主构建外壳，
/// 后来的宿主先画空白，等前者卸载后的下一帧再换成外壳。
class SingleShellHost extends StatefulWidget {
  const SingleShellHost({super.key, required this.shell});

  final Widget shell;

  @override
  State<SingleShellHost> createState() => _SingleShellHostState();
}

class _SingleShellHostState extends State<SingleShellHost> {
  static final _hosts = <_SingleShellHostState>[];

  bool get _owner => _hosts.isNotEmpty && identical(_hosts.first, this);

  @override
  void initState() {
    super.initState();
    _hosts.add(this);
  }

  @override
  void dispose() {
    final wasOwner = _owner;
    _hosts.remove(this);
    if (wasOwner && _hosts.isNotEmpty) {
      final next = _hosts.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (next.mounted) next.setState(() {});
      });
      WidgetsBinding.instance.scheduleFrame();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _owner ? widget.shell : const SizedBox.expand();
}
