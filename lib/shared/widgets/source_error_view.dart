import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/runtime/source_error_text.dart';
import '../../sources/source.dart';
import '../webview/providers.dart';
import '../ui/adaptive/adaptive.dart';
import '../ui/fluent_layout.dart';
import '../ui/platform_style.dart';
import 'empty_state.dart';

/// 显示源调用失败的原因（§6 错误码的中文提示），可选「重试」。
///
/// `E_CHALLENGE` / `E_LOGIN_REQUIRED` 且给出 [sourceId] 时额外显示「打开验证页」：在 WebView 中让用户
/// **手动**完成验证或登录（architecture §5.3），完成后 Cookie 写回该源并调用 [onVerified] 或 [onRetry]。
/// 客户端不做任何自动绕过。
/// InfoBar 内容区窄于此宽度时上下排列（WinUI `IsLong`）。
const _longInfoBarWidth = 600.0;

class SourceErrorView extends ConsumerStatefulWidget {
  const SourceErrorView({
    super.key,
    required this.error,
    this.sourceId,
    this.onRetry,
    this.onVerified,
    this.compact = false,
  });

  final Object error;

  /// 出错的源；为 null 时不提供「打开验证页」。
  final String? sourceId;
  final VoidCallback? onRetry;

  /// 验证成功后执行，缺省使用 [onRetry]。
  final VoidCallback? onVerified;

  /// 紧凑模式：用于搜索结果分组内的一行。
  final bool compact;

  @override
  ConsumerState<SourceErrorView> createState() => _SourceErrorViewState();
}

class _SourceErrorViewState extends ConsumerState<SourceErrorView> {
  bool _verifying = false;

  Future<void> _openVerification() async {
    final sourceId = widget.sourceId;
    if (sourceId == null || _verifying) return;
    setState(() => _verifying = true);
    try {
      final done = await ref
          .read(sourceVerificationProvider)
          .verifySource(sourceId);
      // 等待期间视图可能已销毁或被复用到另一个源上。
      if (done && mounted && widget.sourceId == sourceId) {
        (widget.onVerified ?? widget.onRetry)?.call();
      }
    } on Object catch (e) {
      if (mounted) {
        final info = describeSourceError(e);
        showAppMessage(
          context,
          content: Text('无法打开验证页：${info.detail ?? info.title}'),
        );
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = describeSourceError(widget.error);
    final onRetry = widget.onRetry;
    final verify = info.needsVerification && widget.sourceId != null;
    final detail = info.detail;
    final description = info.needsVerification
        ? switch (info.code) {
            SourceErrorCode.loginRequired => '站点要求登录，请打开验证页手动登录后重试。',
            _ when info.title != '需要验证' && detail != null => detail,
            _ => '站点要求人机验证，请打开验证页手动完成后重试。',
          }
        : detail == null || detail.isEmpty
        ? info.title
        : '${info.title}：$detail';
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final title = Text(info.needsVerification ? '需要验证' : '加载失败');
      final message = DefaultTextStyle.merge(
        style: const TextStyle(fontWeight: FontWeight.w400),
        child: Text(description),
      );
      final buttons = [
        if (verify)
          f.Button(
            onPressed: _verifying ? null : _openVerification,
            child: const Text('打开验证页'),
          ),
        if (onRetry != null)
          AppButton(
            variant: info.needsVerification
                ? AppButtonVariant.subtle
                : AppButtonVariant.secondary,
            onPressed: onRetry,
            child: const Text('重试'),
          ),
      ];
      return FluentContentWidth(
        child: SizedBox(
          width: double.infinity,
          // fluent_ui 的 InfoBar 把按钮紧跟在文字后面；定稿画板要求按钮靠右，
          // 所以标题、说明与按钮放进同一行，说明占满剩余宽度。窄于 600 时
          // 按 WinUI 的 IsLong 上下排列，按钮换到下方（windows.md §4 InfoBar）。
          child: f.InfoBar(
            title: LayoutBuilder(
              builder: (context, constraints) => SizedBox(
                width: constraints.maxWidth,
                child: constraints.maxWidth < _longInfoBarWidth
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          const SizedBox(height: 4),
                          message,
                          if (buttons.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, children: buttons),
                          ],
                        ],
                      )
                    : Row(
                        spacing: 12,
                        children: [
                          title,
                          Expanded(child: message),
                          ...buttons,
                        ],
                      ),
              ),
            ),
            severity: info.needsVerification
                ? f.InfoBarSeverity.warning
                : f.InfoBarSeverity.error,
          ),
        ),
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      final heading = info.needsVerification ? info.title : '加载失败';
      final buttons = [
        if (verify)
          AppButton(
            onPressed: _verifying ? null : _openVerification,
            child: const Text('打开验证页'),
          ),
        if (onRetry != null)
          AppButton(
            variant: verify
                ? AppButtonVariant.outlined
                : AppButtonVariant.primary,
            onPressed: onRetry,
            child: const Text('重试'),
          ),
      ];
      final icon = info.needsVerification
          ? Icons.gpp_maybe_outlined
          : Icons.error_outline_rounded;
      return widget.compact
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppInfoCard(
                icon: icon,
                // 验证的说明已经讲清原因（画板 A1-2）。
                title: heading == '需要验证' ? null : heading,
                message: description,
                // 详情可能是源脚本抛出的长文本。
                messageMaxLines: 4,
                error: !info.needsVerification,
                actions: buttons,
              ),
            )
          : MaterialStatusView(
              icon: icon,
              title: heading,
              description: description,
              actions: buttons,
              top: 150,
            );
    }
    final scheme = Theme.of(context).colorScheme;
    final actions = [
      if (info.needsVerification && widget.sourceId != null)
        AppButton(
          variant: AppButtonVariant.text,
          icon: const Icon(Icons.verified_user_outlined),
          onPressed: _verifying ? null : _openVerification,
          child: const Text('打开验证页'),
        ),
      if (onRetry != null)
        AppButton(
          variant: AppButtonVariant.text,
          icon: const Icon(Icons.refresh),
          onPressed: onRetry,
          child: const Text('重试'),
        ),
    ];
    final icon = AppIcon(
      info.needsVerification ? Icons.gpp_maybe_outlined : Icons.error_outline,
      color: scheme.error,
    );

    if (widget.compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(info.title),
                  if (detail != null)
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon.icon, size: 48, color: scheme.error),
            const SizedBox(height: 12),
            Text(info.title, style: Theme.of(context).textTheme.titleMedium),
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}
