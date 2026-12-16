# IPA 分析摘要：Rex 1.0.1 (7) PRO-LC

分析对象：`shared-6843D1B6_Rex.1.0.1(7).PRO-LC.ipa`（89,742,620 bytes）。

## 1. 基本信息

| 项 | 值 |
| --- | --- |
| 显示名 | Rex |
| Bundle ID | `tv.rexnow.app` |
| 版本 / Build | `1.0.1` / `7` |
| 主可执行文件 | `Payload/Rex.app/Rex`（arm64 Mach-O，约 84.8 MB） |
| 最低系统（原版） | iOS 17.0 |
| 编译 SDK | `iphoneos27.0`（DTXcode 2700 / Xcode 27A266a） |
| 设备族 | iPhone、iPad |
| 签名 | `_CodeSignature` + `ITSDRMScheme = v2` |
| URL Scheme | `rex://` |
| 后台模式 | `audio`、`remote-notification` |
| 后台任务 | `tv.rexnow.app.drivemby.*` |
| Bonjour | `_rex-lib-sync._tcp/udp`、`_rex-env-unlock._tcp/udp`、`_smb._tcp`、`_webdav._tcp`、`_webdavs._tcp` |
| 文件类型 | `.rex`（`video.fika.rex.home-package`）、`.fwd`（兼容首页包）、JS 模块 |
| ATS | 允许任意加载，`api.rexnow.tv` 做公钥固定 |

## 2. 主要 Swift 模块（从符号表提取）

- `Rex`（主 App，含 `RexHome`、`RexDetails`、`RexCatalog`、`RexData`、`RexBackend`、`RexSettings*`、`RexEnvironment*`、`RexTrakt*` 等类型）
- `RexDesign` / `RexBadgeCore` / `RexHomeCore` / `RexPlayerUIKit` / `RexPlayerKSPlayer` / `RexPlayerServices` / `RexPlayback` / `RexScript` / `RexIntegrity` / `RexDiagnostics` / `RexUserIdentity` 等
- 约 780+ 个以 `Rex*` 开头的公开/内部类型，覆盖：
  - 首页（`RexAppExperience`、`RexHomeScriptReferences`、`RexHomePackageManifest`）
  - 资源库与目录（`RexCatalog`、`RexAggregatedDataSource`、`RexDrivePlaybackResourceProvider`、`RexSMBIOContext`、`RexDrivembyProvision`、`Pan115`）
  - 播放器（`RexPlayerLauncher`、`RexPlayerServerRouteSelection`、`RexKSComplexPlayerLayer`、`RexPlayerCore`）
  - 字幕（`RexPlaybackSubtitleProvider`、`RexScriptSubtitleCandidate`、`RexSubtitleArtifactMaterializer`、音频识别模型下载器）
  - 弹幕（`RexDanmuSearchResponse`、`RexDanmuWireComment`、`RexDanmuXMLParser`）
  - 模块（`RexScript`、`RexModuleDebugSession`、`RexDuplicateModulesViewController`）
  - 环境（`RexEnvironmentAuthentication`、`RexEnvironmentPINPadViewController`、`RexEnvironmentCenter`）
  - 同步/备份（`RexICloudSyncComponent`、`RexBackupArchive`、`RexTraktClient`、`RexFeedbackCenter`）
  - 搜索（`RexSearchDockFieldView`、`RexSearchScope`、`RexAggregatedSourceSelectionViewController`）

## 3. 依赖框架与动态库

系统框架：AVFoundation、AVKit、AVFAudio、AudioToolbox、MediaPlayer、CoreMedia、VideoToolbox、Metal/MetalKit、CoreImage、CoreML、Speech、Translation（弱链接，iOS 17.4+）、SwiftUI、Combine、UIKit、JavaScriptCore、WebKit、CloudKit、StoreKit、AuthenticationServices、LocalAuthentication、BackgroundTasks、Network、MultipeerConnectivity、CryptoKit、DeviceCheck、PhotosUI、UserNotifications、TipKit、RealityFoundation、Symbols（iOS 17+）、MetricKit。

内嵌 Frameworks（`Payload/Rex.app/Frameworks`）：
- 播放/转码：`Libavcodec`、`Libavformat`、`Libavfilter`、`Libavdevice`、`Libavutil`、`Libswresample`、`Libswscale`、`libplacebo`、`libass`、`libdav1d`、`libdovi`、`libzvbi`、`libsrt`、`libfontconfig`、`libfreetype`、`libfribidi`、`libharfbuzz`、`lcms2`、`onnxruntime`、`KSPlayer` 相关 bundle
- 网络：`AMSMB2`、`libcrypto`、`libssl`
- 调色：`DoviMatrix`、`hwpatch.dylib`

这说明原版播放内核是 **KSPlayer（FFmpeg + Metal）**，并带 Dolby Vision 处理、libass 字幕、HDR、ONNX Runtime（Audio recognition / AI）等能力。

## 4. 官方脚本模块（`RexScript_RexScript.bundle`）

`OfficialModules/manifest.json` 声明 4 个官方模块：

| ID | 标题 | 版本 | 入口 |
| --- | --- | --- | --- |
| `rex.tmdb` | Rex TMDB | 1.2.4 | `nowPlaying` / `trending` / `popular` / `topRated` / `categories` / `networks` / `companies` / `list` / `regionalSeries` / `regionalVariety` / `trendingMovies` / `latestMovies` |
| `rex.bangumi` | 动漫数据 | 1.0.1 | `dailySchedule` / `trending` / `ranking` / `seasonal` / `category` |
| `rex.danmu` | 自定义弹幕 | 1.0.1 | `searchDanmu` / `getDetailById` / `getCommentsById`（type: danmu） |
| `rex.nlsearch` | AI 搜索 | 1.0.1 | `nlSearch`（search: `nlSearch`） |

元数据结构：`WidgetMetadata = { id, title, version, requiredVersion, description, author, site, iconurl, i18n, globalParams, modules[], search }`。
`modules[]` 项字段：`{ id, title, functionName, type?, cacheDuration?, params[] }`；`params[]` 支持 `enumeration` / `page` / `language` / `userId` / `input` 等类型与 `enumOptions`、`placeholders`、`value`。

脚本内通过以下桥接访问网络：
- `Widget.http.get/post/request/load`（返回 `{ data, status, headers }`，含 `headers`、`body`/`data` 选项）
- `Widget.tmdb.get(api, { params })`（直接返回 TMDB JSON）
- `console.log/error/warn`
- 注意注释说明：JS 环境无 `setTimeout`，因此所有 Promise 必须在单次微任务队列内完成。

## 5. 资源库与云盘接入（从文案与类型推断）

- 本地文件夹（Documents / 文件 App）
- WebDAV（PROPFIND、Basic 认证、备用服务器）
- Emby（`Users/AuthenticateByName`、`Items`、`Shows/{id}/Episodes`、`Videos/{id}/stream`、`Sessions/Playing/Progress`）
- SMB（`AMSMB2`）
- 115 云盘（扫码授权，Open client_id，服务端 token 保存/刷新）
- 光鸭云盘（client_id + 服务端签名 + 回调）
- Drivemby（Rex × Drivemby 合作：邮箱绑定、自动整理/刮削、独立 Drivemby 资源库）
- 网盘目录扫描、匹配、播放链接获取；错误文案明确提到“备用服务器”“主服务器”“网盘 Provider”。

原版云盘接口地址与密钥由服务端/构建配置下发，IPA 中不包含可直接复用的完整凭据。重写版 `CloudDriveClient` 定义了一个中立的桥接协议（`/oauth/device/code`、`/oauth/device/token`、`/files`、`/files/{id}/playback`），由用户填写桥接地址即可接入自己的 115/光鸭/Drivemby 适配服务。

## 6. 功能点（从 `zh-Hans.lproj` 文案归纳）

- 首页：发现/资源库/我的三 Tab；首页模块化（继续观看、最近添加、待看、资源库横排、分类、日历、AI 发现、脚本模块）；首页配置编辑、导入导出、密码保护分享、iCloud 同步；大卡片/精选轮播、自适应图标颜色。
- 资源库：多种来源、扫描、匹配（网盘匹配）、分类（原画/文件/离线/网盘）、Trakt 播放上报、iCloud 同步开关、Drivemby 关联。
- 详情：TMDB 元数据、演员/部门、播出日历、每集进度、字幕搜索/关联、图片、待看、标记已看、队列。
- 播放：App 内核 / 系统 AVPlayer / 杜比直通引擎；画中画、倍速与长按倍速、HDR 增强、DV7→DV8.1、SDR→HDR、杜比亮度、字幕 HDR、字幕样式/ASS 覆写、音轨 AI 识别字幕、字幕翻译、弹幕、跳过片头？、队列、离线缓存。
- 字幕：外挂/内嵌、ASS 特效、语言偏好、AI 模型下载（按语言/内存降级）、字幕搜索、缓存、音频识别模型管理。
- 弹幕：弹弹play 及兼容服务、多服务器、弹幕缓存、XML 导入、弹幕样式。
- 环境：多环境、独立资源库/首页/记录、PIN 键盘、Face ID、后台自动锁定、环境隐藏、设备类型限制、iCloud 同步。
- 追剧：待看票根、播出日历、通知绑定、Trakt 日历、已看同步。
- 同步与备份：iCloud 私有库、重置云端、上传/下载、覆盖恢复、本地备份导出、反馈中心、推送订阅。
- PRO：免费版 1 环境/1 资源库/每日 3 次播放；PRO 解锁多环境/多资源库/AI 字幕/Drivemby 赠送；订单绑定 iCloud；恢复购买。
- 其他：新手引导、小恐龙徽章（Rex 小恐龙养成）、诊断、反馈会话、Trakt OAuth。

## 7. 原版最低 iOS 17 的典型 API（推断与符号印证）

从类型名和链接库看，原版使用了 iOS 17+ 才能编译/运行的能力：
- `Observation` / `@Observable`（SwiftUI 状态）
- `SwiftData` 或类似新持久化（`RexData`、`RexDataGenerations`）
- `ContentUnavailableView`、`TipKit`、`Symbols`（Symbol Effects）
- `Translation`（iOS 17.4+，弱链接）
- `RealityFoundation`（空间计算相关，弱链接/条件编译）
- `StoreKit` 新 API、`PhotosUI` 新 API、`UIHostingConfiguration` 等

重写版全部替换为 iOS 16 可用的实现，详见 `docs/IOS16_ADAPTATION.md`。
