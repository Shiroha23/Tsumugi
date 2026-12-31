import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_text_l10n.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/sync/providers.dart';
import '../../../shared/sync/webdav_client.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/friendly_time.dart';
import '../../../shared/ui/native/native_ui.dart';
import 'pending_source_dialog.dart';

enum _Action { save, test, clear }

/// iPhone 的「WebDAV 同步」（docs/design/ios.md §13）。
class NativeSyncPage extends NativePage {
  String _url = '';
  String _user = '';
  String _password = '';
  String _dir = defaultRemoteDir;

  /// 已把保存的配置填进表单。
  bool _seeded = false;
  bool _busy = false;
  _Action? _action;
  String? _message;
  bool _failed = false;

  void _seed(SyncStatus status) {
    if (_seeded || !status.configured) return;
    _seeded = true;
    if (_url.isNotEmpty) return;
    _url = status.serverUrl ?? '';
    _user = status.username ?? '';
    _dir = status.remoteDir ?? defaultRemoteDir;
  }

  Future<void> _run(
    BuildContext context,
    _Action kind,
    Future<String> Function() action,
  ) async {
    if (_busy) return;
    update(() {
      _busy = true;
      _message = null;
      _action = kind;
    });
    String? message;
    var failed = false;
    try {
      message = await action();
    } on SyncException catch (e) {
      failed = true;
      if (context.mounted) message = context.l10n.text(e.message);
    } on Object catch (e) {
      // 例如系统安全存储读写失败（PlatformException）。
      failed = true;
      if (context.mounted) message = context.l10n.operationFailed(e);
    }
    if (!context.mounted) return;
    update(() {
      _busy = false;
      _message = message;
      _failed = failed;
    });
  }

  /// 表单中的配置；密码留空时沿用已保存的密码，只用于同一服务器与用户名。
  Future<WebDavConfig> _config(WidgetRef ref, SyncStatus status) async {
    var password = _password;
    if (password.isEmpty &&
        sameCredentialScope(
          status.serverUrl,
          status.username,
          parseServerUrl(_url),
          _user.trim(),
        )) {
      password = await ref.read(credentialStoreProvider).readPassword() ?? '';
    }
    return WebDavConfig(
      serverUrl: _url,
      username: _user.trim(),
      password: password,
      remoteDir: _dir,
    );
  }

  void _save(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    _run(context, _Action.save, () async {
      final url = _url;
      final dir = _dir;
      await ref
          .read(syncServiceProvider)
          .configure(
            serverUrl: url,
            username: _user.trim(),
            remoteDir: dir,
            password: _password.isEmpty ? null : _password,
          );
      _seeded = true;
      _password = '';
      _url = parseServerUrl(url).toString();
      _dir = formatRemoteDir(parseRemoteDir(dir));
      return l10n.saved;
    }).ignore();
  }

  void _test(BuildContext context, WidgetRef ref, SyncStatus status) {
    final l10n = context.l10n;
    _run(context, _Action.test, () async {
      await ref
          .read(syncServiceProvider)
          .testConnection(await _config(ref, status));
      return l10n.connectionOk;
    }).ignore();
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(l10n.deleteWebdavQuestion),
      content: Text(l10n.deleteSyncNoteKeychain),
      actions: [
        AppDialogAction(label: l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: l10n.delete,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true || !context.mounted) return;
    await _run(context, _Action.clear, () async {
      await ref.read(syncServiceProvider).clearConfig();
      _url = '';
      _user = '';
      _password = '';
      _dir = defaultRemoteDir;
      _seeded = false;
      return l10n.syncConfigurationDeleted;
    });
  }

  bool _dirty(SyncStatus status) => !status.configured
      ? _url.trim().isNotEmpty
      : _url.trim() != (status.serverUrl ?? '') ||
            _user.trim() != (status.username ?? '') ||
            _dir.trim() != (status.remoteDir ?? '') ||
            _password.isNotEmpty;

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final loaded = ref.watch(syncStatusProvider);
    if (!loaded.hasValue && !loaded.hasError) return BloomNativeProgress();
    final status = loaded.value ?? const SyncStatus();
    _seed(status);
    final width = nativeContentWidth(context);
    final labelWidth = [
      l10n.address,
      l10n.userName,
      l10n.password,
      l10n.remoteFolder,
    ].map((label) => nativeTextWidth(context, label)).reduce(math.max);
    BloomNativeNode field(
      String label,
      String value,
      ValueChanged<String> set, {
      String placeholder = '',
      bool secure = false,
      BloomNativeKeyboard keyboard = BloomNativeKeyboard.text,
      BloomNativeTextInputContentType? contentType,
    }) => nativeFieldRow(
      context,
      width: width,
      labelWidth: labelWidth,
      label: label,
      value: value,
      placeholder: placeholder,
      secure: secure,
      keyboard: keyboard,
      contentType: contentType,
      onChanged: _busy
          ? null
          : (value) => update(() {
              set(value);
              _message = null;
            }),
    );
    final hasUrl = _url.trim().isNotEmpty;
    return BloomNativeList(
      children: [
        if (status.configured) ...[
          _state(context, ref, status),
          BloomNativeSection(
            key: 'auto',
            children: [
              BloomNativeToggle(
                label: l10n.autoSync,
                value: status.enabled,
                onChanged: (value) => ref
                    .read(syncServiceProvider)
                    .store
                    .setEnabled(value)
                    .ignore(),
              ),
            ],
          ),
        ],
        BloomNativeSection(
          key: 'server',
          title: l10n.server,
          footer: l10n.serverNoteKeychain,
          children: [
            field(
              l10n.address,
              _url,
              (value) => _url = value,
              placeholder: 'https://dav.example.com/',
              keyboard: BloomNativeKeyboard.url,
              contentType: BloomNativeTextInputContentType.url,
            ),
            field(
              l10n.userName,
              _user,
              (value) => _user = value,
              contentType: BloomNativeTextInputContentType.username,
            ),
            field(
              l10n.password,
              _password,
              (value) => _password = value,
              // 不填就沿用已保存的密码（仅限同一服务器与用户名）。
              placeholder: status.configured ? '••••••••' : '',
              secure: true,
              contentType: BloomNativeTextInputContentType.password,
            ),
            field(l10n.remoteFolder, _dir, (value) => _dir = value),
          ],
        ),
        BloomNativeSection(
          key: 'actions',
          footer: l10n.syncScopeNote,
          children: [
            if (_dirty(status) || _action == _Action.save)
              ..._button(
                context,
                _Action.save,
                l10n.save,
                hasUrl ? () => _save(context, ref) : null,
              ),
            ..._button(
              context,
              _Action.test,
              l10n.testConnection,
              hasUrl ? () => _test(context, ref, status) : null,
            ),
            if (status.configured || _action == _Action.clear)
              ..._button(
                context,
                _Action.clear,
                l10n.deleteConfiguration,
                status.configured ? () => _clear(context, ref).ignore() : null,
              ),
          ],
        ),
        if (status.configured && status.pending.isNotEmpty)
          _pending(context, ref, status),
      ],
    );
  }

  /// 按钮；结果写在触发它的按钮下面一行。
  List<BloomNativeNode> _button(
    BuildContext context,
    _Action kind,
    String label,
    VoidCallback? onPressed,
  ) {
    final mine = _action == kind;
    return [
      BloomNativeButton(
        key: kind.name,
        label: label,
        style: BloomNativeButtonStyle.automatic,
        role: kind == _Action.clear
            ? BloomNativeButtonRole.destructive
            : BloomNativeButtonRole.normal,
        onPressed: _busy ? null : onPressed,
      ),
      if (mine && _busy)
        BloomNativeProgress(key: '${kind.name}-busy')
      else if (mine && _message != null)
        BloomNativeText(
          key: '${kind.name}-result',
          _message!,
          style: BloomNativeTextStyle.footnote,
          secondary: !_failed,
          color: _failed ? AppleColors.red.resolveFrom(context) : null,
        ),
    ];
  }

  BloomNativeNode _state(
    BuildContext context,
    WidgetRef ref,
    SyncStatus status,
  ) {
    final l10n = context.l10n;
    final running = ref.watch(syncRunningProvider).value ?? false;
    String time(int ms) =>
        friendlyTime(DateTime.fromMillisecondsSinceEpoch(ms), l10n);
    Future<void> sync() async {
      try {
        await ref.read(syncServiceProvider).sync();
      } on SyncException {
        // 错误显示在本组里。
      }
    }

    return BloomNativeSection(
      key: 'state',
      footer: l10n.autoSyncOnSentence,
      children: [
        nativeRowLabel(
          context,
          title: l10n.lastSync,
          value: switch (status.lastSyncAt) {
            final at? => time(at),
            null => l10n.neverSynced,
          },
        ),
        if (status.lastError case final error?)
          BloomNativeColumn(
            spacing: 2,
            children: [
              BloomNativeText(
                l10n.syncFailedReason(l10n.text(error)),
                color: AppleColors.red.resolveFrom(context),
              ),
              if (status.lastAttemptAt case final at?)
                BloomNativeText(
                  l10n.lastAttempt(time(at)),
                  style: BloomNativeTextStyle.footnote,
                  secondary: true,
                ),
            ],
          ),
        if (status.conditionalUnsupported)
          BloomNativeColumn(
            spacing: 2,
            children: [
              BloomNativeText(l10n.syncNoEtag),
              BloomNativeText(
                l10n.syncNoEtagNote,
                style: BloomNativeTextStyle.footnote,
                secondary: true,
              ),
            ],
          ),
        BloomNativeButton(
          key: 'sync',
          label: running ? l10n.syncing : l10n.syncNow,
          style: BloomNativeButtonStyle.automatic,
          onPressed: running ? null : () => sync().ignore(),
        ),
      ],
    );
  }

  BloomNativeNode _pending(
    BuildContext context,
    WidgetRef ref,
    SyncStatus status,
  ) {
    final l10n = context.l10n;
    final service = ref.read(syncServiceProvider);
    BloomNativeNode row(PendingSource p, String note, BloomNativeNode action) =>
        BloomNativeRow(
          key: '${p.name}/${p.version}',
          children: [
            BloomNativeColumn(
              spacing: 2,
              children: [
                BloomNativeText(p.name),
                BloomNativeText(
                  note,
                  style: BloomNativeTextStyle.footnote,
                  secondary: true,
                ),
              ],
            ),
            BloomNativeSpacer(),
            action,
          ],
        );
    return BloomNativeSection(
      key: 'pending',
      title: l10n.pendingSources,
      footer: l10n.pendingSourcesNote,
      children: [
        for (final p in status.pending)
          if (p.dismissed)
            row(
              p,
              l10n.ignoredVersion(p.version),
              BloomNativeButton(
                label: l10n.restore,
                style: BloomNativeButtonStyle.bordered,
                onPressed: () =>
                    service.dismissPending(p, dismissed: false).ignore(),
              ),
            )
          else
            row(
              p,
              l10n.updatesBadge(
                p.isUpdate ? l10n.update : l10n.newSource,
                p.version,
              ),
              BloomNativeRow(
                spacing: 8,
                children: [
                  BloomNativeButton(
                    label: l10n.ignore,
                    style: BloomNativeButtonStyle.bordered,
                    onPressed: () => service.dismissPending(p).ignore(),
                  ),
                  BloomNativeButton(
                    label: l10n.preview,
                    style: BloomNativeButtonStyle.borderedProminent,
                    onPressed: () =>
                        showPendingSourceDialog(context, p).ignore(),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
