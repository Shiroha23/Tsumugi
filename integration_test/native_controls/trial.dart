// 真机试用页（#169 第 5 步）：原生控件小样，加掉帧计数与「原生控件」开关，便于对比。
// 只在 ios-native-controls-trial 分支上，不合并。
import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/scheduler.dart';

import 'page.dart';

void main() => runApp(const TrialApp());

class TrialApp extends StatefulWidget {
  const TrialApp({super.key});

  @override
  State<TrialApp> createState() => _TrialAppState();
}

class _TrialAppState extends State<TrialApp> {
  final _page = GlobalKey<NativeControlsPageState>();
  var _native = true;
  var _dark = false;

  void _alert() {
    final context = _page.currentState?.navigator.currentContext;
    if (context == null) return;
    CNAlert.show<bool>(
      context: context,
      title: '删除 WebDAV 配置？',
      message: '这是试用弹窗，不会删除任何东西。',
      actions: const [
        CNAlertAction(label: '取消', value: false, isCancel: true),
        CNAlertAction(label: '删除', value: true, isDestructive: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        NativeControlsPage(
          key: _page,
          brightness: _dark ? Brightness.dark : Brightness.light,
          showEvents: true,
          native: _native,
          controls: _native,
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: MediaQuery.paddingOf(context).bottom + 84,
          child: _Panel(
            native: _native,
            onNative: () => setState(() => _native = !_native),
            onDark: () => setState(() => _dark = !_dark),
            onAlert: _alert,
          ),
        ),
      ],
    ),
  );
}

/// 掉帧计数与试用按钮。单独一个组件，计数刷新时不重建小样页。
class _Panel extends StatefulWidget {
  const _Panel({
    required this.native,
    required this.onNative,
    required this.onDark,
    required this.onAlert,
  });
  final bool native;
  final VoidCallback onNative;
  final VoidCallback onDark;
  final VoidCallback onAlert;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  var _frames = 0;
  var _slow = 0;
  var _worst = 0.0;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  @override
  void didUpdateWidget(_Panel old) {
    super.didUpdateWidget(old);
    if (old.native != widget.native) _reset();
  }

  void _reset() {
    _frames = 0;
    _slow = 0;
    _worst = 0;
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      // 界面线程与光栅线程各有一帧的时间，任一超过 16.7 ms 就算慢帧（按 60 Hz）。
      final build = timing.buildDuration.inMicroseconds / 1000;
      final raster = timing.rasterDuration.inMicroseconds / 1000;
      final cost = build > raster ? build : raster;
      _frames++;
      if (cost > 16.7) _slow++;
      if (cost > _worst) _worst = cost;
    }
    // 只在累计够一批时刷新，免得刷新本身不断产生新的一帧。
    if (_frames ~/ 30 != (_frames - timings.length) ~/ 30) setState(() {});
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xE6202024),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: DefaultTextStyle(
        style: const TextStyle(color: CupertinoColors.white, fontSize: 13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('慢帧 $_slow / $_frames · 最慢 ${_worst.toStringAsFixed(1)} ms'),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _button(widget.native ? '控件：开' : '控件：关', widget.onNative),
                _button('深浅色', widget.onDark),
                _button('弹窗', widget.onAlert),
                _button('清零', () => setState(_reset)),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _button(String label, VoidCallback onPressed) => CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    onPressed: onPressed,
    child: Text(
      label,
      style: const TextStyle(color: Color(0xFF5CB8FF), fontSize: 15),
    ),
  );
}
