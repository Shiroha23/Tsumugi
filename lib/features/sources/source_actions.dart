import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/webview/providers.dart';
import '../../sources/model/source_settings.dart';
import '../../sources/registry/installed_source.dart';
import '../../shared/source_error_text.dart';
import '../../sources/session/source_sessions.dart';
import 'cleared_sessions.dart';
import 'source_settings_dialog.dart';
import '../../l10n/l10n.dart';

/// 「源」页与源主页共用的源菜单动作。
class SourceActions {
  const SourceActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  AppLocalizations get l10n => context.l10n;

  static bool hasSettings(InstalledSource source) {
    final manifest = source.manifest;
    return manifest != null && editableSettings(manifest).isNotEmpty;
  }

  Future<void> confirmClearSession(InstalledSource source) async {
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(l10n.clearCookiesAndLogin),
      content: Text(l10n.clearCookiesConfirm(source.name)),
      actions: [
        AppDialogAction(label: l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: l10n.clear,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await ref.read(sourceSessionsProvider).clear(source.id);
    if (!context.mounted) return;
    ref.read(clearedSessionsProvider.notifier).add(source.id);
    showAppSuccess(context, content: Text(l10n.cookiesClearedFor(source.name)));
  }

  Future<void> openSettings(InstalledSource source) async {
    final saved = await showSourceSettingsDialog(context, source);
    if (saved != true || !context.mounted) return;
    showAppSuccess(context, content: Text(l10n.settingsSavedFor(source.name)));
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
      final info = describeSourceError(e, context.l10n);
      final reason = info.detail ?? info.title;
      showAppProblem(
        context,
        replace: true,
        title: l10n.cannotOpenLogin,
        detail: reason,
        message: l10n.cannotOpenLoginReason(reason),
      );
    }
  }
}
