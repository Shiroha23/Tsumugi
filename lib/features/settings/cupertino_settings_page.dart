import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:material_ui/material_ui.dart';

import '../../shared/ui/app_page.dart';

/// iOS 的设置子页（docs/design/ios.md §3.2、§5.12）：行内标题，下面是一列分组。
class CupertinoSettingsPage extends StatelessWidget {
  const CupertinoSettingsPage({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;

  /// 各个分组，间距 20（§5.11）。
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = CupertinoColors.systemGroupedBackground.resolveFrom(
      context,
    );
    // iPad 上分组最宽 640，含左右各 32 的边距（§5.24）。
    final inset = MediaQuery.sizeOf(context).width < 600 ? 16.0 : 32.0;
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: background,
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: background,
          centerTitle: true,
          titleTextStyle: theme.textTheme.titleLarge?.copyWith(
            fontSize: 17,
            height: 22 / 17,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
      child: AppPage(
        title: title,
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 16, bottom: 30),
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 20,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
