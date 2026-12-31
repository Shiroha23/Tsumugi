import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../shared/sync/providers.dart';
import '../../../sources/registry/providers.dart';
import '../../sources/labels.dart';
import '../../sources/material_source_views.dart';
import '../../sources/native_source_preview.dart';
import '../../sources/source_permissions.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/app_text_l10n.dart';
import '../../../shared/source_error_text.dart';

/// 预览并确认安装同步来的源（architecture §4.6）：与本地导入一样展示名称、版本与将访问的主机；
/// 更新时同时列出新增主机与登录存储键，勾选一次即可确认（同 §4.4）。
Future<bool?> showPendingSourceDialog(
  BuildContext context,
  PendingSource pending,
) => showAppForm<bool>(
  context: context,
  barrierDismissible: false,
  sheet: true,
  builder: (_) => PendingSourceDialog(pending: pending),
);

class PendingSourceDialog extends ConsumerStatefulWidget {
  const PendingSourceDialog({super.key, required this.pending});

  final PendingSource pending;

  @override
  ConsumerState<PendingSourceDialog> createState() =>
      _PendingSourceDialogState();
}

class _PendingSourceDialogState extends ConsumerState<PendingSourceDialog> {
  ImportPreview? _preview;
  List<String>? _errors;
  bool _busy = true;
  bool _permissionsConfirmed = false;

  SyncService get _service => ref.read(syncServiceProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final preview = await _service.preparePending(widget.pending);
      if (mounted) setState(() => _preview = preview);
    } on SourceImportException catch (e) {
      if (mounted) {
        setState(
          () => _errors = [
            for (final message in e.messages) context.l10n.text(message),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errors = [errorText(e, context.l10n)]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _errors = null;
    });
    try {
      await _service.installPending(widget.pending, _preview!);
      if (mounted) Navigator.of(context).pop(true);
    } on SourceImportException catch (e) {
      if (mounted) {
        setState(
          () => _errors = [
            for (final message in e.messages) context.l10n.text(message),
          ],
        );
      }
    } catch (e) {
      if (mounted) setState(() => _errors = [errorText(e, context.l10n)]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _native(BuildContext context, {required bool canInstall}) {
    final l10n = context.l10n;
    final preview = _preview;
    final origin = widget.pending.originUrl ?? '';
    final update = widget.pending.isUpdate;
    return NativeSheet(
      title: update ? l10n.updateSyncedSource : l10n.installSyncedSource,
      cancelEnabled: !_busy,
      onCancel: () => Navigator.of(context).pop(false),
      dismissible: false,
      busy: _busy,
      action: (
        label: update ? l10n.update : l10n.install,
        onPressed: canInstall ? _install : null,
      ),
      children: [
        if (_errors case final errors?) nativeErrors(context, errors),
        BloomNativeSection(
          key: 'warning',
          children: [
            nativeNotice(context, l10n.pendingSourceWarning, error: false),
          ],
        ),
        if (preview != null) ...[
          ...nativeSourcePreview(
            context,
            preview,
            extra: [
              if (origin.isNotEmpty)
                (l10n.origin, l10n.syncedOriginUnverified(origin)),
            ],
          ),
          if (preview.needsPermissionConfirmation)
            BloomNativeSection(
              key: 'confirm',
              children: [
                BloomNativeToggle(
                  label: _confirmLabel(preview),
                  value: _permissionsConfirmed,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _permissionsConfirmed = v),
                ),
              ],
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final canInstall =
        preview != null &&
        !_busy &&
        (!preview.needsPermissionConfirmation || _permissionsConfirmed);
    if (ref.watch(nativeShellProvider)) {
      return _native(context, canInstall: canInstall);
    }
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    return AppDialog<bool>(
      sheet: true,
      subtitle: Text(context.l10n.pendingSourceWarning),
      title: Text(
        widget.pending.isUpdate
            ? context.l10n.updateSyncedSource
            : context.l10n.installSyncedSource,
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview == null && _busy)
              const Center(child: AppProgressRing()),
            if (preview != null && material)
              ..._materialBody(preview)
            else if (preview != null)
              ..._previewBody(preview),
            if (_errors case final errors?) ...[
              const SizedBox(height: 12),
              _ErrorBox(errors),
            ],
          ],
        ),
      ),
      actions: [
        AppDialogAction<bool>(
          onPressed: _busy ? null : () => false,
          label: context.l10n.cancel,
        ),
        AppDialogAction<bool>.stayOpen(
          isDefault: true,
          onPressed: canInstall ? _install : null,
          label: widget.pending.isUpdate
              ? context.l10n.update
              : context.l10n.install,
        ),
      ],
    );
  }

  List<Widget> _materialBody(ImportPreview p) {
    final origin = widget.pending.originUrl;
    return [
      MaterialSourcePreview(
        p,
        origin: origin == null || origin.isEmpty
            ? null
            : context.l10n.syncedOriginUnverified(origin),
      ),
      if (p.needsPermissionConfirmation) ...[
        const SizedBox(height: 10),
        AppSettingsGroup(children: [_confirmTile(p)]),
      ],
    ];
  }

  Widget _confirmTile(ImportPreview p) => AppSwitchTile(
    contentPadding: EdgeInsets.zero,
    value: _permissionsConfirmed,
    onChanged: _busy ? null : (v) => setState(() => _permissionsConfirmed = v),
    title: Text(_confirmLabel(p)),
  );

  String _confirmLabel(ImportPreview p) => p.newLoginStorageKeys.isEmpty
      ? context.l10n.allowNewHosts(p.newHosts.length)
      : p.newHosts.isEmpty
      ? context.l10n.allowNewStorageKeys
      : context.l10n.allowNewHostsAndKeys;

  List<Widget> _previewBody(ImportPreview p) {
    final added = p.newHosts.toSet();
    final theme = Theme.of(context);
    final m = p.manifest;
    final version = p.existing == null
        ? m.version
        : '${p.existing!.version} → ${m.version}';
    final origin = widget.pending.originUrl;
    return [
      Text(context.l10n.pendingSourceWarning, style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Row(
        children: [
          AppIcon(m.type.icon, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(m.name, style: theme.textTheme.titleLarge)),
        ],
      ),
      const SizedBox(height: 8),
      _Row(context.l10n.type, m.type.label(context.l10n)),
      _Row(context.l10n.version, version),
      _Row(context.l10n.engine, m.engine.label(context.l10n)),
      _Row('ID', m.id),
      if (origin != null && origin.isNotEmpty)
        _Row(context.l10n.origin, context.l10n.syncedOriginUnverified(origin)),
      const SizedBox(height: 12),
      Text(context.l10n.hostsToAccess, style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final host in p.hosts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              AppIcon(
                added.contains(host) ? Icons.new_releases : Icons.public,
                size: 16,
                color: added.contains(host)
                    ? theme.colorScheme.error
                    : theme.colorScheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppSelectableText(
                  added.contains(host) ? context.l10n.newItem(host) : host,
                  style: added.contains(host)
                      ? TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.bold,
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ...loginStorageKeyPreview(context, p),
      if (p.needsPermissionConfirmation) _confirmTile(p),
      for (final w in p.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(context.l10n.text(w), style: theme.textTheme.bodySmall),
        ),
    ];
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 56,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: AppSelectableText(value)),
      ],
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.messages);

  final List<String> messages;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in messages)
            Text(m, style: TextStyle(color: scheme.onErrorContainer)),
        ],
      ),
    );
  }
}
