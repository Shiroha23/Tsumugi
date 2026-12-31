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

  String _filter = '';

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
    final query = _filter.trim().toLowerCase();
    final visible = [
      for (final MapEntry(:key, :value) in packages.entries)
        if (key.toLowerCase().contains(query)) (key, value.length),
    ];
    return BloomNativeList(
      children: [
        BloomNativeSection(
          key: 'filter',
          footer: l10n.licensesIntroCupertino,
          children: [
            BloomNativeTextField(
              placeholder: l10n.searchPackages,
              value: _filter,
              autocorrect: false,
              capitalization: BloomNativeTextCapitalization.none,
              onChanged: (value) => update(() => _filter = value),
            ),
          ],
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
