# fluent_ui 本地补丁

本目录源自 pub.dev 发布的 `fluent_ui` 4.18.1，许可证为 BSD-3-Clause。根 `pubspec.yaml` 通过 `dependency_overrides` 使用此副本。

## 深色 Acrylic

[`acrylic.dart`](lib/src/controls/surfaces/acrylic.dart) 中的 `_AcrylicGuts` 将 `BackdropFilter` 的混合模式从 `BlendMode.src` 改为 `BlendMode.srcOver`。Windows GPU 渲染器使用 `src` 合成完整的 Acrylic 滤镜链时，深色材质会变灰。滤镜链先用不透明的回退色通过 `dstOver` 填充背景，因此输出不透明，两种混合模式在正常渲染时视觉等价。

## 升级步骤

1. 从新版 pub 缓存重新复制 `lib/`、`assets/`、`fonts/`、`LICENSE`、`pubspec.yaml` 和 `l10n.yaml`，并检查包是否新增了运行所需的资源。
2. 复查新版的 Acrylic 实现。若仍需要补丁，重新应用标有 `Tsumugi patch` 的改动。更新根 `pubspec.yaml` 中的版本和本页的来源版本，然后运行 `flutter pub get`。
3. 运行 `flutter analyze` 和 `flutter test`，并在真实 Windows 窗口中验证深色 Acrylic。
4. 若新版 `fluent_ui` 已修复此问题，或 Flutter 渲染器已修复且项目支持的 Windows 环境已用上修复，先用未打补丁的版本在真实 Windows 窗口中验证。通过后移除本地副本及路径覆盖，同步更新架构文档和回归测试，再运行 `flutter pub get` 和全量检查。
