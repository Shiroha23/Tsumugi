import 'dart:async';

import '../l10n/app_text_l10n.dart';
import '../l10n/l10n.dart';
import '../sources/runtime/source_runtime.dart';
import '../sources/source.dart';
import '../sources/source_call.dart';
import '../core/text/app_text.dart';
import 'sync/sync_exception.dart';
import '../sources/repository/repository_exception.dart';
import '../sources/registry/manifest_import.dart';

/// 面向用户的错误说明（docs/source-spec.md §6 错误码 → 当前语言的提示）。
final class SourceErrorInfo {
  SourceErrorInfo({
    required this.title,
    this.detail,
    this.code,
    this.needsVerification = false,
    this.verifiedButTimedOut = false,
    required this._l10n,
  });

  final AppLocalizations _l10n;

  /// 简短提示，例如「网络错误或超时」。
  final String title;

  /// 源 / 网络层给出的原始信息（可能为英文或技术细节）。
  final String? detail;

  final SourceErrorCode? code;

  /// `E_CHALLENGE` / `E_LOGIN_REQUIRED`：需要用户在 WebView 中手动完成验证或登录。
  final bool needsVerification;

  /// 已经打开过验证页，之后源仍然超时；[detail] 说明了原因。
  final bool verifiedButTimedOut;

  /// 完整的一句说明；需要验证或登录时说明要用户做什么。
  String get description {
    final detail = this.detail;
    if (needsVerification) {
      return switch (code) {
        SourceErrorCode.loginRequired => _l10n.loginRequiredHint,
        _ when verifiedButTimedOut && detail != null => detail,
        _ => _l10n.challengeRequiredHint,
      };
    }
    return detail == null || detail.isEmpty
        ? title
        : _l10n.titleAndDetail(title, detail);
  }
}

SourceErrorInfo describeSourceError(
  Object error,
  AppLocalizations l10n,
) => switch (error) {
  // 先于 SourceException：它是 E_LIMIT 的子类型。
  SourceSuspendedException(:final sourceName, :final processWide) =>
    SourceErrorInfo(
      l10n: l10n,
      title: processWide ? l10n.scriptsBusy : l10n.sourceSuspended(sourceName),
      detail: processWide ? l10n.scriptsBusyDetail : l10n.sourceSuspendedDetail,
      code: SourceErrorCode.limit,
    ),
  SourceException(:final code, :final message, :final status) =>
    SourceErrorInfo(
      l10n: l10n,
      title: switch (code) {
        SourceErrorCode.network => l10n.networkError,
        SourceErrorCode.http =>
          status == null ? l10n.serverError : l10n.serverErrorStatus(status),
        SourceErrorCode.parse => l10n.parseError,
        SourceErrorCode.challenge => l10n.verificationRequired,
        SourceErrorCode.loginRequired => l10n.loginRequired,
        SourceErrorCode.hostNotAllowed => l10n.hostNotAllowed,
        SourceErrorCode.limit => l10n.sandboxLimit,
        SourceErrorCode.unsupported => l10n.sourceUnsupported,
      },
      detail: message == null ? null : l10n.message(message),
      code: code,
      needsVerification:
          code == SourceErrorCode.challenge ||
          code == SourceErrorCode.loginRequired,
    ),
  SourceCallTimeoutException(awaitedUser: true) => SourceErrorInfo(
    l10n: l10n,
    title: l10n.timeoutAfterVerification,
    detail: l10n.timeoutAfterVerificationDetail,
    code: SourceErrorCode.challenge,
    needsVerification: true,
    verifiedButTimedOut: true,
  ),
  SourceCallTimeoutException() => SourceErrorInfo(
    l10n: l10n,
    title: l10n.requestTimeout,
    detail: l10n.requestTimeoutDetail,
    code: SourceErrorCode.network,
  ),
  SourceCallCancelledException() => SourceErrorInfo(
    l10n: l10n,
    title: l10n.requestCancelled,
  ),
  TimeoutException() => SourceErrorInfo(
    l10n: l10n,
    title: l10n.requestTimeout,
    code: SourceErrorCode.network,
  ),
  SourceUnavailableException(:final reason) => SourceErrorInfo(
    l10n: l10n,
    title: l10n.text(reason),
  ),
  _ => SourceErrorInfo(
    l10n: l10n,
    title: l10n.unknownError,
    detail: errorText(error, l10n),
  ),
};

/// 没有专门说明的错误的文字：带可翻译说明的取其说明，其余原样显示。
String errorText(Object error, AppLocalizations l10n) => switch (error) {
  AppTextFormatException(:final text) ||
  AppTextStateError(:final text) => l10n.text(text),
  SyncException(:final message) ||
  RepositoryException(:final message) ||
  SourceImportException(:final message) => l10n.text(message),
  SourceUnavailableException(:final reason) => l10n.text(reason),
  SourceException(:final message?) => l10n.message(message),
  _ => '$error',
};
