import SwiftUI

struct PlaybackSettingsView: View {
    @EnvironmentObject private var store: RexStore

    private let speedOptions: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]

    var body: some View {
        Form {
            Section {
                Picker("播放内核", selection: valueBinding(\.playbackEngine)) {
                    ForEach(PlaybackEngine.allCases) { engine in
                        Text(engine.label).tag(engine)
                    }
                }
                Picker("默认倍速", selection: valueBinding(\.defaultSpeed)) {
                    ForEach(speedOptions, id: \.self) { rate in
                        Text(speedLabel(rate)).tag(rate)
                    }
                }
                Toggle("自动播放下一集", isOn: boolBinding(\.autoPlayNext))
                Toggle("自动开启画中画", isOn: boolBinding(\.autoPiP))
                Toggle("记住每个视频的倍速", isOn: boolBinding(\.rememberSpeedPerVideo))
            } header: {
                Text("播放")
            } footer: {
                Text("本重写版默认使用系统 AVPlayer 内核，兼容 iOS 16；FFmpeg 内核需要额外集成 KSPlayer/FFmpeg 包，未集成时自动回退到 AVPlayer。")
            }

            Section {
                Toggle("环绕声音频引擎", isOn: boolBinding(\.preferHiFiAudioEngine))
            } header: {
                Text("音频")
            } footer: {
                Text("优先按多声道布局处理音轨；系统不支持时会自动回退到标准立体声输出。")
            }

            Section {
                Toggle("HDR 增强层", isOn: boolBinding(\.hdrEnhancement))
                Toggle("杜比视界动态映射", isOn: boolBinding(\.dolbyVisionToneMap))
                Toggle("杜比 DV7 转 DV8.1", isOn: boolBinding(\.dv7ToDV81))
                Toggle("SDR 转 HDR（实验）", isOn: boolBinding(\.sdrToHDR))
            } header: {
                Text("画质与动态范围")
            } footer: {
                Text("这些开关会记录用户偏好；iOS 16 上是否生效取决于片源、设备屏幕与 AVPlayer 对 HDR/Dolby Vision 的支持，超出系统能力时会按系统默认方式显示。")
            }

            Section {
                Toggle("显示弹幕", isOn: boolBinding(\.danmuEnabled))
                VStack(alignment: .leading) {
                    Text("弹幕不透明度：\(Int(store.settings.danmuOpacity * 100))%")
                        .font(.caption)
                        .foregroundStyle(RexTheme.textSecondary)
                    Slider(value: valueBinding(\.danmuOpacity), in: 0.2...1.0)
                }
                Stepper("弹幕字号：\(Int(store.settings.danmuFontSize))", value: valueBinding(\.danmuFontSize), in: 12...28, step: 1)
                RexTextInput(title: "自定义弹幕服务器", text: valueBinding(\.danmuServer), placeholder: "留空使用弹弹play 默认接口")
            } header: {
                Text("弹幕")
            } footer: {
                Text("弹幕由「脚本模块」中的弹幕模块提供（官方模块 rex.danmu）。未启用任何弹幕模块时不会加载弹幕。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(RexTheme.background)
        .navigationTitle("播放设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func speedLabel(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.001 { return "\(Int(value))x" }
        return String(format: "%.2gx", value)
    }

    private func boolBinding(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.updateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func valueBinding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.updateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }
}
