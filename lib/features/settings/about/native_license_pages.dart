import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../shared/ui/native/native_ui.dart';
import 'fluent_licenses_page.dart' show licensesByPackageProvider;

/// iPhone 的「第三方许可证」（docs/design/ios.md §13）。
class NativeLicensesPage extends NativePage {
  NativeLicensesPage({required this.onOpen});

  /// 打开某个包的全文。
  final ValueChanged<String> onOpen;

  final _filter = TextEditingController();

  @override
  void dispose() => _filter.dispose();

  @override
  NativeListSearch? search(BuildContext context, WidgetRef ref) =>
      ref.watch(licensesByPackageProvider).hasValue
      ? (
          placeholder: context.l10n.searchPackages,
          controller: _filter,
          onChanged: (_) => update(() {}),
        )
      : null;

  @override
  BloomNativeNode build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final licenses = ref.watch(licensesByPackageProvider);
    final packages = licenses.value;
    if (packages == null) {
      return licenses.hasError
          ? BloomNativeContentUnavailable(
              title: l10n.licensesLoadFailed,
              description: '${licenses.error}',
              systemImage: 'exclamationmark.circle',
            )
          : BloomNativeProgress();
    }
    final query = _filter.text.trim().toLowerCase();
    final visible = [
      for (final MapEntry(:key, :value) in packages.entries)
        if (key.toLowerCase().contains(query)) (key, value.length),
    ];
    final list = BloomNativeList(
      children: [
        // 列表上方的说明：没有行的一组，只有脚注。
        BloomNativeSection(
          key: 'intro',
          footer: l10n.licensesIntroCupertino,
          children: const [],
        ),
        BloomNativeSection(
          key: 'packages',
          children: [
            if (visible.isEmpty)
              BloomNativeText(l10n.noMatchingPackages, secondary: true),
            for (final (name, count) in visible)
              BloomNativeButton(
                key: name,
                label: name,
                style: BloomNativeButtonStyle.automatic,
                onPressed: () => onOpen(name),
                child: nativeRowLabel(
                  context,
                  title: name,
                  value: l10n.entryCount(count),
                  chevron: true,
                ),
              ),
          ],
        ),
      ],
    );
    return nativeListSearchSpace(context, list);
  }
}

/// 单个包的许可证全文，每条一组。
BloomNativeNode nativeLicense(WidgetRef ref, String package) {
  final entries = ref.watch(licensesByPackageProvider).value?[package];
  if (entries == null) return BloomNativeProgress();
  return BloomNativeList(
    children: [
      for (final entry in entries)
        BloomNativeSection(
          children: [
            BloomNativeText(
              [for (final p in entry.paragraphs) p.text].join('\n\n'),
              style: BloomNativeTextStyle.footnote,
            ),
          ],
        ),
    ],
  );
}
