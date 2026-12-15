import Foundation
import Libbox
import NetworkExtension
import os.log

/// Packet Tunnel 扩展入口：用 sing-box libbox（锁定 v1.13.14）启动隧道核心。
/// API 依据上游 experimental/libbox 源码核对：
/// LibboxSetup(SetupOptions) / LibboxNewCommandServer(handler, platform) /
/// commandServer.start() / startOrReloadService(config, options:) /
/// closeService() / close() / pause() / wake()。
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let logger = Logger(subsystem: "cn.teweikj.teweirocket", category: "PacketTunnel")

    private var commandServer: LibboxCommandServer?
    private var platformInterface: ExtensionPlatformInterface?
    private let serviceQueue = DispatchQueue(label: "cn.teweikj.teweirocket.service")

    private var sharedContainerURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedConstants.appGroupIdentifier
        )
    }

    override func startTunnel(options: [String: NSObject]?) async throws {
        let configContent = try loadConfigContent(startOptions: options)

        let container = sharedContainerURL
        let basePath = container?.path ?? NSTemporaryDirectory()
        let workingPath = (container?.appendingPathComponent("Working").path)
            ?? (NSTemporaryDirectory() + "Working")
        let tempPath = (container?.appendingPathComponent("Temp").path)
            ?? NSTemporaryDirectory()
        for path in [basePath, workingPath, tempPath] {
            try? FileManager.default.createDirectory(
                atPath: path, withIntermediateDirectories: true)
        }

        // 引擎日志重定向到共享容器，主 App「工具 → 引擎日志」可查看
        if let container {
            var logError: NSError?
            LibboxRedirectStderr(
                container.appendingPathComponent(SharedConstants.engineLogFileName).path,
                &logError
            )
            if let logError {
                Self.logger.error("redirect stderr failed: \(logError.localizedDescription)")
            }
        }

        let setup = LibboxSetupOptions()
        setup.basePath = basePath
        setup.workingPath = workingPath
        setup.tempPath = tempPath
        setup.fixAndroidStack = false
        setup.commandServerListenPort = 0
        setup.commandServerSecret = ""
        setup.logMaxLines = 3000
        setup.debug = false
        var setupError: NSError?
        LibboxSetup(setup, &setupError)
        if let setupError {
            throw setupError
        }

        let platform = ExtensionPlatformInterface(provider: self)
        platformInterface = platform

        var serverError: NSError?
        guard let server = LibboxNewCommandServer(platform, platform, &serverError) else {
            throw serverError ?? NSError(
                domain: "TeweiRocket", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "libbox 创建命令服务失败"])
        }
        commandServer = server
        do {
            try server.start()
            try server.startOrReloadService(configContent, options: LibboxOverrideOptions())
        } catch {
            writeStatus(state: "error", message: error.localizedDescription)
            throw error
        }

        let providerConfig = (protocolConfiguration as? NETunnelProviderProtocol)?
            .providerConfiguration
        writeStatus(
            state: "connected",
            message: "隧道已启动",
            nodeName: providerConfig?["nodeName"] as? String ?? "",
            routingMode: providerConfig?["routingMode"] as? String ?? ""
        )
        Self.logger.info("tunnel started")
    }

    override func stopTunnel(with reason: NEProviderStopReason) async {
        writeStatus(state: "disconnected", message: "隧道已停止（\(reason.rawValue)）")
        await withCheckedContinuation { continuation in
            serviceQueue.async { [self] in
                if let server = commandServer {
                    try? server.closeService()
                    server.close()
                }
                commandServer = nil
                platformInterface?.reset()
                platformInterface = nil
                continuation.resume()
            }
        }
    }

    override func handleAppMessage(_ messageData: Data) async -> Data? {
        // 主 App 可发来新配置 JSON 热重载；其它消息返回当前状态。
        if let text = String(data: messageData, encoding: .utf8),
           text.contains("\"outbounds\""),
           let server = commandServer {
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    serviceQueue.async {
                        do {
                            try server.startOrReloadService(
                                text, options: LibboxOverrideOptions())
                            continuation.resume()
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                }
                return "ok".data(using: .utf8)
            } catch {
                return error.localizedDescription.data(using: .utf8)
            }
        }
        if let container = sharedContainerURL {
            let url = container.appendingPathComponent(SharedConstants.statusFileName)
            return try? Data(contentsOf: url)
        }
        return nil
    }

    override func sleep() async {
        commandServer?.pause()
    }

    override func wake() {
        commandServer?.wake()
    }

    // MARK: - 配置读取

    /// 优先用 providerConfiguration 里的配置（与本次连接严格对应），
    /// 其次读 App Group 共享文件，最后看 startTunnel 的 options。
    private func loadConfigContent(startOptions: [String: NSObject]?) throws -> String {
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration?["configContent"] as? String,
           !config.isEmpty {
            return config
        }
        if let container = sharedContainerURL {
            let url = container.appendingPathComponent(SharedConstants.configFileName)
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                return text
            }
        }
        if let config = startOptions?["configContent"] as? String, !config.isEmpty {
            return config
        }
        throw NSError(
            domain: "TeweiRocket", code: -2,
            userInfo: [NSLocalizedDescriptionKey:
                "没有找到隧道配置。请回到 App 选择节点后重新连接；"
                + "若一直失败，检查签名是否开通 App Group \(SharedConstants.appGroupIdentifier)"])
    }

    private func writeStatus(state: String, message: String,
                             nodeName: String = "", routingMode: String = "") {
        guard let container = sharedContainerURL else { return }
        let formatter = ISO8601DateFormatter()
        let status: [String: String] = [
            "state": state,
            "message": message,
            "nodeName": nodeName,
            "routingMode": routingMode,
            "updatedAt": formatter.string(from: Date()),
            "coreVersion": "sing-box v1.13.14"
        ]
        if let data = try? JSONSerialization.data(
            withJSONObject: status, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(
                to: container.appendingPathComponent(SharedConstants.statusFileName),
                options: .atomic)
        }
    }

    /// 供 PlatformInterface 的 serviceStop 回调使用
    func stopFromCore() {
        writeStatus(state: "disconnected", message: "核心请求停止隧道")
        cancelTunnelWithError(nil)
    }

    func reloadFromCore() throws {
        guard let server = commandServer else { return }
        let config = try loadConfigContent(startOptions: nil)
        try server.startOrReloadService(config, options: LibboxOverrideOptions())
    }
}
