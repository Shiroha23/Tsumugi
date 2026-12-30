# Tsumugi

跨平台（Windows / Android / iOS）开源媒体聚合客户端，支持漫画、小说、视频、音乐。
内容全部来自用户导入的第三方规则（源），客户端本身是中立的引擎与阅读/播放器。

## 必读文档

- `docs/architecture.md` — 分层、目录结构、技术选型、里程碑
- `docs/source-spec.md` — 源规范（清单格式、声明式规则、JS 宿主 API、仓库格式）

改动涉及架构或源格式时，**先更新对应文档**，再改代码。

## 环境

- Flutter 3.47（stable）/ Dart 3.13，开发机为 Windows
- iOS 只通过 GitHub Actions 的 macOS runner 构建（未签名 IPA）
- Windows 构建需要 `nuget.exe` 在 PATH 中（flutter_inappwebview 经 NuGet 拉取 WebView2 SDK）

## 常用命令

```bash
flutter pub get
dart run build_runner build   # freezed / riverpod / drift 代码生成
flutter analyze
flutter test
flutter run -d windows
```

## 约定

- 依赖方向：`features → shared → sources → core`，不可反向；`core` 不依赖 Flutter UI。
- 状态管理用 Riverpod，数据库用 drift，模型用 freezed + json_serializable。
- 新依赖引入前先查 pub.dev 最新稳定版，并确认支持 Windows / Android / iOS。
- 项目许可证为 GPL-3.0。新依赖（含其原生库）的许可证必须与 GPL-3.0 兼容
  （MIT / BSD / Apache-2.0 / LGPL / GPL 可以；专有、SSPL、仅限非商用等不行），不确定时先询问。
- 规则引擎（`lib/core/engine`）的改动必须附带单元测试，测试数据放在 `test/fixtures/`。
- 提交前必须通过 `flutter analyze` 和 `flutter test`。
- 代码注释与提交信息用中文或英文均可，标识符一律英文。

## 界面规范与验收

- **设计文档里的每个数值都要有出处**：Windows 为 WinUI 源码（microsoft-ui-xaml）或 Microsoft Learn，
  Android 为 Material 3 规范或 material-components 源码，iOS 为 HIG 或 UIKit / SwiftUI 的系统行为；
  出处写进设计文档的出处表。第三方库（`fluent_ui`、`material_ui`、`cupertino_ui` 等）的默认值不能当规范，
  要用库的默认行为，先对照官方源码核对，不一致就以官方为准。
- **动画按帧验收**：用测试时钟逐帧截图，在设计文档规定的关键时刻断言透明度、位移、缩放，
  并亲自看拼好的帧序列图；只看最终画面的截图不算验收动画。
- **合并前在真机 / 真实窗口里跑截图测试**：`flutter test` 的软件渲染与真实 GPU 渲染可能不同
  （例如 Acrylic 等背景模糊材质），涉及材质、模糊、混合模式的界面必须看真实渲染的截图。

## 提交方式：直接推 main 还是走 PR

个人项目，默认直接推 main；只有出错代价大的改动走 PR。按下表判断，一次改动跨几类时按最严的一类，拿不准时走 PR。

| 改动 | 做法 |
|---|---|
| 文档（含 `docs/design/` 设计文档、`docs/architecture.md`、README、本文件）、`pubspec.yaml` 的版本号、不影响构建与测试的工具配置 | 直接推 main |
| 界面调整、普通功能与修复、测试（`lib/`、`test/`、`integration_test/` 中不属于下一行的部分） | 本机 `flutter analyze` 与完整 `flutter test` 通过、Codex CLI 审查过且意见已处理，然后直接推 main |
| 规则引擎与 JS 沙箱、登录 / Cookie / 会话 / 网络安全、`docs/source-spec.md` 的规则、依赖、构建（`android/`、`ios/`、`windows/`、`analysis_options.yaml`、`tool/`）、CI 与发版流程（`.github/workflows/`） | 走 PR：CI 4 项通过、Codex 审查结束、讨论全部关闭后 squash 合并 |

- 直接推 main 时，界面改动仍要看截图（见上一节），提交信息写清楚改了什么、为什么；一个提交只做一件事。
- 推送后 main 的 CI 才检查 Android / iOS 构建。因代码失败时先修好再做别的；因 GitHub 没有机器或下载限流失败时重跑。
- 打发版标签前，main 最新提交的 4 项 CI 必须全部实际运行并通过（CI 会按改动跳过无关平台的构建，跳过的不算；改 `pubspec.yaml` 版本号的提交会构建全部平台）。

## 红线

- **不在仓库中内置、引用或测试任何真实站点的源。** 测试和示例只使用虚构域名
  （`example.com`）配合 `test/fixtures/` 和 `tool/mock_server/`。
- JS 沙箱只能暴露 `docs/source-spec.md` §4.2 列出的宿主 API；新增 API 必须先改规范并做安全评估。
- 不实现任何自动绕过验证码 / 人机验证的逻辑，只允许让用户在 WebView 中手动完成。
