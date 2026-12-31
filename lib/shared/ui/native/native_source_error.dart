import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../source_error_text.dart';
import '../../webview/providers.dart';
import '../adaptive/adaptive.dart';
import 'native_ui.dart';

/// 打开验证页，用户手动完成后执行 [onDone]；打不开时用警告框说明原因。
Future<void> verifyNativeSource(
  BuildContext context,
  WidgetRef ref, {
  required String sourceId,
  required VoidCallback onDone,
}) async {
  try {
    final done = await ref
        .read(sourceVerificationProvider)
        .verifySource(sourceId);
    if (done && context.mounted) onDone();
  } on Object catch (e) {
    if (!context.mounted) return;
    final info = describeSourceError(e, context.l10n);
    final reason = info.detail ?? info.title;
    showAppProblem(
      context,
      replace: true,
      title: context.l10n.loadFailed,
      detail: reason,
      message: context.l10n.cannotOpenVerification(reason),
    );
  }
}

/// 源调用失败：原因、「打开验证页」与「重试」。内容与 Flutter 的 `SourceErrorView` 相同。
BloomNativeNode nativeSourceError(
  BuildContext context,
  WidgetRef ref, {
  required Object error,
  required String? sourceId,
  required VoidCallback onRetry,
}) {
  final info = describeSourceError(error, context.l10n);
  final verify = info.needsVerification && sourceId != null;
  return BloomNativeContentUnavailable(
    title: info.needsVerification ? info.title : context.l10n.loadFailed,
    description: info.description,
    systemImage: info.needsVerification
        ? 'exclamationmark.shield'
        : 'exclamationmark.circle',
    actions: BloomNativeColumn(
      alignment: BloomNativeAlignment.center,
      children: [
        if (verify)
          BloomNativeButton(
            label: context.l10n.openVerification,
            style: BloomNativeButtonStyle.glassProminent,
            onPressed: () => verifyNativeSource(
              context,
              ref,
              sourceId: sourceId,
              onDone: onRetry,
            ).ignore(),
          ),
        BloomNativeButton(
          label: context.l10n.retry,
          style: verify
              ? BloomNativeButtonStyle.automatic
              : BloomNativeButtonStyle.bordered,
          onPressed: onRetry,
        ),
      ],
    ),
  );
}
