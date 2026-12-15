import Foundation

/// 特威火箭 Tewei Rocket —— 原创 iOS 代理客户端
/// 本文件只依赖 Foundation，可在 Linux 上用 swiftc 直接编译跑解析器测试。

public enum ProxyProtocol: String, Codable, CaseIterable, Hashable {
    case vmess
    case vless
    case shadowsocks
    case trojan
    case socks5
    case http
    case hysteria2

    public var displayName: String {
        switch self {
        case .vmess: return "VMess"
        case .vless: return "VLESS"
        case .shadowsocks: return "Shadowsocks"
        case .trojan: return "Trojan"
        case .socks5: return "SOCKS5"
        case .http: return "HTTP"
        case .hysteria2: return "Hysteria2"
        }
    }
}

/// 出站模式，对应仪表盘顶部的「规则 / 全局 / 直连」分段切换。
public enum RoutingMode: String, Codable, CaseIterable, Hashable {
    case rule
    case global
    case direct

    public var displayName: String {
        switch self {
        case .rule: return "规则"
        case .global: return "全局"
        case .direct: return "直连"
        }
    }

    public var detail: String {
        switch self {
        case .rule: return "中国大陆域名/IP 直连，其余走当前节点"
        case .global: return "全部流量走当前节点（局域网除外）"
        case .direct: return "全部流量直连，不走节点"
        }
    }
}

public struct ProxyNode: Identifiable, Codable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var proto: ProxyProtocol
    public var server: String
    public var port: Int
    public var uuid: String
    public var password: String
    public var username: String
    /// Shadowsocks 加密方式 / VMess security
    public var method: String
    public var alterId: Int
    /// VLESS flow，如 xtls-rprx-vision
    public var flow: String
    /// 传输层：tcp / ws / grpc / http / httpupgrade / quic
    public var network: String
    public var tlsEnabled: Bool
    public var sni: String
    /// WebSocket / HTTP 传输的 Host 头
    public var host: String
    /// WebSocket / HTTP 传输路径
    public var path: String
    /// gRPC serviceName
    public var serviceName: String
    public var alpn: [String]
    /// uTLS 指纹，如 chrome
    public var fingerprint: String
    public var realityPublicKey: String
    public var realityShortId: String
    public var allowInsecure: Bool
    /// Shadowsocks plugin，如 obfs-local / v2ray-plugin
    public var plugin: String
    public var pluginOpts: String
    /// Hysteria2 obfs
    public var obfsType: String
    public var obfsPassword: String
    public var upMbps: Int
    public var downMbps: Int
    /// Hysteria2 端口跳跃，如 20000:30000
    public var serverPorts: String
    /// 导入时的原始链接（手动填写时为空）
    public var rawLink: String

    public init(
        id: UUID = UUID(),
        name: String = "",
        proto: ProxyProtocol = .vmess,
        server: String = "",
        port: Int = 443,
        uuid: String = "",
        password: String = "",
        username: String = "",
        method: String = "",
        alterId: Int = 0,
        flow: String = "",
        network: String = "tcp",
        tlsEnabled: Bool = false,
        sni: String = "",
        host: String = "",
        path: String = "",
        serviceName: String = "",
        alpn: [String] = [],
        fingerprint: String = "",
        realityPublicKey: String = "",
        realityShortId: String = "",
        allowInsecure: Bool = false,
        plugin: String = "",
        pluginOpts: String = "",
        obfsType: String = "",
        obfsPassword: String = "",
        upMbps: Int = 0,
        downMbps: Int = 0,
        serverPorts: String = "",
        rawLink: String = ""
    ) {
        self.id = id
        self.name = name
        self.proto = proto
        self.server = server
        self.port = port
        self.uuid = uuid
        self.password = password
        self.username = username
        self.method = method
        self.alterId = alterId
        self.flow = flow
        self.network = network
        self.tlsEnabled = tlsEnabled
        self.sni = sni
        self.host = host
        self.path = path
        self.serviceName = serviceName
        self.alpn = alpn
        self.fingerprint = fingerprint
        self.realityPublicKey = realityPublicKey
        self.realityShortId = realityShortId
        self.allowInsecure = allowInsecure
        self.plugin = plugin
        self.pluginOpts = pluginOpts
        self.obfsType = obfsType
        self.obfsPassword = obfsPassword
        self.upMbps = upMbps
        self.downMbps = downMbps
        self.serverPorts = serverPorts
        self.rawLink = rawLink
    }

    public var displayName: String {
        name.isEmpty ? "\(proto.displayName) \(server):\(port)" : name
    }

    /// 返回中文校验错误列表，空数组表示可用。
    public func validationErrors() -> [String] {
        var errors: [String] = []
        if server.trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("服务器地址不能为空")
        }
        if port < 1 || port > 65535 {
            errors.append("端口必须在 1–65535 之间")
        }
        switch proto {
        case .vmess, .vless:
            if uuid.trimmingCharacters(in: .whitespaces).isEmpty {
                errors.append("\(proto.displayName) 需要填写 UUID")
            }
        case .shadowsocks:
            if method.isEmpty { errors.append("Shadowsocks 需要填写加密方式") }
            if password.isEmpty { errors.append("Shadowsocks 需要填写密码") }
        case .trojan, .hysteria2:
            if password.isEmpty { errors.append("\(proto.displayName) 需要填写密码") }
        case .socks5, .http:
            break
        }
        return errors
    }

    /// 去重指纹：同一协议+服务器+端口+凭据视为同一节点。
    public var dedupeKey: String {
        [proto.rawValue, server.lowercased(), String(port), uuid, password, username, method]
            .joined(separator: "|")
    }
}

/// 一个「配置」：一次导入（订阅 URL / 文件 / 粘贴 / 扫码 / 手动）得到的一组节点。
/// 对应配置页的卡片列表。
public struct ProxyProfile: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    /// subscription / file / paste / qr / manual
    public var sourceType: String
    public var sourceURL: String
    public var updatedAt: Date
    public var nodes: [ProxyNode]

    public init(
        id: UUID = UUID(),
        name: String,
        sourceType: String = "manual",
        sourceURL: String = "",
        updatedAt: Date = Date(),
        nodes: [ProxyNode] = []
    ) {
        self.id = id
        self.name = name
        self.sourceType = sourceType
        self.sourceURL = sourceURL
        self.updatedAt = updatedAt
        self.nodes = nodes
    }

    public var sourceTypeDisplayName: String {
        switch sourceType {
        case "subscription": return "订阅"
        case "file": return "文件导入"
        case "paste": return "粘贴导入"
        case "qr": return "扫码导入"
        case "manual": return "手动添加"
        default: return sourceType
        }
    }
}

public enum SharedConstants {
    /// 历史 App Group 标识：当前 entitlements 不申请 App Group，仅保留作
    /// containerURL 回退探测；为 nil 时节点存沙盒、配置走 providerConfiguration。
    public static let appGroupIdentifier = "group.cn.teweikj.teweirocket"
    public static let appBundleIdentifier = "cn.teweikj.teweirocket"
    public static let tunnelBundleIdentifier = "cn.teweikj.teweirocket.PacketTunnel"
    /// 共享容器里当前 sing-box 配置文件名，主 App 写、扩展读。
    public static let configFileName = "current-config.json"
    /// 扩展写回的状态文件（启动时间/节点/模式/错误），主 App 读。
    public static let statusFileName = "tunnel-status.json"
    public static let profilesFileName = "profiles.json"
    public static let engineLogFileName = "engine.log"
}
