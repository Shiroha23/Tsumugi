import 'package:fluent_ui/fluent_ui.dart' as f;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/sync/providers.dart';
import '../../../shared/sync/webdav_client.dart';
import '../../../shared/theme/app_tokens.dart';
import '../../../shared/theme/cupertino_tokens.dart';
import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/cupertino_grouped_page.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/ui/fluent_layout.dart';
import '../../../shared/ui/friendly_time.dart';
import '../fluent_settings_page.dart';
import '../material_settings_page.dart';
import 'pending_source_dialog.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/app_text_l10n.dart';

/// 设置 → WebDAV 同步（architecture §4.6）：服务器配置、立即同步、自动同步开关、最近的错误、待安装的源。
class SyncSettingsPage extends ConsumerWidget {
  const SyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.fluent) {
      return FluentSettingsPage(
        section: context.l10n.webdavSync,
        children: [
          if (status.configured) _SyncControls(status: status),
          f.Card(
            borderRadius: BorderRadius.circular(4),
            padding: EdgeInsets.zero,
            child: _ServerForm(status: status),
          ),
          if (status.configured && status.pending.isNotEmpty)
            _PendingSources(status: status),
          const _Notice(),
        ],
      );
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return MaterialSettingsPage(
        title: context.l10n.webdavSync,
        children: [
          // 放在同一项里：首次保存后上方多出状态卡片，列表按序号对应子项，
          // 分开放会重建表单，丢掉「已保存」。
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (status.configured) _MaterialSyncStatus(status: status),
              _ServerForm(key: const ValueKey('form'), status: status),
            ],
          ),
          if (status.configured && status.pending.isNotEmpty)
            _PendingSources(status: status),
          const _Notice(),
        ],
      );
    }
    return CupertinoGroupedPage(
      title: context.l10n.webdavSync,
      top: status.configured ? CupertinoGroup.gap : CupertinoGroup.titledGap,
      gap: CupertinoGroup.titledGap,
      children: [
        if (status.configured)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: CupertinoGroup.footerGap,
            children: [
              _CupertinoSyncStatus(status: status),
              CupertinoGroup(
                children: [
                  AppSwitchTile(
                    title: Text(context.l10n.autoSync),
                    value: status.enabled,
                    onChanged: (v) =>
                        ref.read(syncServiceProvider).store.setEnabled(v),
                  ),
                ],
              ),
            ],
          ),
        // 首次保存后上方多出几组，有 key 才能留住表单的状态。
        _ServerForm(key: const ValueKey('form'), status: status),
        if (status.configured && status.pending.isNotEmpty)
          _PendingSources(status: status),
      ],
    );
  }
}

enum _FormAction { test, save, clear }

class _ServerForm extends ConsumerStatefulWidget {
  const _ServerForm({super.key, required this.status});

  final SyncStatus status;

  @override
  ConsumerState<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends ConsumerState<_ServerForm> {
  late final _url = TextEditingController(text: widget.status.serverUrl);
  late final _user = TextEditingController(text: widget.status.username);
  final _password = TextEditingController();
  late final _dir = TextEditingController(
    text: widget.status.configured ? widget.status.remoteDir : defaultRemoteDir,
  );
  bool _busy = false;
  String? _message;
  final _messageKey = GlobalKey();
  bool _messageIsError = false;
  _FormAction? _action;
  bool get _testingConnection => _action == _FormAction.test;
  bool _seeded = false;

  @override
  void didUpdateWidget(_ServerForm old) {
    super.didUpdateWidget(old);
    // 状态首次从数据库读到时填入表单（页面打开时 stream 可能还没有值）。
    if (!_seeded && widget.status.configured && _url.text.isEmpty) {
      _seeded = true;
      _url.text = widget.status.serverUrl ?? '';
      _user.text = widget.status.username ?? '';
      _dir.text = widget.status.remoteDir ?? '';
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _dir.dispose();
    super.dispose();
  }

  SyncService get _service => ref.read(syncServiceProvider);

  Future<void> _run(_FormAction kind, Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
      _action = kind;
    });
    try {
      final ok = await action();
      if (mounted) {
        setState(() {
          _message = ok;
          _messageIsError = false;
        });
      }
    } on SyncException catch (e) {
      if (mounted) {
        setState(() {
          _message = context.l10n.text(e.message);
          _messageIsError = true;
        });
      }
    } catch (e) {
      // 例如系统安全存储读写失败（PlatformException）。
      if (mounted) {
        setState(() {
          _message = context.l10n.operationFailed(e);
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
          _revealMessage();
        }
      }
    }
  }

  /// 首次保存后上方多出的状态卡片会把提示推到屏幕外。
  void _revealMessage() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final message = _messageKey.currentContext;
    if (message == null) return;
    Scrollable.ensureVisible(
      message,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  });

  /// 表单中的配置；密码留空且已有配置时沿用已保存的密码。
  Future<WebDavConfig> _formConfig() async {
    var password = _password.text;
    // 已保存的密码只用于同一服务器与用户名，不发给新填的主机。
    if (password.isEmpty &&
        sameCredentialScope(
          widget.status.serverUrl,
          widget.status.username,
          parseServerUrl(_url.text),
          _user.text.trim(),
        )) {
      password = await ref.read(credentialStoreProvider).readPassword() ?? '';
    }
    return WebDavConfig(
      serverUrl: _url.text,
      username: _user.text.trim(),
      password: password,
      remoteDir: _dir.text,
    );
  }

  void _test() => _run(_FormAction.test, () async {
    final l10n = context.l10n;
    await _service.testConnection(await _formConfig());
    return l10n.connectionOk;
  });

  void _save() => _run(_FormAction.save, () async {
    final l10n = context.l10n;
    await _service.configure(
      serverUrl: _url.text,
      username: _user.text.trim(),
      remoteDir: _dir.text,
      password: _password.text.isEmpty ? null : _password.text,
    );
    _password.clear();
    final saved = parseServerUrl(_url.text).toString();
    _url.text = saved;
    _dir.text = formatRemoteDir(parseRemoteDir(_dir.text));
    return l10n.saved;
  });

  Future<void> _clear() async {
    final l10n = context.l10n;
    final cupertino =
        AppPlatformStyle.of(context) == AppPlatformStyle.cupertino;
    final ok = await showAppDialog<bool>(
      context: context,
      title: Text(
        cupertino
            ? context.l10n.deleteWebdavQuestion
            : context.l10n.deleteSyncQuestion,
      ),
      content: Text(
        cupertino
            ? context.l10n.deleteSyncNoteKeychain
            : context.l10n.deleteSyncNote,
      ),
      actions: [
        AppDialogAction(label: context.l10n.cancel, onPressed: () => false),
        AppDialogAction(
          label: AppPlatformStyle.of(context) == AppPlatformStyle.fluent
              ? context.l10n.deleteConfiguration
              : context.l10n.delete,
          onPressed: () => true,
          isDestructive: true,
        ),
      ],
    );
    if (ok != true) return;
    await _run(_FormAction.clear, () async {
      await _service.clearConfig();
      _url.clear();
      _user.clear();
      _password.clear();
      _dir.text = defaultRemoteDir;
      return l10n.syncConfigurationDeleted;
    });
  }

  /// 表单与已保存的配置不同，需要保存。
  bool get _dirty {
    final status = widget.status;
    if (!status.configured) return _url.text.trim().isNotEmpty;
    return _url.text.trim() != (status.serverUrl ?? '') ||
        _user.text.trim() != (status.username ?? '') ||
        _dir.text.trim() != (status.remoteDir ?? '') ||
        _password.text.isNotEmpty;
  }

  /// iOS：「服务器」分组与下面的操作（ios.md §5.14）。结果显示在触发它的那一行。
  Widget _cupertino(BuildContext context) {
    final configured = widget.status.configured;
    final accent = AppColors.of(context).accent;
    final red = AppleColors.red.resolveFrom(context);
    void edited(String _) => setState(() => _message = null);
    CupertinoGroupRow action(
      _FormAction kind,
      String label,
      Color color,
      VoidCallback onTap,
    ) {
      final mine = _action == kind;
      // 没有地址时不能测试与保存（HIG「Entering data」）。
      final enabled =
          !_busy && (kind == _FormAction.clear || _url.text.trim().isNotEmpty);
      final error = mine && !_busy && _messageIsError ? _message : null;
      return CupertinoGroupRow(
        title: Text(label, style: enabled ? TextStyle(color: color) : null),
        subtitle: error == null
            ? null
            : Semantics(
                liveRegion: true,
                child: Text(error, style: TextStyle(color: red)),
              ),
        value: mine && !_busy && error == null ? _message : null,
        trailing: mine && _busy
            ? const SizedBox.square(
                dimension: 20,
                child: AppProgressRing(strokeWidth: 2),
              )
            : null,
        enabled: enabled,
        onTap: onTap,
      );
    }

    final showSave =
        _dirty || (_action == _FormAction.save && (_busy || _message != null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: CupertinoGroup.footerGap,
      children: [
        CupertinoGroup(
          title: context.l10n.server,
          footer: context.l10n.serverNoteKeychain,
          children: [
            CupertinoFieldRow(
              key: const ValueKey('sync-url'),
              label: context.l10n.address,
              controller: _url,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              placeholder: 'https://dav.example.com/',
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-user'),
              label: context.l10n.userName,
              controller: _user,
              enabled: !_busy,
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-password'),
              label: context.l10n.password,
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              // 不填就沿用已保存的密码（仅限同一服务器与用户名）。
              placeholder: configured ? '••••••••' : null,
              onChanged: edited,
            ),
            CupertinoFieldRow(
              key: const ValueKey('sync-dir'),
              label: context.l10n.remoteFolder,
              controller: _dir,
              enabled: !_busy,
              onChanged: edited,
            ),
          ],
        ),
        CupertinoGroup(
          footer: context.l10n.syncScopeNote,
          children: [
            if (showSave)
              action(_FormAction.save, context.l10n.save, accent, _save),
            action(
              _FormAction.test,
              context.l10n.testConnection,
              accent,
              _test,
            ),
            if (configured)
              action(
                _FormAction.clear,
                context.l10n.deleteConfiguration,
                red,
                _clear,
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return _cupertino(context);
    }
    final theme = Theme.of(context);
    final configured = widget.status.configured;
    final fluent = AppPlatformStyle.of(context) == AppPlatformStyle.fluent;
    final connectionMessage = fluent && _testingConnection ? _message : null;
    Widget field(String label, AppTextField input) {
      if (!fluent) return input;
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400) return input;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: SizedBox(width: 100, child: Text(label)),
              ),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Semantics(
                    label: label,
                    child: AppTextField(
                      key: input.key,
                      controller: input.controller,
                      enabled: input.enabled,
                      keyboardType: input.keyboardType,
                      obscureText: input.obscureText,
                      hintText: input.hintText,
                      helperText: input.helperText,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    // 安卓的页面已带左右边距，字段间距 10（画板 A1-17）。
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final gap = SizedBox(height: material ? 10 : 12);
    return Padding(
      padding: material
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (material)
            AppGroupTitle(
              context.l10n.server,
              padding: EdgeInsets.fromLTRB(4, 14, 4, 10),
            )
          else ...[
            Text(context.l10n.server, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
          ],
          field(
            context.l10n.webdavAddress,
            AppTextField(
              key: const ValueKey('sync-url'),
              controller: _url,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              labelText: context.l10n.webdavAddress,
              hintText: 'https://dav.example.com/remote.php/dav/files/me/',
              helperText: context.l10n.httpsOnly,
            ),
          ),
          gap,
          field(
            context.l10n.userName,
            AppTextField(
              key: const ValueKey('sync-user'),
              controller: _user,
              enabled: !_busy,
              labelText: context.l10n.userName,
            ),
          ),
          gap,
          field(
            context.l10n.password,
            AppTextField(
              key: const ValueKey('sync-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              labelText: context.l10n.password,
              helperText: configured
                  ? context.l10n.passwordKeepHint
                  : context.l10n.passwordSecureHint,
            ),
          ),
          gap,
          field(
            context.l10n.remoteFolder,
            AppTextField(
              key: const ValueKey('sync-dir'),
              controller: _dir,
              enabled: !_busy,
              labelText: context.l10n.remoteFolder,
            ),
          ),
          gap,
          if (material)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    AppButton(
                      variant: AppButtonVariant.outlined,
                      onPressed: _busy ? null : _test,
                      child: Text(context.l10n.testConnection),
                    ),
                    AppButton(
                      onPressed: _busy ? null : _save,
                      child: Text(context.l10n.save),
                    ),
                  ],
                ),
                if (configured)
                  AppButton(
                    variant: AppButtonVariant.dangerText,
                    onPressed: _busy ? null : _clear,
                    child: Text(context.l10n.deleteConfiguration),
                  ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: _busy ? null : _test,
                  icon: _busy && _testingConnection
                      ? const SizedBox.square(
                          dimension: 16,
                          child: AppProgressRing(strokeWidth: 2),
                        )
                      : null,
                  child: Text(context.l10n.testConnection),
                ),
                AppButton(
                  onPressed: _busy ? null : _save,
                  child: Text(context.l10n.save),
                ),
                if (configured)
                  AppButton(
                    variant: AppButtonVariant.dangerText,
                    onPressed: _busy ? null : _clear,
                    child: Text(context.l10n.deleteConfiguration),
                  ),
                if (connectionMessage != null)
                  Builder(
                    builder: (context) {
                      final theme = f.FluentTheme.of(context);
                      final color = _messageIsError
                          ? theme.resources.systemFillColorCritical
                          : theme.resources.systemFillColorSuccess;
                      return Semantics(
                        liveRegion: true,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            Icon(
                              _messageIsError
                                  ? f.WindowsIcons.error
                                  : f.WindowsIcons.check_mark,
                              color: color,
                              size: 16,
                            ),
                            Flexible(
                              child: Text(
                                connectionMessage,
                                style: theme.typography.caption?.copyWith(
                                  color: color,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          if (_message case final m? when connectionMessage == null) ...[
            const SizedBox(height: 8),
            Semantics(
              key: _messageKey,
              liveRegion: material,
              child: Text(
                m,
                style: TextStyle(
                  color: _messageIsError
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _formatTime(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 安卓的同步状态（画板 A1-17）：状态卡片、出错说明与「自动同步」开关。
class _MaterialSyncStatus extends ConsumerWidget {
  const _MaterialSyncStatus({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在下方的卡片里。
      }
    }

    final when = context.l10n.autoSyncHint;
    final last = status.lastSyncAt;
    final attempt = status.lastAttemptAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AppInfoCard(
          icon: Icons.sync,
          title: last == null
              ? context.l10n.neverSynced
              : context.l10n.lastSyncAt(
                  friendlyTime(
                    DateTime.fromMillisecondsSinceEpoch(last),
                    context.l10n,
                  ),
                ),
          message: status.enabled
              ? context.l10n.autoSyncOnNote(when)
              : context.l10n.autoSyncOffNote,
          actions: [
            AppButton(
              onPressed: running ? null : sync,
              child: Text(
                running ? context.l10n.syncing : context.l10n.syncNow,
              ),
            ),
          ],
        ),
        if (status.lastError case final error?)
          AppInfoCard(
            error: true,
            icon: Icons.error_outline,
            title: context.l10n.syncFailed,
            message: [
              context.l10n.text(error),
              if (attempt != null)
                context.l10n.lastAttempt(
                  friendlyTime(
                    DateTime.fromMillisecondsSinceEpoch(attempt),
                    context.l10n,
                  ),
                ),
            ].join('\n'),
          ),
        if (status.conditionalUnsupported)
          AppInfoCard(
            icon: Icons.warning_amber,
            title: context.l10n.syncNoEtag,
            message: context.l10n.syncNoEtagNote,
          ),
        AppSettingsGroup(
          children: [
            AppSwitchTile(
              title: Text(context.l10n.autoSync),
              subtitle: Text(when),
              value: status.enabled,
              onChanged: (v) => service.store.setEnabled(v),
            ),
          ],
        ),
      ],
    );
  }
}

/// iOS 的同步状态：上次同步的时间、「立即同步」与最近的错误。
class _CupertinoSyncStatus extends ConsumerWidget {
  const _CupertinoSyncStatus({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在本组里。
      }
    }

    String time(int ms) =>
        friendlyTime(DateTime.fromMillisecondsSinceEpoch(ms), context.l10n);
    return CupertinoGroup(
      footer: context.l10n.autoSyncOnSentence,
      children: [
        CupertinoGroupRow(
          title: Text(context.l10n.lastSync),
          value: switch (status.lastSyncAt) {
            final at? => time(at),
            null => context.l10n.neverSynced,
          },
        ),
        if (status.lastError case final error?)
          CupertinoGroupRow(
            title: Text(
              context.l10n.syncFailedReason(context.l10n.text(error)),
              style: AppTypography.of(context).body
                  .copyWith(color: AppleColors.red.resolveFrom(context)),
            ),
            subtitle: switch (status.lastAttemptAt) {
              final at? => Text(context.l10n.lastAttempt(time(at))),
              null => null,
            },
          ),
        if (status.conditionalUnsupported)
          CupertinoGroupRow(
            title: Text(
              context.l10n.syncNoEtag,
              style: AppTypography.of(context).body,
            ),
            subtitle: Text(context.l10n.syncNoEtagNote),
          ),
        CupertinoGroupRow(
          title: Text(
            running ? context.l10n.syncing : context.l10n.syncNow,
            style: TextStyle(color: AppColors.of(context).accent),
          ),
          enabled: !running,
          onTap: sync,
        ),
      ],
    );
  }
}

/// Windows 的同步状态与「自动同步」开关。
class _SyncControls extends ConsumerWidget {
  const _SyncControls({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final running = ref.watch(syncRunningProvider).value ?? false;
    final service = ref.read(syncServiceProvider);
    Future<void> sync() async {
      try {
        await service.sync();
      } on SyncException {
        // 错误显示在下方。
      }
    }

    final syncLabel = status.lastSyncAt == null
        ? context.l10n.neverSynced
        : _formatTime(status.lastSyncAt!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        FluentCardRow(
          leading: const SizedBox(width: 20, child: Icon(Icons.sync, size: 16)),
          title: Text(context.l10n.lastSyncAt(syncLabel)),
          subtitle: Text(
            status.enabled ? context.l10n.autoSyncOn : context.l10n.autoSyncOff,
          ),
          trailing: AppButton(
            onPressed: running ? null : sync,
            child: running
                ? const SizedBox.square(
                    dimension: 16,
                    child: AppProgressRing(strokeWidth: 2),
                  )
                : Text(context.l10n.syncNow),
          ),
        ),
        AppSwitchTile(
          settingIcon: Icons.sync,
          title: Text(context.l10n.autoSync),
          subtitle: Text(context.l10n.autoSyncHint),
          value: status.enabled,
          onChanged: (v) => service.store.setEnabled(v),
        ),
        if (status.lastError case final error?)
          AppListTile(
            setting: true,
            leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
            title: Text(
              context.l10n.text(error),
              style: TextStyle(color: theme.colorScheme.error),
            ),
            subtitle: status.lastAttemptAt == null
                ? null
                : Text(
                    context.l10n.lastAttempt(
                      _formatTime(status.lastAttemptAt!),
                    ),
                  ),
          ),
        if (status.conditionalUnsupported)
          AppListTile(
            setting: true,
            leading: Icon(Icons.warning_amber),
            title: Text(context.l10n.syncNoEtag),
            subtitle: Text(context.l10n.syncNoEtagNote),
          ),
      ],
    );
  }
}

class _PendingSources extends ConsumerWidget {
  const _PendingSources({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final service = ref.read(syncServiceProvider);
    final active = status.pending.where((p) => !p.dismissed).toList();
    final dismissed = status.pending.where((p) => p.dismissed).toList();
    if (AppPlatformStyle.of(context) == AppPlatformStyle.material) {
      return _material(context, service, active, dismissed);
    }
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      return CupertinoGroup(
        title: context.l10n.pendingSources,
        footer: context.l10n.pendingSourcesNote,
        children: [
          for (final p in active)
            CupertinoGroupRow(
              title: Text(p.name),
              subtitle: Text(
                context.l10n.updatesBadge(
                  p.isUpdate ? context.l10n.update : context.l10n.newSource,
                  p.version,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  CupertinoActionButton(
                    label: context.l10n.ignore,
                    onPressed: () => service.dismissPending(p),
                  ),
                  CupertinoActionButton(
                    style: CupertinoActionStyle.tinted,
                    label: context.l10n.preview,
                    onPressed: () => showPendingSourceDialog(context, p),
                  ),
                ],
              ),
            ),
          for (final p in dismissed)
            CupertinoGroupRow(
              title: Text(p.name),
              subtitle: Text(context.l10n.ignoredVersion(p.version)),
              trailing: CupertinoActionButton(
                label: context.l10n.restore,
                onPressed: () => service.dismissPending(p, dismissed: false),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            context.l10n.pendingSources,
            style: theme.textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            context.l10n.pendingSourcesNote,
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final p in active)
          AppListTile(
            setting: true,
            leading: const Icon(Icons.extension_outlined),
            title: Text(p.name),
            subtitle: Text(
              context.l10n.updatesBadge(
                p.isUpdate ? context.l10n.update : context.l10n.newSource,
                p.version,
              ),
            ),
            trailing: Wrap(
              spacing: 4,
              children: [
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => service.dismissPending(p),
                  child: Text(context.l10n.ignore),
                ),
                AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: () => showPendingSourceDialog(context, p),
                  child: Text(context.l10n.preview),
                ),
              ],
            ),
          ),
        for (final p in dismissed)
          AppListTile(
            setting: true,
            leading: const Icon(Icons.extension_outlined),
            enabled: false,
            title: Text(p.name),
            subtitle: Text(context.l10n.ignoredVersion(p.version)),
            trailing: AppButton(
              variant: AppButtonVariant.text,
              onPressed: () => service.dismissPending(p, dismissed: false),
              child: Text(context.l10n.restore),
            ),
          ),
      ],
    );
  }

  Widget _material(
    BuildContext context,
    SyncService service,
    List<PendingSource> active,
    List<PendingSource> dismissed,
  ) {
    Widget row(PendingSource p, String subtitle, List<Widget> buttons) =>
        AppListTile(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          title: Text(p.name),
          subtitle: Text(subtitle, style: AppTypography.of(context).supporting),
          trailing: Wrap(spacing: 4, children: buttons),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppGroupTitle(context.l10n.pendingSources),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            context.l10n.pendingSourcesNote,
            style: _noteStyle(context),
          ),
        ),
        AppSettingsGroup(
          children: [
            for (final p in active)
              row(
                p,
                context.l10n.updatesBadge(
                  p.isUpdate ? context.l10n.update : context.l10n.newSource,
                  p.version,
                ),
                [
                  AppButton(
                    variant: AppButtonVariant.text,
                    onPressed: () => service.dismissPending(p),
                    child: Text(context.l10n.ignore),
                  ),
                  AppButton(
                    variant: AppButtonVariant.secondary,
                    onPressed: () => showPendingSourceDialog(context, p),
                    child: Text(context.l10n.preview),
                  ),
                ],
              ),
            for (final p in dismissed)
              row(p, context.l10n.ignoredVersion(p.version), [
                AppButton(
                  variant: AppButtonVariant.text,
                  onPressed: () => service.dismissPending(p, dismissed: false),
                  child: Text(context.l10n.restore),
                ),
              ]),
          ],
        ),
      ],
    );
  }
}

/// 说明文字（安卓：13、行高 1.5）。
TextStyle _noteStyle(BuildContext context) =>
    AppTypography.of(context).supporting.copyWith(height: 1.5);

class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) {
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    final style = material
        ? _noteStyle(context)
        : Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: material
          ? const EdgeInsets.only(top: 10)
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.syncIncludes, style: style),
          const SizedBox(height: 4),
          Text(context.l10n.syncExcludes, style: style),
          const SizedBox(height: 4),
          Text(context.l10n.syncFileNote, style: style),
        ],
      ),
    );
  }
}
