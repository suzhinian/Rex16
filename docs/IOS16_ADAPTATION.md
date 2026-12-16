# iOS 16 适配说明

目标：`IPHONEOS_DEPLOYMENT_TARGET = 16.0`，不使用任何 iOS 17+ 才存在的 API，且不依赖原版二进制。

## 1. 全局设置

- `Info.plist`：`MinimumOSVersion = 16.0`；不使用 `UIApplicationSceneManifest` 的 iOS 17 新写法（SwiftUI App 生命周期不需要 SceneDelegate）。
- 启动屏使用 `UILaunchScreen` 字典（iOS 14+），不需要 Storyboard。
- `SWIFT_STRICT_CONCURRENCY = minimal`，`SWIFT_VERSION = 5.0`，兼容 Xcode 15 的 Swift 5.9 编译器。
- 所有系统框架均 API 可用性核对到 iOS 16。

## 2. iOS 17+ API 替换表

| iOS 17+ | 重写版（iOS 16 可用） | 位置 |
| --- | --- | --- |
| `@Observable` / Observation | `ObservableObject` + `@Published` | 全部 ViewModel / `RexStore` |
| `SwiftData` | Codable 状态快照 + 原子 JSON 持久化（`AppDatabase`） | `Core/Storage` |
| `ContentUnavailableView` | `RexEmptyStateView` | `Core/Compat/iOS16Compat.swift` |
| `.onChange(of:) { old, new in }` | `rexOnChange(of:perform:)` 内部判断 `#available(iOS 17)`，iOS 16 走单参数 `onChange` | `iOS16Compat.swift` |
| `TipKit` | `RexTips`（UserDefaults 去重） | `iOS16Compat.swift` |
| `.sensoryFeedback` | `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator` | `RexHaptics` |
| `.symbolEffect` | 常规 SwiftUI 动画 | 各视图 |
| `ScrollPosition` / `.scrollPosition` | 普通 `ScrollView` / `ScrollViewReader` | 各列表 |
| `.containerRelativeFrame` | `GeometryReader` + 显式尺寸 | `PlayerView` 等 |
| `.topBarTrailing` / `.primaryAction` 等新 Toolbar placement | `.navigationBarTrailing` / `.navigationBarLeading` / `.cancellationAction` / `.confirmationAction` | 所有工具栏 |
| `Translation` 框架（17.4+） | 用户配置的 OpenAI 兼容 `/chat/completions` 翻译 | `SubtitleSettingsView.swift` |
| `AVExperienceController` 等新播放 API | `AVPlayer` + `AVPictureInPictureController`（iOS 9+） | `PlayerCoordinator` |
| `CKSyncEngine` | 手动 `CKDatabase` 保存/读取私有库资产 | `CloudSyncService` |
| iOS 17 新 Speech 模型管理 | `SFSpeechRecognizer` + `SFSpeechURLRecognitionRequest`，支持 `requiresOnDeviceRecognition` | `SpeechSubtitleService` |
| `SwiftUI.Observation` 驱动的导航 | `NavigationStack`（iOS 16 引入） | `RootView` |

## 3. 界面与交互层面的 iOS 16 约束

- `NavigationStack`、`NavigationSplitView`、`Grid`、`ShareLink`、`PhotosPicker`、`Charts`、`Layout`、`ViewThatFits`、`AnyLayout` 均为 iOS 16 API，可以使用；本工程只用了 `NavigationStack`、`ShareLink`。
- `presentationDetents`、`scrollContentBackground`、`persistentSystemOverlays`、`SpatialTapGesture`、`onTapGesture(count:coordinateSpace:)` 均为 iOS 16 API。
- 播放器全屏页不支持新的系统播放控制面板；使用自绘控制层 + `AVPlayerLayer`，保留系统 PiP。
- 圆角矩形统一 `RoundedRectangle(cornerRadius:style:.continuous)`；`foregroundStyle`（iOS 15+）替代旧 `foregroundColor`。
- 下拉刷新使用 `.refreshable`（iOS 15+）。
- `Form` 的背景清除使用 `.scrollContentBackground(.hidden)`（iOS 16+）。

## 4. 功能层面的兼容策略

- **播放内核**：原版 KSPlayer + FFmpeg。重写版默认使用 `AVPlayer`，覆盖 MP4/MOV/HLS 与网络直链；MKV/ASS 等格式通过可选 KSPlayer 集成。`PlaybackGame` 的 `PlaybackEngine` 设置保留三种选项，未集成时自动回退。
- **HDR/杜比**：iOS 16 的 AVPlayer 仍支持 HDR10/Dolby Vision 内容播放（取决于设备屏幕和片源）；原版的 SDR→HDR、DV7→DV8.1 等后处理需要 FFmpeg/Metal 管线，重写版保留设置项并记录偏好，未集成时不强制启用。
- **AI 字幕**：iOS 16 无系统 Translation，也没有原版 CoreML/ONNX 模型下载管线（模型和下载地址未随 IPA 明文提供）；改为系统 `Speech` 本机识别 + 用户自备 OpenAI 兼容翻译接口。
- **弹幕**：完全复用 IPA 中的 `danmu.js`，通过 JavaScriptCore 执行，iOS 16 自带 JSCore 完全支持。
- **网盘/服务端**：原版 115/光鸭/Drivemby 的 OAuth 密钥与服务端签名不在 IPA 中；重写版抽象为可配置桥接地址，保证功能路径完整且不依赖私有服务。
- **小组件/推送**：保留后台刷新（`BGAppRefreshTask`）、远程通知注册与通知权限；APNs 服务端推送证书需由开发者自备。

## 5. 编译期检查

```bash
# 扫描 iOS 17+ 典型 API 关键字
bash scripts/audit_ios16.sh

# 确认最低系统
grep -R "IPHONEOS_DEPLOYMENT_TARGET\|MinimumOSVersion" -n project.yml Resources/Info.plist
```

`audit_ios16.sh` 会检查 `@Observable`、`ContentUnavailableView`、`SwiftData`、`TipKit`、`symbolEffect`、`sensoryFeedback`、`topBarTrailing`、双参数 `onChange` 等关键字。
