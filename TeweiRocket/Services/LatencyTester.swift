import Foundation
import Network

/// 节点延迟测量：直连 TCP 握手耗时（毫秒）。
/// 这是真实测量值，但测的是「手机到节点服务器的 TCP 连接延迟」，
/// 不是经代理转发后的延迟；Hysteria2 等 UDP 协议测不出来会显示失败。
/// 界面上会如实标注，不编造数字。
enum LatencyTester {
    static func measureTCP(host: String, port: Int, timeout: TimeInterval = 5) async -> Int? {
        guard port >= 1, port <= 65535,
              let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return nil
        }
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: nwPort,
            using: .tcp
        )
        let start = Date()
        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var finished = false
            func finish(_ value: Int?) {
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    finish(max(ms, 1))
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                finish(nil)
            }
        }
    }

    /// 并发测一组节点，结果通过回调逐个返回（便于界面刷新）。
    static func measure(nodes: [ProxyNode],
                        onResult: @escaping @MainActor (UUID, Int?) -> Void) {
        Task {
            await withTaskGroup(of: Void.self) { group in
                for node in nodes {
                    group.addTask {
                        let ms = await measureTCP(host: node.server, port: node.port)
                        await onResult(node.id, ms)
                    }
                }
            }
        }
    }
}
