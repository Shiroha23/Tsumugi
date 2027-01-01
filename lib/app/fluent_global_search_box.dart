import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import '../shared/ui/platform_style.dart';

/// 搜索收藏和所有源的输入框：有自定义标题栏时在标题栏，否则在导航窗格顶部。
class FluentGlobalSearchBox extends StatelessWidget {
  const FluentGlobalSearchBox({super.key, required this.data});

  final WindowSearchData data;

  @override
  Widget build(BuildContext context) {
    void submit() => data.onSubmitted(data.controller.text);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): data.onEscape,
        const SingleActivator(LogicalKeyboardKey.enter): submit,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): submit,
      },
      child: f.TextBox(
        key: const ValueKey('sidebar-search'),
        controller: data.controller,
        focusNode: data.focusNode,
        enabled: data.enabled,
        placeholder: context.l10n.searchLibraryAndSources,
        textInputAction: TextInputAction.search,
        onSubmitted: data.onSubmitted,
        suffix: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder(
              valueListenable: data.controller,
              builder: (context, value, _) => value.text.isEmpty
                  ? const SizedBox.shrink()
                  : f.IconButton(
                      icon: Icon(
                        f.WindowsIcons.chrome_close,
                        size: 10,
                        semanticLabel: context.l10n.clearSearch,
                      ),
                      onPressed: () {
                        data.controller.clear();
                        data.focusNode.requestFocus();
                      },
                    ),
            ),
            f.Tooltip(
              message: context.l10n.searchWithShortcut,
              child: f.IconButton(
                icon: Icon(
                  f.WindowsIcons.search,
                  size: 16,
                  semanticLabel: context.l10n.search,
                ),
                onPressed: data.enabled ? submit : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
