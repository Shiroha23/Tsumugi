import 'package:material_ui/material_ui.dart';
import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../source_error_text.dart';
import '../theme/app_tokens.dart';
import '../theme/cupertino_tokens.dart';
import '../webview/providers.dart';
import '../ui/adaptive/adaptive.dart';
import '../ui/fluent_layout.dart';
import '../ui/native/native_source_error.dart';
import '../ui/native/native_ui.dart';
import '../ui/platform_style.dart';
import 'empty_state.dart';
import '../../l10n/l10n.dart';
import '../../sources/source.dart';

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
    this.inline = false,
    this.compactMessage,
  });

  final Object error;

  /// 出错的源；为 null 时不提供「打开验证页」。
  final String? sourceId;
  final VoidCallback? onRetry;

  /// 验证成功后执行，缺省使用 [onRetry]。
  final VoidCallback? onVerified;

  /// 紧凑模式：用于搜索结果分组内的一行。
  final bool compact;

  /// 放在高度不受限的表单或列表里（iOS）：主按钮不固定在底部。
  final bool inline;

  /// iOS 紧凑模式的文字，代替按错误生成的说明。
  final String? compactMessage;

  @override
  ConsumerState<SourceErrorView> createState() => _SourceErrorViewState();
}

class _SourceErrorViewState extends ConsumerState<SourceErrorView> {
  bool _verifying = false;

  /// iOS：打不开验证页的原因，写在说明下面（ios.md §4.6）。
  String? _problem;

  @override
  void didUpdateWidget(SourceErrorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId ||
        oldWidget.error != widget.error) {
      _problem = null;
    }
  }

  Future<void> _openVerification() async {
    final sourceId = widget.sourceId;
    if (sourceId == null || _verifying) return;
    setState(() {
      _verifying = true;
      _problem = null;
    });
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
        final info = describeSourceError(e, context.l10n);
        final text = context.l10n.cannotOpenVerification(
          info.detail ?? info.title,
        );
        if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
          setState(() => _problem = text);
        } else {
          showAppMessage(context, content: Text(text));
        }
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 行内的说明高度不定，系统视图量不出来，仍按原来的画。
    if (!widget.compact && !widget.inline && nativeShellOf(context)) {
      return BloomNativeView(
        child:
            nativeSourceError(
              context,
              ref,
              error: widget.error,
              sourceId: widget.sourceId,
              onRetry: widget.onRetry ?? widget.onVerified ?? () {},
            ).colorScheme(
              Theme.of(context).brightness == Brightness.dark
                  ? BloomNativeColorScheme.dark
                  : BloomNativeColorScheme.light,
            ),
      );
    }
    final info = describeSourceError(widget.error, context.l10n);
    final onRetry = widget.onRetry;
    final verify = info.needsVerification && widget.sourceId != null;
    final description = info.description;
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      final title = Text(
        info.needsVerification
            ? context.l10n.verificationRequired
            : context.l10n.loadFailed,
      );
      final message = DefaultTextStyle.merge(
        style: const TextStyle(fontWeight: FontWeight.w400),
        child: Text(description),
      );
      final buttons = [
        if (verify)
          f.Button(
            onPressed: _verifying ? null : _openVerification,
            child: Text(context.l10n.openVerification),
          ),
        if (onRetry != null)
          AppButton(
            variant: info.needsVerification
                ? AppButtonVariant.subtle
                : AppButtonVariant.secondary,
            onPressed: onRetry,
            child: Text(context.l10n.retry),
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
      final heading = info.needsVerification
          ? info.title
          : context.l10n.loadFailed;
      final buttons = [
        if (verify)
          AppButton(
            onPressed: _verifying ? null : _openVerification,
            child: Text(context.l10n.openVerification),
          ),
        if (onRetry != null)
          AppButton(
            variant: verify
                ? AppButtonVariant.outlined
                : AppButtonVariant.primary,
            onPressed: onRetry,
            child: Text(context.l10n.retry),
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
                title:
                    info.code == SourceErrorCode.challenge &&
                        !info.verifiedButTimedOut
                    ? null
                    : heading,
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
    if (widget.compact) {
      final warn = AppleColors.orange.resolveFrom(context);
      final button = verify
          ? (context.l10n.goVerify, _verifying ? null : _openVerification)
          : onRetry == null
          ? null
          : (context.l10n.retry, onRetry);
      return CupertinoCard(
        child: CupertinoGroupRow(
          minHeight: 54,
          trailingInset: 12,
          leading: info.needsVerification
              ? null
              : Icon(Icons.warning_rounded, size: 22, color: warn),
          title: Text(
            widget.compactMessage ??
                switch (info.code) {
                  _ when info.verifiedButTimedOut => info.title,
                  SourceErrorCode.challenge => context.l10n.verifyOnWebPage,
                  SourceErrorCode.loginRequired => context.l10n.loginOnWebPage,
                  _ => context.l10n.loadFailedReason(description),
                },
            // 详情可能是源脚本抛出的长文本。
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.of(context).body,
          ),
          subtitle: _problem == null
              ? null
              : Semantics(
                  liveRegion: true,
                  child: Text(
                    _problem!,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          trailing: button == null
              ? null
              : CupertinoActionButton(
                  style: CupertinoActionStyle.tinted,
                  label: button.$1,
                  onPressed: button.$2,
                ),
        ),
      );
    }
    return CupertinoStatusView(
      icon: info.needsVerification
          ? Icons.gpp_maybe_outlined
          : Icons.error_outline_rounded,
      title: info.needsVerification ? info.title : context.l10n.loadFailed,
      description: [description, ?_problem].join('\n'),
      inline: widget.inline,
      primary: !verify
          ? null
          : CupertinoActionButton(
              style: CupertinoActionStyle.prominent,
              label: context.l10n.openVerification,
              onPressed: _verifying ? null : _openVerification,
            ),
      actions: [
        if (onRetry != null)
          CupertinoActionButton(label: context.l10n.retry, onPressed: onRetry),
      ],
    );
  }
}
