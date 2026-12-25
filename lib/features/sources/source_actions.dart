import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/webview/providers.dart';
import '../../sources/model/source_settings.dart';
import '../../sources/registry/installed_source.dart';
import '../../sources/runtime/source_error_text.dart';
import '../../sources/session/source_sessions.dart';
import 'cleared_sessions.dart';
import 'source_settings_dialog.dart';

/// 「源」页与源主页共用的源菜单动作。
class SourceActions {
  const SourceActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  static bool hasSettings(InstalledSource source) {
    final manifest = source.manifest;
    return manifest != null && editableSettings(manifest).isNotEmpty;
  }

  Future<void> confirmClearSession(InstalledSource source) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: const Text('清除 Cookie 与登录状态'),
      content: Text(
        '确定清除「${source.name}」保存的 Cookie 与登录 / 验证状态吗？'
        '之后访问需要登录或验证的内容时需重新完成。',
      ),
      actions: [
        AppDialogAction(label: '取消', onPressed: () => false),
        AppDialogAction(
          label: '清除',
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await ref.read(sourceSessionsProvider).clear(source.id);
    if (!context.mounted) return;
    ref.read(clearedSessionsProvider.notifier).add(source.id);
    showAppSuccess(context, content: Text('已清除「${source.name}」的 Cookie 与登录状态'));
  }

  Future<void> openSettings(InstalledSource source) async {
    final saved = await showSourceSettingsDialog(context, source);
    if (saved != true || !context.mounted) return;
    showAppSuccess(context, content: Text('已保存「${source.name}」的设置，下一次请求时生效'));
  }

  /// 「登录 / 打开网页」：在 WebView 中打开清单的 `loginUrl`（architecture §5.3）。
  Future<void> openLogin(InstalledSource source) async {
    try {
      final done = await ref
          .read(sourceVerificationProvider)
          .openLoginPage(source.id);
      if (done && context.mounted) {
        ref.read(clearedSessionsProvider.notifier).remove(source.id);
      }
    } on Object catch (e) {
      if (!context.mounted) return;
      final info = describeSourceError(e);
      final reason = info.detail ?? info.title;
      showAppProblem(
        context,
        replace: true,
        title: '无法打开登录页',
        detail: reason,
        message: '无法打开登录页：$reason',
      );
    }
  }
}
