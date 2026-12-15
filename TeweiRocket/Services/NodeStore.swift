import Foundation
import SwiftUI

/// 配置与节点的持久化存储。
/// 数据存在 App Group 共享容器（签名开通 App Group 时），否则退回 App 文档目录；
/// 这样扩展也能读到同一份数据，界面在未开通 App Group 时也不会崩。
@MainActor
final class NodeStore: ObservableObject {
    @Published var profiles: [ProxyProfile] = []
    @Published var selectedProfileID: UUID?
    @Published var selectedNodeID: UUID?
    @Published var routingMode: RoutingMode = .rule
    /// TCP 直连延迟测量结果（毫秒），key 为节点 id。-1 表示超时/失败。
    @Published var latencies: [UUID: Int] = [:]
    @Published var lastImportMessage: String?

    private struct PersistedState: Codable {
        var profiles: [ProxyProfile]
        var selectedProfileID: UUID?
        var selectedNodeID: UUID?
        var routingMode: RoutingMode
    }

    static var sharedContainerURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedConstants.appGroupIdentifier
        )
    }

    static var storageDirectoryURL: URL {
        if let container = sharedContainerURL {
            return container
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return documents ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    private var stateFileURL: URL {
        Self.storageDirectoryURL.appendingPathComponent(SharedConstants.profilesFileName)
    }

    init() {
        load()
    }

    // MARK: - 选择状态

    var selectedProfile: ProxyProfile? {
        profiles.first { $0.id == selectedProfileID } ?? profiles.first
    }

    var selectedNode: ProxyNode? {
        guard let profile = selectedProfile else { return nil }
        return profile.nodes.first { $0.id == selectedNodeID } ?? profile.nodes.first
    }

    var allNodesCount: Int {
        profiles.reduce(0) { $0 + $1.nodes.count }
    }

    func selectProfile(_ profile: ProxyProfile) {
        selectedProfileID = profile.id
        if selectedNodeID == nil || !profile.nodes.contains(where: { $0.id == selectedNodeID }) {
            selectedNodeID = profile.nodes.first?.id
        }
        save()
    }

    func selectNode(_ node: ProxyNode, in profile: ProxyProfile) {
        selectedProfileID = profile.id
        selectedNodeID = node.id
        save()
    }

    func setRoutingMode(_ mode: RoutingMode) {
        routingMode = mode
        save()
    }

    // MARK: - 导入

    /// 把解析结果存成一个新配置；同名订阅 URL 再次导入时更新原配置。
    @discardableResult
    func importNodes(_ nodes: [ProxyNode], name: String, sourceType: String,
                     sourceURL: String = "") -> ProxyProfile? {
        let deduped = Self.dedupe(nodes)
        guard !deduped.isEmpty else { return nil }
        if !sourceURL.isEmpty,
           let index = profiles.firstIndex(where: { $0.sourceURL == sourceURL }) {
            profiles[index].nodes = deduped
            profiles[index].updatedAt = Date()
            if !name.isEmpty { profiles[index].name = name }
            let profile = profiles[index]
            selectProfile(profile)
            return profile
        }
        let profile = ProxyProfile(
            name: name.isEmpty ? "导入的配置 \(profiles.count + 1)" : name,
            sourceType: sourceType,
            sourceURL: sourceURL,
            nodes: deduped
        )
        profiles.append(profile)
        selectProfile(profile)
        return profile
    }

    static func dedupe(_ nodes: [ProxyNode]) -> [ProxyNode] {
        var seen = Set<String>()
        var result: [ProxyNode] = []
        for node in nodes {
            if seen.insert(node.dedupeKey).inserted {
                result.append(node)
            }
        }
        return result
    }

    // MARK: - 编辑 / 删除

    func deleteProfile(_ profile: ProxyProfile) {
        profiles.removeAll { $0.id == profile.id }
        if selectedProfileID == profile.id {
            selectedProfileID = profiles.first?.id
            selectedNodeID = profiles.first?.nodes.first?.id
        }
        save()
    }

    func renameProfile(_ profile: ProxyProfile, to name: String) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index].name = name
        save()
    }

    func deleteNode(_ node: ProxyNode, in profile: ProxyProfile) {
        guard let pIndex = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[pIndex].nodes.removeAll { $0.id == node.id }
        if selectedNodeID == node.id {
            selectedNodeID = profiles[pIndex].nodes.first?.id
        }
        save()
    }

    func updateNode(_ node: ProxyNode, in profile: ProxyProfile) {
        guard let pIndex = profiles.firstIndex(where: { $0.id == profile.id }),
              let nIndex = profiles[pIndex].nodes.firstIndex(where: { $0.id == node.id })
        else { return }
        profiles[pIndex].nodes[nIndex] = node
        profiles[pIndex].updatedAt = Date()
        save()
    }

    func addManualNode(_ node: ProxyNode) {
        if let index = profiles.firstIndex(where: { $0.sourceType == "manual" }) {
            profiles[index].nodes.append(node)
            profiles[index].updatedAt = Date()
            selectNode(node, in: profiles[index])
        } else {
            importNodes([node], name: "手动添加", sourceType: "manual")
            if let profile = selectedProfile {
                selectNode(node, in: profile)
            }
        }
    }

    // MARK: - 备份导出

    /// 导出全部配置为 JSON（备份用，含节点凭据，界面上会提醒妥善保管）。
    func exportBackupJSON() -> String {
        let state = PersistedState(
            profiles: profiles,
            selectedProfileID: selectedProfileID,
            selectedNodeID: selectedNodeID,
            routingMode: routingMode
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    func importBackupJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let state = try? decoder.decode(PersistedState.self, from: data) else {
            return false
        }
        profiles = state.profiles
        selectedProfileID = state.selectedProfileID
        selectedNodeID = state.selectedNodeID
        routingMode = state.routingMode
        save()
        return true
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: stateFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let state = try? decoder.decode(PersistedState.self, from: data) else { return }
        profiles = state.profiles
        selectedProfileID = state.selectedProfileID
        selectedNodeID = state.selectedNodeID
        routingMode = state.routingMode
    }

    func save() {
        let state = PersistedState(
            profiles: profiles,
            selectedProfileID: selectedProfileID,
            selectedNodeID: selectedNodeID,
            routingMode: routingMode
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: stateFileURL, options: .atomic)
    }
}
