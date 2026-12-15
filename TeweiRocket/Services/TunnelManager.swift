import Foundation
import NetworkExtension
import SwiftUI

/// VPN 配置管理：把选中节点生成的 sing-box 配置写入 App Group，
/// 再通过 NETunnelProviderManager 保存并连接/断开 PacketTunnel 扩展。
@MainActor
final class TunnelManager: ObservableObject {
    @Published var status: NEVPNStatus = .invalid
    @Published var connectedDate: Date?
    @Published var lastError: String?
    @Published var isBusy = false

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    var statusDisplayName: String {
        switch status {
        case .invalid: return "未配置"
        case .disconnected: return "未连接"
        case .connecting: return "连接中"
        case .connected: return "已连接"
        case .reasserting: return "重新连接中"
        case .disconnecting: return "断开中"
        @unknown default: return "未知状态"
        }
    }

    var isConnected: Bool { status == .connected }
    var isTransitioning: Bool {
        status == .connecting || status == .disconnecting || status == .reasserting
    }

    init() {
        Task { await loadManager() }
    }

    /// 重签名工具经常改写 Bundle ID，所以扩展 ID 不能写死：
    /// 运行时扫描 App 包内 PlugIns/*.appex，读其 Info.plist 的 CFBundleIdentifier。
    static func discoverTunnelBundleIdentifier() -> String {
        let plugInsURL = Bundle.main.bundleURL.appendingPathComponent("PlugIns")
        if let contents = try? FileManager.default.contentsOfDirectory(
            at: plugInsURL, includingPropertiesForKeys: nil) {
            for url in contents where url.pathExtension == "appex" {
                let infoURL = url.appendingPathComponent("Info.plist")
                if let data = try? Data(contentsOf: infoURL),
                   let plist = try? PropertyListSerialization.propertyList(
                       from: data, options: [], format: nil) as? [String: Any],
                   let identifier = plist["CFBundleIdentifier"] as? String,
                   !identifier.isEmpty {
                    return identifier
                }
            }
        }
        // 扫描不到时退回占位 ID（开发期直装 Xcode 工程时用）
        if let appID = Bundle.main.bundleIdentifier {
            return appID + ".PacketTunnel"
        }
        return SharedConstants.tunnelBundleIdentifier
    }

    func loadManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            let tunnelID = Self.discoverTunnelBundleIdentifier()
            manager = managers.first {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?
                    .providerBundleIdentifier == tunnelID
            } ?? managers.first
            observeStatus()
            refreshStatus()
        } catch {
            lastError = "读取 VPN 配置失败：\(error.localizedDescription)"
        }
    }

    private func observeStatus() {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshStatus() }
        }
    }

    private func refreshStatus() {
        status = manager?.connection.status ?? .invalid
        connectedDate = manager?.connection.connectedDate
    }

    /// 写入共享配置并连接。node/mode 由界面传入。
    func connect(node: ProxyNode, mode: RoutingMode) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        lastError = nil
        do {
            let configJSON = try SingBoxConfigBuilder.buildConfigJSON(node: node, mode: mode)
            try writeSharedConfig(configJSON)

            let tunnelManager = manager ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = Self.discoverTunnelBundleIdentifier()
            proto.serverAddress = node.server
            // 配置内容同时通过 providerConfiguration 备份一份：
            // App Group 未开通时扩展也能拿到配置（扩展优先读共享文件）。
            proto.providerConfiguration = [
                "configContent": configJSON,
                "nodeName": node.displayName,
                "routingMode": mode.rawValue
            ]
            tunnelManager.protocolConfiguration = proto
            tunnelManager.localizedDescription = "特威火箭"
            tunnelManager.isEnabled = true
            try await tunnelManager.saveToPreferences()
            try await tunnelManager.loadFromPreferences()
            manager = tunnelManager
            observeStatus()
            try tunnelManager.connection.startVPNTunnel()
            refreshStatus()
        } catch {
            lastError = "连接失败：\(error.localizedDescription)"
            refreshStatus()
        }
    }

    func disconnect() {
        manager?.connection.stopVPNTunnel()
        refreshStatus()
    }

    private func writeSharedConfig(_ configJSON: String) throws {
        guard let container = NodeStore.sharedContainerURL else {
            // App Group 未开通时不阻断：扩展会用 providerConfiguration 里的配置。
            return
        }
        let url = container.appendingPathComponent(SharedConstants.configFileName)
        try Data(configJSON.utf8).write(to: url, options: .atomic)
    }

    /// 读扩展写回的状态（启动时间/错误），用于仪表盘与日志页。
    static func readExtensionStatus() -> [String: String] {
        guard let container = NodeStore.sharedContainerURL else { return [:] }
        let url = container.appendingPathComponent(SharedConstants.statusFileName)
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var result: [String: String] = [:]
        for (key, value) in object {
            result[key] = "\(value)"
        }
        return result
    }

    static func readEngineLog(maxBytes: Int = 64 * 1024) -> String {
        guard let container = NodeStore.sharedContainerURL else {
            return "未开通 App Group，无法读取扩展日志。\n请确认签名证书包含 App Group：\(SharedConstants.appGroupIdentifier)"
        }
        let url = container.appendingPathComponent(SharedConstants.engineLogFileName)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return "暂无引擎日志。连接一次后再回来查看。"
        }
        let tail = data.suffix(maxBytes)
        return String(data: tail, encoding: .utf8) ?? "日志内容无法解码"
    }
}
