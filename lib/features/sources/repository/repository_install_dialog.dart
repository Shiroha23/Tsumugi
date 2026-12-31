import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/ui/adaptive/adaptive.dart';
import '../../../shared/ui/native/native_sheet.dart';
import '../../../shared/ui/native/native_ui.dart';
import '../../../shared/ui/platform_style.dart';
import '../../../sources/registry/providers.dart';
import '../../../sources/repository/providers.dart';
import '../labels.dart';
import '../material_source_views.dart';
import '../native_source_preview.dart';
import '../source_message_box.dart';
import '../source_permissions.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/app_text_l10n.dart';
import '../../../shared/source_error_text.dart';

/// 从仓库安装 / 更新一个源的结果。
enum RepositoryInstallResult {
  /// 已安装或更新。
  installed,

  /// 用户取消（“全部更新”中为跳过这一个）。
  skipped,

  /// “全部更新”中用户选择停止。
  stopped,
}

/// 下载并校验清单 → 预览（访问的主机；更新时新增的主机单独高亮）→ 安装。
///
/// 新增主机或登录存储键时，点「更新」后在同一个对话框中再次确认（architecture §4.4）。
/// [batch] 为「全部更新」中的第 [position] 个，此时额外提供「停止」。
Future<RepositoryInstallResult> showRepositoryInstallDialog(
  BuildContext context, {
  required SubscribedRepository repository,
  required RepositoryEntry entry,
  String? position,
}) async =>
    await showAppForm<RepositoryInstallResult>(
      context: context,
      barrierDismissible: false,
      sheet: true,
      builder: (_) => RepositoryInstallDialog(
        repository: repository,
        entry: entry,
        position: position,
      ),
    ) ??
    RepositoryInstallResult.skipped;

class RepositoryInstallDialog extends ConsumerStatefulWidget {
  const RepositoryInstallDialog({
    super.key,
    required this.repository,
    required this.entry,
    this.position,
  });

  final SubscribedRepository repository;
  final RepositoryEntry entry;
  final String? position;

  @override
  ConsumerState<RepositoryInstallDialog> createState() =>
      _RepositoryInstallDialogState();
}

class _RepositoryInstallDialogState
    extends ConsumerState<RepositoryInstallDialog> {
  ImportPreview? _preview;
  List<String>? _errors;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final preview = await ref
          .read(repositoryServiceProvider)
          .prepareInstall(widget.repository, widget.entry);
      if (mounted) setState(() => _preview = preview);
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _errors = [context.l10n.text(e.message)]);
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
    final preview = _preview!;
    if (!await confirmNewSourcePermissions(context, preview) || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _errors = null;
    });
    try {
      await ref.read(sourceRegistryProvider).install(preview);
      if (mounted) Navigator.of(context).pop(RepositoryInstallResult.installed);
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

  Widget _native(BuildContext context) {
    final l10n = context.l10n;
    final preview = _preview;
    final upgrade = preview?.existing != null;
    final title = upgrade ? l10n.updateSource : l10n.installSource;
    final batch = widget.position != null;
    void close(RepositoryInstallResult result) =>
        Navigator.of(context).pop(result);
    return NativeSheet(
      title: batch ? l10n.titleWithPosition(title, widget.position!) : title,
      cancelLabel: batch ? l10n.skip : null,
      cancelEnabled: !_busy,
      onCancel: () => close(RepositoryInstallResult.skipped),
      dismissible: false,
      busy: _busy,
      action: preview == null
          ? null
          : (label: upgrade ? l10n.update : l10n.install, onPressed: _install),
      children: [
        if (_errors case final errors?) nativeErrors(context, errors),
        if (preview != null) ...[
          if (preview.needsPermissionConfirmation)
            BloomNativeSection(
              key: 'confirm',
              children: [
                nativeNotice(
                  context,
                  l10n.confirmNewPermissionsNote,
                  error: true,
                ),
              ],
            ),
          ...nativeSourcePreview(
            context,
            preview,
            extra: [
              (l10n.repository, widget.repository.name),
              (l10n.manifest, widget.entry.url.toString()),
            ],
          ),
        ],
        if (batch)
          BloomNativeSection(
            key: 'stop',
            children: [
              BloomNativeButton(
                label: l10n.stop,
                style: BloomNativeButtonStyle.automatic,
                onPressed: _busy
                    ? null
                    : () => close(RepositoryInstallResult.stopped),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(nativeShellProvider)) return _native(context);
    final preview = _preview;
    final upgrade = preview?.existing != null;
    final title = upgrade
        ? context.l10n.updateSource
        : context.l10n.installSource;
    final material = AppPlatformStyle.of(context) == AppPlatformStyle.material;
    return AppDialog<RepositoryInstallResult>(
      sheet: true,
      subtitle: Text(context.l10n.fromRepository(widget.repository.name)),
      title: Text(
        widget.position == null
            ? title
            : context.l10n.titleWithPosition(title, widget.position!),
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (preview != null && material) ...[
              MaterialSourcePreview(
                preview,
                origin: widget.entry.url.toString(),
              ),
              if (preview.needsPermissionConfirmation) ...[
                const SizedBox(height: 10),
                SourceMessageBox(
                  messages: [context.l10n.confirmNewPermissionsNote],
                  error: true,
                ),
              ],
            ] else if (preview != null)
              ..._previewBody(preview)
            else if (_busy)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: AppProgressRing()),
              ),
            if (_errors case final errors?) ...[
              const SizedBox(height: 12),
              SourceMessageBox(messages: errors, error: true),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.position != null)
          AppDialogAction<RepositoryInstallResult>(
            onPressed: _busy ? null : () => RepositoryInstallResult.stopped,
            label: context.l10n.stop,
          ),
        AppDialogAction<RepositoryInstallResult>(
          onPressed: _busy ? null : () => RepositoryInstallResult.skipped,
          label: widget.position == null
              ? context.l10n.cancel
              : context.l10n.skip,
        ),
        if (preview != null)
          AppDialogAction<RepositoryInstallResult>.stayOpen(
            isDefault: true,
            onPressed: _busy ? null : _install,
            label: upgrade ? context.l10n.update : context.l10n.install,
          ),
      ],
    );
  }

  List<Widget> _previewBody(ImportPreview p) {
    final m = p.manifest;
    final theme = Theme.of(context);
    final newHosts = p.newHosts.toSet();
    final version = p.existing == null
        ? m.version
        : '${p.existing!.version} → ${m.version}';
    return [
      Row(
        children: [
          AppIcon(m.type.icon, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(m.name, style: theme.textTheme.titleLarge)),
          if (m.nsfw) const RepositoryBadge('NSFW'),
        ],
      ),
      if (m.description case final d? when d.trim().isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(d),
      ],
      const SizedBox(height: 12),
      _InfoRow(context.l10n.type, m.type.label(context.l10n)),
      _InfoRow(context.l10n.version, version),
      _InfoRow(context.l10n.engine, m.engine.label(context.l10n)),
      _InfoRow('ID', m.id),
      if (m.author case final a?) _InfoRow(context.l10n.author, a),
      if (m.lang case final l?) _InfoRow(context.l10n.language, l),
      _InfoRow(context.l10n.repository, widget.repository.name),
      _InfoRow(context.l10n.manifest, widget.entry.url.toString()),
      const SizedBox(height: 12),
      Text(context.l10n.hostsToAccess, style: theme.textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final host in p.hosts)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              AppIcon(
                newHosts.contains(host) ? Icons.add_circle : Icons.public,
                size: 16,
                color: newHosts.contains(host)
                    ? theme.colorScheme.error
                    : theme.colorScheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppSelectableText(
                  host,
                  style: newHosts.contains(host)
                      ? TextStyle(
                          color: theme.colorScheme.error,
                          fontWeight: FontWeight.bold,
                        )
                      : null,
                ),
              ),
              if (newHosts.contains(host))
                RepositoryBadge(context.l10n.newBadge),
            ],
          ),
        ),
      ...loginStorageKeyPreview(context, p),
      if (p.needsPermissionConfirmation) ...[
        const SizedBox(height: 12),
        SourceMessageBox(
          messages: [context.l10n.confirmNewPermissionsNote],
          error: true,
        ),
      ],
      if (p.warnings.isNotEmpty) ...[
        const SizedBox(height: 12),
        SourceMessageBox(
          messages: [for (final w in p.warnings) context.l10n.text(w)],
          error: false,
        ),
      ],
    ];
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(child: AppSelectableText(value)),
        ],
      ),
    );
  }
}

class RepositoryBadge extends StatelessWidget {
  const RepositoryBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: scheme.onErrorContainer),
      ),
    );
  }
}
