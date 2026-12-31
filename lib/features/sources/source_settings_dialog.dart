import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/cupertino_tokens.dart';
import '../../shared/ui/adaptive/adaptive.dart';
import '../../shared/ui/native/native_sheet.dart';
import '../../shared/ui/native/native_ui.dart';
import '../../shared/ui/platform_style.dart';
import '../../sources/model/manifest.dart';
import '../../sources/model/source_settings.dart';
import '../../sources/registry/providers.dart';
import '../../l10n/l10n.dart';

/// 源菜单「源设置」：按清单 `settings` 渲染（docs/source-spec.md §1.1）。
///
/// 保存后返回 true；取消返回 false / null。保存会让该源的运行实例在下一次请求时按新值重建。
Future<bool?> showSourceSettingsDialog(
  BuildContext context,
  InstalledSource source,
) => showAppForm<bool>(
  context: context,
  builder: (_) => SourceSettingsDialog(source: source),
);

class SourceSettingsDialog extends ConsumerStatefulWidget {
  const SourceSettingsDialog({super.key, required this.source});

  final InstalledSource source;

  @override
  ConsumerState<SourceSettingsDialog> createState() =>
      _SourceSettingsDialogState();
}

class _SourceSettingsDialogState extends ConsumerState<SourceSettingsDialog> {
  late final List<SourceSetting> _items;
  late final Map<String, Object?> _values;
  final _controllers = <String, TextEditingController>{};
  bool _saving = false;

  /// 「恢复默认」后递增，让下拉框以新的初始值重建。
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    final m = widget.source.manifest;
    _items = m == null ? const [] : editableSettings(m);
    _values = {...widget.source.settings};
    for (final s in _items) {
      if (s.kind == SourceSettingType.text) {
        _controllers[s.key] = TextEditingController(
          text: _values[s.key] as String? ?? '',
        );
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetDefaults() {
    setState(() {
      _generation++;
      for (final s in _items) {
        final d = s.effectiveDefault;
        _values[s.key] = d;
        _controllers[s.key]?.text = d as String? ?? '';
      }
    });
  }

  /// 不合法的项（如文本超过 [maxSettingTextLength] 个 UTF-16 码元）：key → 提示。
  final _errors = <String, String>{};

  String? _problem;

  Future<void> _save() async {
    _errors
      ..clear()
      ..addAll({
        for (final s in _items)
          if (!s.accepts(_values[s.key]))
            s.key: context.l10n.settingTextLimit(maxSettingTextLength),
      });
    if (_errors.isNotEmpty) {
      setState(() {});
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final saved = await ref.read(sourceRegistryProvider).setSettings(
        widget.source.id,
        {for (final s in _items) s.key: _values[s.key]},
      );
      if (!mounted) return;
      if (!saved) {
        setState(() => _saving = false);
        _showProblem(context.l10n.settingsNotSaved);
        return;
      }
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showProblem(context.l10n.settingsSaveFailed(e));
    }
  }

  /// iOS 写在对话框里（ios.md §4.6）。
  void _showProblem(String text) {
    if (AppPlatformStyle.of(context) == AppPlatformStyle.cupertino) {
      setState(() => _problem = text);
    } else {
      showAppMessage(context, content: Text(text));
    }
  }

  Widget _buildItem(SourceSetting s) => switch (s.kind) {
    SourceSettingType.select => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AppDropdown<String>(
        key: ValueKey(_generation),
        overflow: TextOverflow.ellipsis,
        value: _values[s.key] as String?,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.label),
        items: [for (final o in s.options) AppDropdownItem(value: o, label: o)],
        onChanged: _saving ? null : (v) => setState(() => _values[s.key] = v),
      ),
    ),
    // Windows 照 WinUI ToggleSwitch：标题在上，开关右侧写「开」/「关」，与上下字段同一种标题。
    SourceSettingType.switchType
        when AppPlatformStyle.of(context) == AppPlatformStyle.fluent =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: AppFieldHeader(
          label: s.label,
          child: Row(
            spacing: 12,
            children: [
              AppSwitch(
                value: _values[s.key] == true,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _values[s.key] = v),
              ),
              ExcludeSemantics(
                child: Text(
                  _values[s.key] == true ? context.l10n.on : context.l10n.off,
                ),
              ),
            ],
          ),
        ),
      ),
    SourceSettingType.switchType => AppSwitchTile(
      contentPadding: EdgeInsets.zero,
      title: Text(s.label),
      value: _values[s.key] == true,
      onChanged: _saving ? null : (v) => setState(() => _values[s.key] = v),
    ),
    SourceSettingType.text => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AppTextField(
        controller: _controllers[s.key],
        enabled: !_saving,
        // 不用 maxLength：它按字形簇计数，而上限按 UTF-16 码元（保存前由 accepts 检查）。
        inputFormatters: [
          FilteringTextInputFormatter.deny(settingTextForbidden),
        ],
        labelText: s.label,
        errorText: _errors[s.key],
        onChanged: (v) {
          _values[s.key] = v;
          if (_errors.remove(s.key) != null) setState(() {});
        },
      ),
    ),
    null => const SizedBox.shrink(),
  };

  Widget _native(BuildContext context) {
    final l10n = context.l10n;
    void set(SourceSetting s, Object? value) => setState(() {
      _values[s.key] = value;
      _errors.remove(s.key);
    });
    return NativeSheet(
      title: l10n.sourceSettings,
      cancelEnabled: !_saving,
      busy: _saving,
      onCancel: () => Navigator.of(context).pop(false),
      action: (label: l10n.save, onPressed: _save),
      children: [
        if (_problem case final problem?)
          BloomNativeSection(
            key: 'problem',
            children: [nativeNotice(context, problem, error: true)],
          ),
        for (final s in _items)
          BloomNativeSection(
            key: s.key,
            footer: _errors[s.key],
            children: [
              switch (s.kind) {
                SourceSettingType.select => nativeOptionRow(
                  label: s.label,
                  options: s.options,
                  selected: s.options.indexOf(_values[s.key] as String? ?? ''),
                  onSelected: _saving ? null : (i) => set(s, s.options[i]),
                ),
                SourceSettingType.switchType => BloomNativeToggle(
                  label: s.label,
                  value: _values[s.key] == true,
                  onChanged: _saving ? null : (v) => set(s, v),
                ),
                _ => nativeFieldRow(
                  context,
                  width: nativeSheetWidth(context),
                  label: s.label,
                  value: _values[s.key] as String? ?? '',
                  onChanged: _saving
                      ? null
                      : (v) => set(s, v.replaceAll(settingTextForbidden, '')),
                ),
              },
            ],
          ),
        BloomNativeSection(
          key: 'reset',
          footer: l10n.settingsApplyNote,
          children: [
            BloomNativeButton(
              label: l10n.restoreDefaults,
              style: BloomNativeButtonStyle.automatic,
              onPressed: _saving ? null : _resetDefaults,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(nativeShellProvider)) return _native(context);
    return AppDialog<bool>(
      title: Text(context.l10n.sourceSettingsNamed(widget.source.name)),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in _items)
              KeyedSubtree(
                key: ValueKey('setting-${s.key}'),
                child: _buildItem(s),
              ),
            const SizedBox(height: 8),
            if (_problem case final problem?) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  problem,
                  style: TextStyle(color: AppleColors.red.resolveFrom(context)),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              context.l10n.settingsApplyNote,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        AppDialogAction<bool>.stayOpen(
          onPressed: _saving ? null : _resetDefaults,
          label: context.l10n.restoreDefaults,
        ),
        AppDialogAction<bool>(
          onPressed: _saving ? null : () => false,
          label: context.l10n.cancel,
        ),
        AppDialogAction<bool>.stayOpen(
          isDefault: true,
          onPressed: _saving ? null : _save,
          label: context.l10n.save,
        ),
      ],
    );
  }
}
