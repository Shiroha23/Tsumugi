import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../theme/app_tokens.dart';
import '../ui/native/native_text.dart';
import '../ui/native/native_ui.dart';

// iPhone 与 iPad「验证 / 登录」页里由系统画的部分（docs/design/ios.md §13）。
// 网页是应用嵌入的，放不进 SwiftUI 的树，所以导航栏、说明与进度各是一块。

BloomNativeColorScheme _scheme(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? BloomNativeColorScheme.dark
    : BloomNativeColorScheme.light;

/// 系统导航栏：取消、标题与域名、完成。
class NativeWebViewBar extends StatelessWidget {
  const NativeWebViewBar({
    super.key,
    required this.title,
    required this.host,
    required this.busy,
    required this.onCancel,
    required this.onDone,
  });

  /// 与其他页的导航栏相同（docs/design/ios.md §3.2）。
  static const _height = 54.0;

  final String title;
  final String host;

  /// 正在同步：「完成」的位置显示进度圈。
  final bool busy;
  final VoidCallback? onCancel;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.paddingOf(context).top + _height,
    child: BloomNativeView(
      child: BloomNativeNavigation(
        title: title,
        subtitle: host,
        largeTitle: false,
        leading: BloomNativeButton(
          label: context.l10n.cancel,
          style: BloomNativeButtonStyle.automatic,
          onPressed: onCancel,
          child: BloomNativeSymbol(
            'xmark',
            size: 17,
          ).accessibility(label: context.l10n.cancel),
        ),
        trailing: busy
            ? BloomNativeProgress().accessibility(
                label: context.l10n.syncingShort,
              )
            : BloomNativeButton(
                label: context.l10n.done,
                style: BloomNativeButtonStyle.borderedProminent,
                onPressed: onDone,
              ),
        // 空的分组列表：只要它的底色，与页面一致。
        child: BloomNativeList(children: const []),
      ).colorScheme(_scheme(context)),
    ),
  );
}

/// 网页上方的说明与提示卡片。高度按看不见的同样文字排版得出。
class NativeWebViewNotice extends StatelessWidget {
  const NativeWebViewNotice({
    super.key,
    required this.symbol,
    required this.color,
    required this.message,
    this.live = false,
    this.action,
  });

  final String symbol;
  final Color color;
  final String message;

  /// 出现时由读屏读出。
  final bool live;
  final ({String label, String symbol, VoidCallback? onPressed})? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    final background = CupertinoColors.secondarySystemGroupedBackground
        .resolveFrom(context);
    return Stack(
      children: [
        // 右边多留 8，系统换行略有不同时也不会少一行。
        NativeTextGhost(
          child: Semantics(
            container: true,
            liveRegion: live,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: 44,
                minWidth: double.infinity,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12 + 24 + 10,
                  12,
                  (action == null ? 12 : 12 + 44) + 8,
                  12,
                ),
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) => BloomNativeView(
              child:
                  BloomNativeRow(
                        spacing: 0,
                        children: [
                          BloomNativeSpacer(minLength: 0).frame(width: 12),
                          BloomNativeSymbol(
                            symbol,
                            size: 18,
                            color: color,
                          ).frame(width: 24).accessibility(hidden: true),
                          BloomNativeSpacer(minLength: 0).frame(width: 10),
                          BloomNativeText(
                            message,
                            style: BloomNativeTextStyle.footnote,
                            // 由上面看不见的文字读出。
                          ).accessibility(hidden: true),
                          BloomNativeSpacer(minLength: 0),
                          if (action != null)
                            BloomNativeButton(
                              label: action.label,
                              style: BloomNativeButtonStyle.plain,
                              onPressed: action.onPressed,
                              child: BloomNativeSymbol(action.symbol, size: 17)
                                  .frame(width: 44, height: 44)
                                  .background(background)
                                  .accessibility(label: action.label),
                            ),
                          BloomNativeSpacer(minLength: 0)
                              .frame(width: action == null ? 12 : 4),
                        ],
                      )
                      .frame(width: box.maxWidth, height: box.maxHeight)
                      .background(background)
                      .clip(cornerRadius: 12)
                      .colorScheme(_scheme(context)),
            ),
          ),
        ),
      ],
    );
  }
}

/// 网页加载进度，[value] 为 0–1。包里的 `ProgressView` 总带一行文字的位置，4 高放不下，
/// 用一条色块表示。
class NativeWebViewProgress extends StatelessWidget {
  const NativeWebViewProgress({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 4,
    child: IgnorePointer(
      child: Semantics(
        label: context.l10n.pageLoadProgress,
        value: '${(value * 100).round()}%',
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, box) => BloomNativeView(
              child: BloomNativeRow(
                spacing: 0,
                children: [
                  BloomNativeSpacer(minLength: 0)
                      .frame(width: box.maxWidth * value, height: 4)
                      .background(AppColors.of(context).accent),
                  BloomNativeSpacer(minLength: 0),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 网页区的出错样式。
class NativeWebViewStatus extends StatelessWidget {
  const NativeWebViewStatus({
    super.key,
    required this.symbol,
    required this.title,
    required this.description,
    required this.action,
  });

  final String symbol;
  final String title;
  final String description;
  final ({String label, VoidCallback onPressed}) action;

  @override
  Widget build(BuildContext context) => BloomNativeView(
    child: BloomNativeContentUnavailable(
      title: title,
      description: description,
      systemImage: symbol,
      actions: BloomNativeButton(
        label: action.label,
        style: BloomNativeButtonStyle.bordered,
        onPressed: action.onPressed,
      ),
    ).colorScheme(_scheme(context)),
  );
}
