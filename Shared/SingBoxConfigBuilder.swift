import Foundation

/// 把选中的节点转换成 sing-box（锁定 v1.13.14）JSON 配置。
/// 配置结构依据上游 docs/configuration 与 docs/manual/proxy/client.md 核对：
/// - DNS 使用 1.12+ 新格式 servers（type/tag/server/detour）
/// - route 规则使用 action: sniff / hijack-dns，ip_is_private 直连
/// - 规则模式使用官方远程 rule-set（geosite-geolocation-cn / geoip-cn），
///   首次连接需要能下载 rule-set，缓存到 cache_file；下载失败时连接会报错，
///   这是如实行为，README 有说明。全局/直连模式不依赖 rule-set。
public enum SingBoxConfigBuilder {

    public static let proxyTag = "proxy"
    public static let directTag = "direct"

    public static func buildConfig(node: ProxyNode, mode: RoutingMode) -> [String: Any] {
        var config: [String: Any] = [:]
        config["log"] = ["level": "info", "timestamp": true]
        config["dns"] = buildDNS(mode: mode)
        config["inbounds"] = [buildTunInbound()]
        config["outbounds"] = [buildOutbound(node: node), ["type": "direct", "tag": directTag]]
        config["route"] = buildRoute(mode: mode)
        config["experimental"] = [
            "cache_file": ["enabled": true, "store_rdrc": true]
        ]
        return config
    }

    public static func buildConfigJSON(node: ProxyNode, mode: RoutingMode) throws -> String {
        let config = buildConfig(node: node, mode: mode)
        let data = try JSONSerialization.data(
            withJSONObject: config,
            options: [.prettyPrinted, .sortedKeys]
        )
        guard let text = String(data: data, encoding: .utf8) else {
            throw NodeLinkParser.ParseFailure("生成 sing-box 配置失败")
        }
        return text
    }

    // MARK: - DNS

    private static func buildDNS(mode: RoutingMode) -> [String: Any] {
        // remote: 经代理的 DoH；local: 直连的国内 DoH（规则模式给大陆域名用）
        // direct 模式下 remote 不走代理，避免直连模式还依赖节点。
        var remote: [String: Any] = [
            "type": "https",
            "tag": "remote",
            "server": "8.8.8.8"
        ]
        if mode != .direct {
            remote["detour"] = proxyTag
        }
        let local: [String: Any] = [
            "type": "https",
            "tag": "local",
            "server": "223.5.5.5",
            "detour": directTag
        ]
        var dns: [String: Any] = [
            "servers": [remote, local],
            "final": mode == .direct ? "local" : "remote",
            "strategy": "prefer_ipv4",
            "independent_cache": true
        ]
        if mode == .rule {
            dns["rules"] = [
                ["rule_set": "geosite-geolocation-cn", "server": "local"]
            ]
        }
        return dns
    }

    // MARK: - TUN 入站

    private static func buildTunInbound() -> [String: Any] {
        [
            "type": "tun",
            "tag": "tun-in",
            "address": ["172.19.0.1/30", "fdfe:dcba:9876::1/126"],
            "mtu": 9000,
            "auto_route": true,
            "strict_route": true,
            "stack": "mixed"
        ]
    }

    // MARK: - 路由

    private static func buildRoute(mode: RoutingMode) -> [String: Any] {
        var rules: [[String: Any]] = [
            ["action": "sniff"],
            ["protocol": "dns", "action": "hijack-dns"],
            ["ip_is_private": true, "outbound": directTag]
        ]
        var route: [String: Any] = [
            "default_domain_resolver": "local"
        ]
        switch mode {
        case .global:
            route["final"] = proxyTag
        case .direct:
            route["final"] = directTag
        case .rule:
            rules.append(["rule_set": "geosite-geolocation-cn", "outbound": directTag])
            rules.append([
                "type": "logical",
                "mode": "and",
                "rules": [
                    ["rule_set": "geoip-cn"],
                    ["rule_set": "geosite-geolocation-!cn", "invert": true]
                ],
                "outbound": directTag
            ])
            route["final"] = proxyTag
            route["rule_set"] = [
                [
                    "type": "remote",
                    "tag": "geoip-cn",
                    "format": "binary",
                    "url": "https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-cn.srs",
                    "download_detour": directTag
                ],
                [
                    "type": "remote",
                    "tag": "geosite-geolocation-cn",
                    "format": "binary",
                    "url": "https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-geolocation-cn.srs",
                    "download_detour": directTag
                ],
                [
                    "type": "remote",
                    "tag": "geosite-geolocation-!cn",
                    "format": "binary",
                    "url": "https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-geolocation-!cn.srs",
                    "download_detour": directTag
                ]
            ]
        }
        route["rules"] = rules
        return route
    }

    // MARK: - 出站

    public static func buildOutbound(node: ProxyNode) -> [String: Any] {
        var outbound: [String: Any] = [
            "tag": proxyTag,
            "server": node.server,
            "server_port": node.port
        ]
        switch node.proto {
        case .vmess:
            outbound["type"] = "vmess"
            outbound["uuid"] = node.uuid
            outbound["security"] = node.method.isEmpty ? "auto" : node.method
            outbound["alter_id"] = node.alterId
        case .vless:
            outbound["type"] = "vless"
            outbound["uuid"] = node.uuid
            if !node.flow.isEmpty {
                outbound["flow"] = node.flow
            }
        case .shadowsocks:
            outbound["type"] = "shadowsocks"
            outbound["method"] = node.method
            outbound["password"] = node.password
            if !node.plugin.isEmpty {
                outbound["plugin"] = node.plugin
                if !node.pluginOpts.isEmpty {
                    outbound["plugin_opts"] = node.pluginOpts
                }
            }
        case .trojan:
            outbound["type"] = "trojan"
            outbound["password"] = node.password
        case .socks5:
            outbound["type"] = "socks"
            outbound["version"] = "5"
            if !node.username.isEmpty {
                outbound["username"] = node.username
            }
            if !node.password.isEmpty {
                outbound["password"] = node.password
            }
        case .http:
            outbound["type"] = "http"
            if !node.username.isEmpty {
                outbound["username"] = node.username
            }
            if !node.password.isEmpty {
                outbound["password"] = node.password
            }
            if !node.path.isEmpty {
                outbound["path"] = node.path
            }
        case .hysteria2:
            outbound["type"] = "hysteria2"
            outbound["password"] = node.password
            if node.upMbps > 0 { outbound["up_mbps"] = node.upMbps }
            if node.downMbps > 0 { outbound["down_mbps"] = node.downMbps }
            if !node.serverPorts.isEmpty {
                outbound["server_ports"] = [node.serverPorts]
            }
            if !node.obfsType.isEmpty {
                outbound["obfs"] = [
                    "type": node.obfsType,
                    "password": node.obfsPassword
                ]
            }
        }

        // TLS（shadowsocks / socks5 无 TLS 层）
        if node.tlsEnabled && node.proto != .shadowsocks && node.proto != .socks5 {
            outbound["tls"] = buildTLS(node: node)
        }

        // V2Ray 传输层（vmess / vless / trojan）
        if [.vmess, .vless, .trojan].contains(node.proto),
           let transport = buildTransport(node: node) {
            outbound["transport"] = transport
        }
        return outbound
    }

    private static func buildTLS(node: ProxyNode) -> [String: Any] {
        var tls: [String: Any] = ["enabled": true]
        let serverName = node.sni.isEmpty ? node.server : node.sni
        tls["server_name"] = serverName
        if node.allowInsecure {
            tls["insecure"] = true
        }
        if !node.alpn.isEmpty {
            tls["alpn"] = node.alpn
        }
        if !node.fingerprint.isEmpty {
            tls["utls"] = ["enabled": true, "fingerprint": node.fingerprint]
        }
        if !node.realityPublicKey.isEmpty {
            tls["reality"] = [
                "enabled": true,
                "public_key": node.realityPublicKey,
                "short_id": node.realityShortId
            ]
            // reality 必须配合 uTLS 指纹，链接没给时默认 chrome
            if node.fingerprint.isEmpty {
                tls["utls"] = ["enabled": true, "fingerprint": "chrome"]
            }
        }
        return tls
    }

    private static func buildTransport(node: ProxyNode) -> [String: Any]? {
        switch node.network {
        case "ws":
            var transport: [String: Any] = [
                "type": "ws",
                "path": node.path.isEmpty ? "/" : node.path
            ]
            if !node.host.isEmpty {
                transport["headers"] = ["Host": node.host]
            }
            return transport
        case "grpc":
            return [
                "type": "grpc",
                "service_name": node.serviceName.isEmpty ? "TunService" : node.serviceName
            ]
        case "http":
            var transport: [String: Any] = [
                "type": "http",
                "path": node.path.isEmpty ? "/" : node.path
            ]
            if !node.host.isEmpty {
                transport["host"] = [node.host]
            }
            return transport
        case "httpupgrade":
            var transport: [String: Any] = [
                "type": "httpupgrade",
                "path": node.path.isEmpty ? "/" : node.path
            ]
            if !node.host.isEmpty {
                transport["host"] = node.host
            }
            return transport
        case "quic":
            return ["type": "quic"]
        default:
            return nil
        }
    }
}
