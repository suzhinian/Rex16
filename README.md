# Rex iOS 16 Rewrite

根据提供的 `Rex.1.0.1(7).PRO-LC.ipa` **从零重写**的 iOS 客户端，最低支持 **iOS 16.0**。
不是对原 IPA 打补丁、改架构或注入 dylib；工程内全部是重新编写的 Swift 源码，沿用原 App 的产品结构、交互文案与模块协议。

- Bundle ID：`tv.rexnow.app.rebuild`（原版为 `tv.rexnow.app`，可在 `project.yml` / 工程设置中改回）
- 版本：`1.0.1 (7)`，与 IPA 保持一致
- 最低系统：iOS 16.0（原版 IPA 的 `MinimumOSVersion` 为 17.0）
- 设备：iPhone + iPad（`TARGETED_DEVICE_FAMILY = 1,2`），arm64
- 工程：`Rex.xcodeproj`（已由 `scripts/generate_xcodeproj.py` 生成），同时提供 `project.yml`（XcodeGen）

## 1. 已重写的功能

| 模块 | 说明 | 主要源码 |
| --- | --- | --- |
| 发现首页 | 继续观看、最近添加、待看、资源库横排、播出日历、AI 发现、脚本模块横排；首页编辑/新建/排序/删除 | `Sources/Features/Home` |
| 资源库 | 本地文件夹、WebDAV、Emby、SMB（可选包）、115、光鸭云盘、Drivemby；扫描、递归目录、标题解析、剧集归并 | `Sources/Core/Libraries`、`Features/Library` |
| 详情页 | TMDB 元数据补全、演员、剧集/季选择、每集进度、待看、相关推荐、离线下载 | `Features/Details` |
| 播放器 | AVPlayer 播放、进度记忆、倍速、手势（亮度/拖动/双击快进）、画中画、Next Playing、字幕外挂、弹幕、离线优先 | `Features/Player` |
| 字幕 | SRT / WebVTT / ASS(SSA) 解析、自动语言匹配、URL/文件导入、样式设置、字幕 HDR 开关 | `SubtitleParser.swift` |
| AI 字幕 | Speech 框架本机语音转字幕；OpenAI 兼容接口字幕翻译与 token 计数 | `SpeechSubtitleService.swift`、`SubtitleSettingsView.swift` |
| 脚本模块 | JavaScriptCore 引擎、`WidgetMetadata` / `Widget.http` / `Widget.tmdb` 桥、URL/文件导入、调试运行、官方 4 个模块 | `Core/Modules`、`Resources/OfficialModules` |
| 弹幕 | 接入 `rex.danmu` 模块，`getDetail` → `getComments`，时间轴弹幕渲染 | `PlayerCoordinator.swift`、`DanmuOverlayView.swift` |
| 待看/追剧 | 待看票根、月历视图、播出日期本地通知 | `Features/Watching` |
| 多环境 | 环境切换、独立资源库/首页、PIN 与 Face ID 锁、后台自动锁定 | `Features/Settings/EnvironmentsView.swift` |
| 同步与备份 | CloudKit 私有库同步、`.rexbackup` 导出/恢复、Bonjour 首页分享（`_rex-home._tcp`） | `Core/Sync`、`Features/Settings` |
| 设置 | 播放、字幕/AI、模块、缓存、iCloud、PRO（StoreKit 2）、反馈、关于 | `Features/Settings` |
| 引导 | 四页引导（票根、连接资源、首页模块、追剧日历） | `Features/Onboarding` |

## 2. 目录结构

```
RexRebuild/
├── Rex.xcodeproj/                 # 可直接用 Xcode 打开（脚本生成）
├── project.yml                    # XcodeGen 配置（等价工程）
├── Sources/
│   ├── RexApp.swift               # @main SwiftUI App
│   ├── AppDelegate.swift          # 音频会话、BGTask、通知、URL Scheme
│   ├── RootView.swift             # 三 Tab + 环境锁 + Toast
│   ├── Core/
│   │   ├── Compat/                # iOS 16 兼容封装
│   │   ├── Models/                # 数据模型
│   │   ├── Storage/               # Keychain、JSON 状态库、RexStore
│   │   ├── Network/               # HTTP/WebDAV/Emby/SMB/TMDB/Trakt/CloudDrive
│   │   ├── Libraries/             # 文件名解析、扫描与播放地址解析
│   │   ├── Modules/               # JavaScriptCore 引擎与模块管理
│   │   ├── Sync/                  # CloudKit、备份、Bonjour 首页分享
│   │   ├── DesignSystem/          # 颜色、按钮、卡片、输入框、远程图片
│   │   └── Utilities/             # 日志、诊断
│   └── Features/                  # Home/Library/Details/Player/Watching/Me/Settings/Onboarding
├── Resources/
│   ├── Info.plist                 # iOS 16 兼容 plist
│   ├── PrivacyInfo.xcprivacy
│   ├── Assets.xcassets
│   ├── zh-Hans.lproj/ en.lproj/
│   └── OfficialModules/           # 从 IPA 提取的官方脚本模块
├── Tests/RexTests/                # 字幕解析、文件名解析、模块引擎单测
├── docs/
│   ├── IPA_ANALYSIS.md            # IPA 逆向分析摘要
│   └── IOS16_ADAPTATION.md        # iOS 17 → 16 适配清单
└── scripts/
    ├── generate_xcodeproj.py      # 无需 XcodeGen 生成工程
    └── audit_ios16.sh             # 扫描 iOS 17+ 专属 API
```

## 3. 构建

### 方式 A：直接打开工程（已生成）

```bash
open Rex.xcodeproj
# 选择 Rex scheme → 选择 iOS 16+ 真机/模拟器 → Run
```

命令行：

```bash
xcodebuild -project Rex.xcodeproj -scheme Rex \
  -destination 'generic/platform=iOS' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

真机运行请在 Xcode 的 Signing & Capabilities 里选择自己的 Team；工程默认使用自动签名。

### 方式 B：用 XcodeGen 重新生成

```bash
brew install xcodegen
xcodegen generate
```

### 方式 C：重新生成 pbxproj

```bash
python3 scripts/generate_xcodeproj.py
```

### 单测

```bash
xcodebuild -project Rex.xcodeproj -scheme Rex \
  -destination 'platform=iOS Simulator,name=iPhone 15,OS=17.0' test
# 或任意 iOS 16+ 模拟器
```

## 4. 首次使用需要配置的内容（与原版服务端能力对应）

原版 IPA 中一部分能力依赖 Rex 服务端，重写版不硬编码任何私有服务端地址，改为可由用户配置：

1. **TMDB**：设置 → 字幕与 AI 字幕 → 元数据与 TMDB，填 v3 API Key 或 v4 Bearer Token。官方 `rex.tmdb` 模块会自动复用。
2. **AI 字幕翻译**：设置 → 字幕与 AI 字幕 → AI 字幕翻译，填 OpenAI 兼容 `baseURL` / `model` / API Key（Keychain）。
3. **115 / 光鸭云盘 / Drivemby**：这些在原版中由服务端桥接或合作方接口完成。重写版通过 `CloudDriveClient` 对接一个桥接服务，接口约定见 `docs/IPA_ANALYSIS.md` 第 5 节；在「添加资源库」里填桥接地址即可走扫码登录流程。
4. **SF Symbols / 图标**：`Assets.xcassets` 里是重写版生成的占位 AppIcon，可替换为你的正式图标。

## 5. 可选原生能力（按需添加 Swift Package）

默认构建只使用系统框架，以下两项为了“开箱即可编译通过”做成可选：

### SMB
默认构建的 `SMBClient` 会提示需要集成 SMB 组件。添加方式：

1. Xcode → File → Add Package Dependencies → `https://github.com/amosavian/AMSMB2`
2. 选择 `AMSMB2` 产品加入 `Rex` target
3. `SMBClient.swift` 里的 `#if canImport(AMSMB2)` 分支会自动启用真实 SMB 目录浏览与下载。

### FFmpeg 播放内核（MKV/ASS 硬解等）
默认使用 AVPlayer。需要 FFmpeg 内核时：

1. 添加 `https://github.com/kingslay/KSPlayer`（选择 KSPlayer/FFmpegKit 产品）
2. 在 `PlayerCoordinator` 中把 `PlaybackEngine.ffmpeg` 分支接到 KSPlayer 的 `KSPlayerLayer`；`AVPlayer` 路径保留作为回退。
3. 设置 → 播放设置 → 播放内核可选“FFmpeg 内核”。

## 6. 脚本模块协议

与 IPA 中 `RexScript_RexScript.bundle/OfficialModules` 完全一致：

```js
WidgetMetadata = {
  id: "rex.tmdb",
  title: "Rex TMDB",
  version: "1.2.4",
  requiredVersion: "0.0.1",
  modules: [
    { id: "nowPlaying", title: "正在热映", functionName: "nowPlaying",
      params: [ { name: "type", type: "enumeration", enumOptions: [...] } ] }
  ],
  search: { title: "AI 搜索", functionName: "nlSearch", params: [...] }
};

async function nowPlaying(params) {
  const response = await Widget.http.get("https://…", { headers: { } });
  return response.data;
}
```

桥接对象：
- `Widget.http.get/post/request/load` → 返回 `{ status, data, headers }`，`data` 自动 JSON 解析
- `Widget.tmdb.get(api, { params })` → 直接返回 TMDB JSON
- `console.log/error/warn` → 收集到调试日志

官方模块 `rex-tmdb.js`、`bangumi.js`、`danmu.js`、`nlsearch.js` 直接来自 IPA，随工程打包在 `Resources/OfficialModules/`。

## 7. 已知限制

- 原版中的服务端能力（Rex 账号、Rex Cloud、Drivemby 自动整理、115/光鸭官方 OAuth 密钥）不在 IPA 内，无法离线复刻；重写版改为可配置桥接/API Key。
- SMB 与 FFmpeg 播放内核需要按第 5 节手动添加 Swift Package。
- 原版 IPA 的 iOS 17+ API（SwiftData/Observation/Translation/ContentUnavailableView 等）均已替换，详见 `docs/IOS16_ADAPTATION.md`。
- 由 `Speech` 框架提供语音转字幕，能力与系统支持的语言/设备相关。


## 8. 生成可安装 IPA

`scripts/build_ipa.sh` 在 macOS + Xcode 下编译 Release 并打包 `Payload`：

```bash
bash scripts/build_ipa.sh
# 输出：build/Rex-1.0.1-ios16-unsigned.ipa
```

没有 Mac 时，把整个 `RexRebuild` 目录推送到 GitHub 仓库，Actions 里的 `Build iOS 16 IPA` 工作流（`.github/workflows/build-ipa.yml`）会在 `macos-14` runner 上自动构建并上传 `Rex-1.0.1-ios16-unsigned-ipa` 产物，下载后通过 TrollStore / Filza 安装。
