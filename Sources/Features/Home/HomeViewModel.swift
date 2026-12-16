import Foundation
import UIKit
import Combine

struct ModuleShelfState: Equatable {
    var isLoading: Bool = false
    var items: [MediaItem] = []
    var error: String?
    var logs: [String] = []
}

final class HomeViewModel: ObservableObject {
    @Published private(set) var moduleStates: [String: ModuleShelfState] = [:]
    private var loadedSignature: String = ""
    private var loadingWidgetIDs = Set<String>()

    func reloadIfNeeded(widgets: [HomeWidget], store: RexStore, force: Bool = false) {
        let signature = widgets.map { widget in
            "\(widget.id)|\(widget.kind.rawValue)|\(widget.moduleID ?? "")|\(widget.functionID ?? "")|\(widget.params.description)"
        }.joined(separator: ",") + "|" + store.settings.metadataLanguage + "|" + "\(store.modules.count)"
        if !force && signature == loadedSignature { return }
        loadedSignature = signature
        for widget in widgets where widget.kind == .scriptFunction {
            loadModuleShelf(widget: widget, store: store, force: force)
        }
    }

    func loadModuleShelf(widget: HomeWidget, store: RexStore, force: Bool = false) {
        guard let moduleID = widget.moduleID, let functionID = widget.functionID else { return }
        if !force && (moduleStates[widget.id]?.isLoading ?? false) { return }
        if loadingWidgetIDs.contains(widget.id) { return }
        loadingWidgetIDs.insert(widget.id)
        moduleStates[widget.id] = ModuleShelfState(isLoading: true, items: moduleStates[widget.id]?.items ?? [], error: nil, logs: [])

        let params = buildParams(widget: widget, store: store)
        Task {
            do {
                let result = try await ModuleManager.shared.callFunction(moduleID: moduleID, functionID: functionID, params: params)
                let items = ModuleManager.shared.mapModuleItems(result.value, moduleID: moduleID)
                await MainActor.run {
                    self.loadingWidgetIDs.remove(widget.id)
                    let emptyMessage: String? = items.isEmpty
                        ? "模块没有返回内容（\(ModuleManager.shared.describeRawShape(result.value))）"
                        : nil
                    self.moduleStates[widget.id] = ModuleShelfState(isLoading: false, items: items, error: emptyMessage, logs: result.logs)
                }
            } catch {
                await MainActor.run {
                    self.loadingWidgetIDs.remove(widget.id)
                    self.moduleStates[widget.id] = ModuleShelfState(isLoading: false, items: [], error: error.localizedDescription, logs: [])
                }
            }
        }
    }

    func logs(for widgetID: String) -> [String] {
        moduleStates[widgetID]?.logs ?? []
    }

    private func buildParams(widget: HomeWidget, store: RexStore) -> [String: Any] {
        var params: [String: Any] = [:]
        if let module = store.module(id: widget.moduleID),
           let function = module.metadata?.modules?.first(where: { $0.id == widget.functionID || $0.functionName == widget.functionID }) {
            for param in function.params ?? [] {
                if let custom = widget.params[param.name], !custom.isEmpty {
                    params[param.name] = custom
                    continue
                }
                let type = (param.type ?? "").lowercased()
                if type == "page" {
                    params[param.name] = param.value ?? "1"
                } else if type == "language" {
                    params[param.name] = param.value ?? store.settings.metadataLanguage
                } else if type == "userid" || type == "user_id" {
                    params[param.name] = param.value ?? (UIDevice.current.identifierForVendor?.uuidString ?? "")
                } else if type == "enumeration" {
                    params[param.name] = param.value ?? param.enumOptions?.first?.value ?? ""
                } else if let value = param.value {
                    params[param.name] = value
                } else {
                    switch param.name {
                    case "language": params[param.name] = store.settings.metadataLanguage
                    case "userId", "user_id": params[param.name] = UIDevice.current.identifierForVendor?.uuidString ?? ""
                    case "page": params[param.name] = "1"
                    default: break
                    }
                }
            }
        }
        for (key, value) in widget.params where !value.isEmpty {
            params[key] = value
        }
        return params
    }

    /// 从剧集条目的播出日期生成本地追剧日历。
    func refreshCalendar(store: RexStore) {
        var entries: [CalendarEntry] = []
        for watch in store.watchlist {
            guard watch.media.kind == .series else { continue }
            let episodes = store.episodes(seriesID: watch.media.id)
            for episode in episodes where episode.airDate != nil {
                guard let airDate = episode.airDate else { continue }
                entries.append(CalendarEntry(
                    id: episode.id,
                    seriesID: watch.media.id,
                    seriesTitle: watch.media.title,
                    seasonNumber: episode.seasonNumber,
                    episodeNumber: episode.episodeNumber,
                    episodeTitle: episode.title,
                    airDate: airDate,
                    posterPath: watch.media.posterPath,
                    remotePosterURL: watch.media.remotePosterURL,
                    isWatched: store.playbackRecord(for: episode.id)?.watched ?? false
                ))
            }
        }
        entries.sort { $0.airDate < $1.airDate }
        if entries.count != store.calendarEntries.count || entries.map(\.id) != store.calendarEntries.map(\.id) {
            store.replaceCalendarEntries(entries)
        }
    }
}
