import Foundation

/// 节点链接 / 订阅 / 配置文件解析器。只依赖 Foundation。
/// 支持：
/// - vmess://（v2rayN base64 JSON 与 Xray URI 两种）
/// - vless://（含 reality / ws / grpc / flow）
/// - ss://（SIP002 与旧版整段 base64、明文 userinfo、plugin 参数）
/// - trojan://
/// - socks5:// / socks://（含 base64 userinfo）
/// - http:// / https:// 代理
/// - hysteria2:// / hy2://
/// - base64 订阅与明文多行订阅
/// - Shadowrocket / Surge 风格 .conf 的 [Proxy] 段
/// - Clash / Mihomo YAML 的 proxies 列表（常见字段）
/// - sing-box JSON 配置的 outbounds / 单个 outbound
/// 解析失败返回中文错误，不崩溃。

public struct NodeParseResult {
    public var nodes: [ProxyNode]
    public var errors: [String]
    public init(nodes: [ProxyNode] = [], errors: [String] = []) {
        self.nodes = nodes
        self.errors = errors
    }
}

public enum NodeLinkParser {

    // MARK: - 入口

    /// 解析任意导入文本：订阅（base64/明文）、多行链接、conf、YAML、JSON。
    public static func parseMany(_ rawText: String) -> NodeParseResult {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return NodeParseResult(errors: ["内容为空，没有可导入的节点"])
        }

        // sing-box JSON（注意 conf 文件以 [General] 开头，不能只看 [）
        if text.hasPrefix("{") || text.hasPrefix("[{") || text.hasPrefix("[ {") {
            let result = parseSingBoxJSON(text)
            if !result.nodes.isEmpty || !result.errors.isEmpty {
                return result
            }
        }

        // Clash / Mihomo YAML
        if text.contains("proxies:") {
            let result = parseClashYAML(text)
            if !result.nodes.isEmpty {
                return result
            }
        }

        // Shadowrocket / Surge conf
        if text.contains("[Proxy]") || looksLikeConfProxyLines(text) {
            let result = parseConf(text)
            if !result.nodes.isEmpty {
                return result
            }
        }

        // base64 订阅：整段解码后是多行链接
        if !text.contains("://"), let decoded = base64DecodeString(text),
           decoded.contains("://") {
            return parseLines(decoded)
        }

        return parseLines(text)
    }

    public static func parseLines(_ text: String) -> NodeParseResult {
        var result = NodeParseResult()
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("//") }
        if lines.isEmpty {
            result.errors.append("没有找到节点链接")
            return result
        }
        for (index, line) in lines.enumerated() {
            // 一行里可能粘了多个链接（空格分隔）
            let tokens = line.components(separatedBy: .whitespaces).filter { $0.contains("://") }
            let candidates = tokens.isEmpty ? [line] : tokens
            for candidate in candidates {
                do {
                    let node = try parseSingle(candidate)
                    result.nodes.append(node)
                } catch let error as ParseFailure {
                    result.errors.append("第 \(index + 1) 行：\(error.message)")
                } catch {
                    result.errors.append("第 \(index + 1) 行：解析失败（\(error.localizedDescription)）")
                }
            }
        }
        return result
    }

    public struct ParseFailure: Error {
        public var message: String
        public init(_ message: String) { self.message = message }
    }

    // MARK: - 单条链接

    public static func parseSingle(_ rawLink: String) throws -> ProxyNode {
        let link = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let schemeRange = link.range(of: "://") else {
            throw ParseFailure("不是有效的节点链接（缺少协议头）")
        }
        let scheme = link[..<schemeRange.lowerBound].lowercased()
        let rest = String(link[schemeRange.upperBound...])

        switch scheme {
        case "vmess":
            return try parseVMess(rest: rest, rawLink: link)
        case "vless":
            return try parseURIStyle(rest: rest, proto: .vless, rawLink: link)
        case "ss":
            return try parseShadowsocks(rest: rest, rawLink: link)
        case "trojan":
            return try parseURIStyle(rest: rest, proto: .trojan, rawLink: link)
        case "socks5", "socks":
            return try parseURIStyle(rest: rest, proto: .socks5, rawLink: link)
        case "http":
            return try parseURIStyle(rest: rest, proto: .http, rawLink: link, forceTLS: false)
        case "https":
            return try parseURIStyle(rest: rest, proto: .http, rawLink: link, forceTLS: true)
        case "hysteria2", "hy2":
            return try parseURIStyle(rest: rest, proto: .hysteria2, rawLink: link, forceTLS: true)
        default:
            throw ParseFailure("暂不支持的协议：\(scheme)://")
        }
    }

    // MARK: - VMess

    private static func parseVMess(rest: String, rawLink: String) throws -> ProxyNode {
        // Xray URI 风格：vmess://uuid@host:port?params#name
        if rest.contains("@") {
            return try parseURIStyle(rest: rest, proto: .vmess, rawLink: rawLink)
        }
        // v2rayN 风格：vmess://base64(JSON)
        var payload = rest
        var fragmentName = ""
        if let hashIndex = payload.firstIndex(of: "#") {
            fragmentName = percentDecode(String(payload[payload.index(after: hashIndex)...]))
            payload = String(payload[..<hashIndex])
        }
        guard let decoded = base64DecodeString(payload),
              let data = decoded.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else {
            throw ParseFailure("VMess 链接的 base64 内容不是有效的 JSON")
        }
        func str(_ key: String) -> String {
            if let value = dict[key] as? String { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
            return ""
        }
        var node = ProxyNode(proto: .vmess, rawLink: rawLink)
        node.name = str("ps").isEmpty ? fragmentName : str("ps")
        node.server = str("add")
        node.port = Int(str("port")) ?? 0
        node.uuid = str("id")
        node.alterId = Int(str("aid")) ?? 0
        node.method = str("scy").isEmpty ? "auto" : str("scy")
        node.network = normalizeTransport(str("net"))
        node.host = str("host")
        node.path = str("path")
        if node.network == "grpc" {
            node.serviceName = str("path")
        }
        node.tlsEnabled = ["tls", "reality"].contains(str("tls").lowercased())
        node.sni = str("sni")
        if node.sni.isEmpty && node.tlsEnabled {
            node.sni = node.host
        }
        node.alpn = splitList(str("alpn"))
        node.fingerprint = str("fp")
        if str("tls").lowercased() == "reality" {
            node.realityPublicKey = str("pbk")
            node.realityShortId = str("sid")
        }
        try validate(node)
        return node
    }

    // MARK: - Shadowsocks

    private static func parseShadowsocks(rest: String, rawLink: String) throws -> ProxyNode {
        var body = rest
        var name = ""
        if let hashIndex = body.firstIndex(of: "#") {
            name = percentDecode(String(body[body.index(after: hashIndex)...]))
            body = String(body[..<hashIndex])
        }
        var query: [String: String] = [:]
        if let queryIndex = body.firstIndex(of: "?") {
            query = parseQuery(String(body[body.index(after: queryIndex)...]))
            body = String(body[..<queryIndex])
        }
        // 去掉末尾 /
        while body.hasSuffix("/") { body.removeLast() }

        var method = ""
        var password = ""
        var hostPort = ""

        if let atIndex = body.lastIndex(of: "@") {
            let userinfo = String(body[..<atIndex])
            hostPort = String(body[body.index(after: atIndex)...])
            if userinfo.contains(":") {
                // 明文 method:password
                let parts = userinfo.split(separator: ":", maxSplits: 1).map(String.init)
                method = percentDecode(parts[0])
                password = parts.count > 1 ? percentDecode(parts[1]) : ""
            } else if let decoded = base64DecodeString(userinfo), decoded.contains(":") {
                let parts = decoded.split(separator: ":", maxSplits: 1).map(String.init)
                method = parts[0]
                password = parts.count > 1 ? parts[1] : ""
            } else {
                throw ParseFailure("Shadowsocks 链接的用户信息无法解析（应为加密方式:密码）")
            }
        } else if let decoded = base64DecodeString(body), decoded.contains("@") {
            // 旧版：ss://base64(method:password@host:port)
            guard let atIndex = decoded.lastIndex(of: "@") else {
                throw ParseFailure("Shadowsocks 旧版链接格式不正确")
            }
            let userinfo = String(decoded[..<atIndex])
            hostPort = String(decoded[decoded.index(after: atIndex)...])
            let parts = userinfo.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                throw ParseFailure("Shadowsocks 旧版链接缺少加密方式或密码")
            }
            method = parts[0]
            password = parts[1]
        } else {
            throw ParseFailure("Shadowsocks 链接格式不正确")
        }

        let (server, port) = try splitHostPort(hostPort)
        var node = ProxyNode(name: name, proto: .shadowsocks, server: server, port: port,
                             password: password, method: method, rawLink: rawLink)
        if let plugin = query["plugin"], !plugin.isEmpty {
            // plugin=obfs-local;obfs=http;obfs-host=xxx 或 v2ray-plugin;...
            let segments = plugin.split(separator: ";").map(String.init)
            node.plugin = segments.first ?? ""
            node.pluginOpts = segments.dropFirst().joined(separator: ";")
        }
        try validate(node)
        return node
    }

    // MARK: - URI 风格（vless / trojan / socks5 / http(s) / hysteria2 / vmess URI）

    private static func parseURIStyle(rest: String, proto: ProxyProtocol, rawLink: String,
                                      forceTLS: Bool? = nil) throws -> ProxyNode {
        var body = rest
        var name = ""
        if let hashIndex = body.firstIndex(of: "#") {
            name = percentDecode(String(body[body.index(after: hashIndex)...]))
            body = String(body[..<hashIndex])
        }
        var query: [String: String] = [:]
        if let queryIndex = body.firstIndex(of: "?") {
            query = parseQuery(String(body[body.index(after: queryIndex)...]))
            body = String(body[..<queryIndex])
        }
        while body.hasSuffix("/") { body.removeLast() }

        var userinfo = ""
        var hostPort = body
        if let atIndex = body.lastIndex(of: "@") {
            userinfo = String(body[..<atIndex])
            hostPort = String(body[body.index(after: atIndex)...])
        }
        let (server, port) = try splitHostPort(hostPort)

        var node = ProxyNode(name: name, proto: proto, server: server, port: port, rawLink: rawLink)

        // userinfo 处理
        switch proto {
        case .vless, .vmess:
            node.uuid = percentDecode(userinfo)
        case .trojan, .hysteria2:
            node.password = percentDecode(userinfo)
        case .socks5, .http:
            if userinfo.contains(":") {
                let parts = userinfo.split(separator: ":", maxSplits: 1).map(String.init)
                node.username = percentDecode(parts[0])
                node.password = parts.count > 1 ? percentDecode(parts[1]) : ""
            } else if !userinfo.isEmpty,
                      let decoded = base64DecodeString(userinfo), decoded.contains(":") {
                // Telegram 风格 socks5://base64(user:pass)@host:port
                let parts = decoded.split(separator: ":", maxSplits: 1).map(String.init)
                node.username = parts[0]
                node.password = parts.count > 1 ? parts[1] : ""
            } else {
                node.username = percentDecode(userinfo)
            }
        case .shadowsocks:
            break
        }

        // 通用参数
        let security = (query["security"] ?? "").lowercased()
        if let forceTLS {
            node.tlsEnabled = forceTLS
        } else if proto == .trojan {
            node.tlsEnabled = security != "none"
        } else {
            node.tlsEnabled = ["tls", "reality", "xtls"].contains(security)
        }
        node.sni = query["sni"] ?? query["peer"] ?? query["servername"] ?? ""
        node.host = query["host"] ?? ""
        node.path = percentDecode(query["path"] ?? "")
        node.serviceName = query["serviceName"] ?? query["servicename"] ?? ""
        node.network = normalizeTransport(query["type"] ?? query["network"] ?? "tcp")
        node.flow = query["flow"] ?? ""
        node.fingerprint = query["fp"] ?? query["fingerprint"] ?? ""
        node.alpn = splitList(query["alpn"] ?? "")
        node.allowInsecure = truthy(query["allowInsecure"] ?? query["insecure"] ?? query["allow_insecure"] ?? "")
        node.realityPublicKey = query["pbk"] ?? query["publicKey"] ?? ""
        node.realityShortId = query["sid"] ?? query["shortId"] ?? ""
        if security == "reality" {
            node.tlsEnabled = true
        }
        if proto == .vmess {
            node.alterId = Int(query["alterId"] ?? query["aid"] ?? "0") ?? 0
            node.method = query["encryption"] ?? query["scy"] ?? "auto"
            if node.method == "none" { node.method = "auto" }
        }
        if proto == .hysteria2 {
            node.obfsType = query["obfs"] ?? ""
            node.obfsPassword = query["obfs-password"] ?? query["obfsPassword"] ?? ""
            node.upMbps = Int(query["upmbps"] ?? query["up"] ?? "0") ?? 0
            node.downMbps = Int(query["downmbps"] ?? query["down"] ?? "0") ?? 0
            node.serverPorts = query["mport"] ?? query["ports"] ?? ""
        }
        if node.sni.isEmpty && node.tlsEnabled && proto != .http {
            node.sni = node.host.isEmpty ? server : node.host
        }
        try validate(node)
        return node
    }

    // MARK: - Shadowrocket / Surge conf

    private static func looksLikeConfProxyLines(_ text: String) -> Bool {
        let known = ["ss", "vmess", "vless", "trojan", "socks5", "socks", "http", "https", "hysteria2", "shadowsocks"]
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let rhs = trimmed[trimmed.index(after: eq)...]
                .trimmingCharacters(in: .whitespaces)
            let firstToken = rhs.split(separator: ",").first?
                .trimmingCharacters(in: .whitespaces).lowercased() ?? ""
            if known.contains(firstToken) { return true }
        }
        return false
    }

    public static func parseConf(_ text: String) -> NodeParseResult {
        var result = NodeParseResult()
        var inProxySection = !text.contains("[Proxy]")
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }
            if line.hasPrefix("[") {
                inProxySection = (line == "[Proxy]")
                continue
            }
            guard inProxySection, let eq = line.firstIndex(of: "=") else { continue }
            let name = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let rhs = String(line[line.index(after: eq)...])
            let segments = splitConfSegments(rhs)
            guard segments.count >= 3 else { continue }
            let typeToken = segments[0].lowercased()
            let server = segments[1]
            guard let port = Int(segments[2]) else {
                result.errors.append("配置行「\(name)」端口无效")
                continue
            }
            var params: [String: String] = [:]
            for segment in segments.dropFirst(3) {
                if let pEq = segment.firstIndex(of: "=") {
                    let key = String(segment[..<pEq]).trimmingCharacters(in: .whitespaces).lowercased()
                    let value = String(segment[segment.index(after: pEq)...])
                        .trimmingCharacters(in: .whitespaces)
                    params[key] = value
                }
            }
            var node: ProxyNode?
            switch typeToken {
            case "ss", "shadowsocks":
                node = ProxyNode(name: name, proto: .shadowsocks, server: server, port: port,
                                 password: params["password"] ?? "",
                                 method: params["encrypt-method"] ?? params["method"] ?? params["cipher"] ?? "")
                if let obfs = params["obfs"], !obfs.isEmpty {
                    node?.plugin = "obfs-local"
                    var opts = "obfs=\(obfs)"
                    if let obfsHost = params["obfs-host"], !obfsHost.isEmpty {
                        opts += ";obfs-host=\(obfsHost)"
                    }
                    node?.pluginOpts = opts
                }
            case "vmess", "vless":
                let proto: ProxyProtocol = typeToken == "vmess" ? .vmess : .vless
                node = ProxyNode(name: name, proto: proto, server: server, port: port,
                                 uuid: params["username"] ?? params["uuid"] ?? "",
                                 method: params["encrypt-method"] ?? "auto",
                                 alterId: Int(params["alterid"] ?? params["alter-id"] ?? "0") ?? 0)
                node?.tlsEnabled = truthy(params["tls"] ?? "")
                node?.sni = params["sni"] ?? params["peer"] ?? ""
                if truthy(params["ws"] ?? "") {
                    node?.network = "ws"
                    node?.path = params["ws-path"] ?? "/"
                    node?.host = params["ws-host"] ?? params["host"] ?? ""
                } else if let transport = params["transport"] ?? params["network"] {
                    node?.network = normalizeTransport(transport)
                    node?.path = params["path"] ?? ""
                    node?.host = params["host"] ?? ""
                }
            case "trojan":
                node = ProxyNode(name: name, proto: .trojan, server: server, port: port,
                                 password: params["password"] ?? "", tlsEnabled: true,
                                 sni: params["sni"] ?? params["peer"] ?? "")
                if truthy(params["ws"] ?? "") {
                    node?.network = "ws"
                    node?.path = params["ws-path"] ?? "/"
                    node?.host = params["ws-host"] ?? ""
                }
            case "socks5", "socks":
                node = ProxyNode(name: name, proto: .socks5, server: server, port: port,
                                 password: params["password"] ?? "",
                                 username: params["username"] ?? "")
            case "http", "https":
                node = ProxyNode(name: name, proto: .http, server: server, port: port,
                                 password: params["password"] ?? "",
                                 username: params["username"] ?? "",
                                 tlsEnabled: typeToken == "https" || truthy(params["tls"] ?? ""))
            case "hysteria2", "hy2":
                node = ProxyNode(name: name, proto: .hysteria2, server: server, port: port,
                                 password: params["password"] ?? "", tlsEnabled: true,
                                 sni: params["sni"] ?? "")
            default:
                result.errors.append("配置行「\(name)」协议 \(typeToken) 暂不支持，已跳过")
            }
            if var parsed = node {
                if parsed.sni.isEmpty && parsed.tlsEnabled {
                    parsed.sni = parsed.host.isEmpty ? parsed.server : parsed.host
                }
                let errors = parsed.validationErrors()
                if errors.isEmpty {
                    result.nodes.append(parsed)
                } else {
                    result.errors.append("配置行「\(name)」：\(errors.joined(separator: "；"))")
                }
            }
        }
        if result.nodes.isEmpty && result.errors.isEmpty {
            result.errors.append("配置文件里没有找到 [Proxy] 节点")
        }
        return result
    }

    /// 按逗号切分，但不切引号内的逗号。
    private static func splitConfSegments(_ text: String) -> [String] {
        var segments: [String] = []
        var current = ""
        var inQuotes = false
        for char in text {
            if char == "\"" {
                inQuotes.toggle()
                continue
            }
            if char == "," && !inQuotes {
                segments.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(char)
            }
        }
        let last = current.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { segments.append(last) }
        return segments
    }

    // MARK: - Clash / Mihomo YAML（proxies 列表的常见字段）

    public static func parseClashYAML(_ text: String) -> NodeParseResult {
        var result = NodeParseResult()
        // 极简 YAML 子集解析：只处理 proxies: 下的 - name: ... 列表项与一层嵌套（ws-opts/grpc-opts/tls 相关）。
        var inProxies = false
        var current: [String: String] = [:]
        var currentNested: [String: [String: String]] = [:]
        var nestedKey: String?

        func flush() {
            guard !current.isEmpty else { return }
            defer {
                current = [:]
                currentNested = [:]
                nestedKey = nil
            }
            let type = (current["type"] ?? "").lowercased()
            let name = current["name"] ?? ""
            let server = current["server"] ?? ""
            let port = Int(current["port"] ?? "") ?? 0
            var node: ProxyNode?
            switch type {
            case "ss", "shadowsocks":
                node = ProxyNode(name: name, proto: .shadowsocks, server: server, port: port,
                                 password: current["password"] ?? "",
                                 method: current["cipher"] ?? "")
                if let plugin = current["plugin"], !plugin.isEmpty {
                    node?.plugin = plugin
                    if let opts = currentNested["plugin-opts"] {
                        node?.pluginOpts = opts.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
                    }
                }
            case "vmess":
                node = ProxyNode(name: name, proto: .vmess, server: server, port: port,
                                 uuid: current["uuid"] ?? "",
                                 method: current["cipher"] ?? "auto",
                                 alterId: Int(current["alterId"] ?? current["alterid"] ?? "0") ?? 0)
            case "vless":
                node = ProxyNode(name: name, proto: .vless, server: server, port: port,
                                 uuid: current["uuid"] ?? "",
                                 flow: current["flow"] ?? "")
                if let reality = currentNested["reality-opts"] {
                    node?.realityPublicKey = reality["public-key"] ?? ""
                    node?.realityShortId = reality["short-id"] ?? ""
                    node?.tlsEnabled = true
                }
            case "trojan":
                node = ProxyNode(name: name, proto: .trojan, server: server, port: port,
                                 password: current["password"] ?? "", tlsEnabled: true)
            case "socks5", "socks":
                node = ProxyNode(name: name, proto: .socks5, server: server, port: port,
                                 password: current["password"] ?? "",
                                 username: current["username"] ?? "")
            case "http":
                node = ProxyNode(name: name, proto: .http, server: server, port: port,
                                 password: current["password"] ?? "",
                                 username: current["username"] ?? "",
                                 tlsEnabled: truthy(current["tls"] ?? ""))
            case "hysteria2", "hy2":
                node = ProxyNode(name: name, proto: .hysteria2, server: server, port: port,
                                 password: current["password"] ?? current["auth"] ?? "",
                                 tlsEnabled: true,
                                 obfsType: current["obfs"] ?? "",
                                 obfsPassword: current["obfs-password"] ?? "",
                                 upMbps: Int(current["up"] ?? "0") ?? 0,
                                 downMbps: Int(current["down"] ?? "0") ?? 0,
                                 serverPorts: current["ports"] ?? "")
            default:
                if !type.isEmpty {
                    result.errors.append("YAML 节点「\(name)」协议 \(type) 暂不支持，已跳过")
                }
                return
            }
            guard var parsed = node else { return }
            if truthy(current["tls"] ?? "") { parsed.tlsEnabled = true }
            parsed.sni = current["servername"] ?? current["sni"] ?? ""
            parsed.allowInsecure = truthy(current["skip-cert-verify"] ?? "")
            parsed.fingerprint = current["client-fingerprint"] ?? ""
            if let alpn = current["alpn"] {
                parsed.alpn = splitList(alpn.replacingOccurrences(of: "[", with: "")
                    .replacingOccurrences(of: "]", with: ""))
            }
            let network = (current["network"] ?? "tcp").lowercased()
            parsed.network = normalizeTransport(network)
            if let wsOpts = currentNested["ws-opts"] {
                parsed.network = "ws"
                parsed.path = wsOpts["path"] ?? "/"
                parsed.host = wsOpts["host"] ?? currentNested["ws-headers"]?["Host"] ?? ""
            }
            if let grpcOpts = currentNested["grpc-opts"] {
                parsed.network = "grpc"
                parsed.serviceName = grpcOpts["grpc-service-name"] ?? ""
            }
            if parsed.sni.isEmpty && parsed.tlsEnabled {
                parsed.sni = parsed.host.isEmpty ? parsed.server : parsed.host
            }
            let errors = parsed.validationErrors()
            if errors.isEmpty {
                result.nodes.append(parsed)
            } else {
                result.errors.append("YAML 节点「\(name)」：\(errors.joined(separator: "；"))")
            }
        }

        for rawLine in text.components(separatedBy: .newlines) {
            if rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
            let indent = rawLine.prefix(while: { $0 == " " }).count
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if indent == 0 {
                if line.hasPrefix("proxies:") {
                    inProxies = true
                    continue
                } else if inProxies {
                    flush()
                    inProxies = false
                }
                continue
            }
            guard inProxies else { continue }
            var content = line
            if content.hasPrefix("- ") || content == "-" {
                flush()
                content = String(content.dropFirst(content == "-" ? 1 : 2))
                    .trimmingCharacters(in: .whitespaces)
                if content.isEmpty { continue }
                nestedKey = nil
            }
            guard let colon = content.firstIndex(of: ":") else { continue }
            let key = String(content[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(content[content.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            value = stripYAMLQuotes(value)
            if value.isEmpty {
                // 嵌套块开始（如 ws-opts: / headers:）
                nestedKey = key
                if currentNested[key] == nil { currentNested[key] = [:] }
                continue
            }
            // headers: {Host: example.com} 行内写法
            if value.hasPrefix("{"), value.hasSuffix("}") {
                let inner = String(value.dropFirst().dropLast())
                var dict: [String: String] = [:]
                for pair in inner.split(separator: ",") {
                    let kv = pair.split(separator: ":", maxSplits: 1).map {
                        stripYAMLQuotes($0.trimmingCharacters(in: .whitespaces))
                    }
                    if kv.count == 2 { dict[kv[0]] = kv[1] }
                }
                currentNested[key] = dict
                if key == "headers", let host = dict["Host"] ?? dict["host"] {
                    currentNested["ws-headers"] = ["Host": host]
                }
                continue
            }
            if let nested = nestedKey, indent >= 6 {
                currentNested[nested]?[key] = value
                if nested == "headers" && (key == "Host" || key == "host") {
                    currentNested["ws-headers"] = ["Host": value]
                }
            } else {
                nestedKey = nil
                current[key] = value
            }
        }
        if inProxies { flush() }
        if result.nodes.isEmpty && result.errors.isEmpty {
            result.errors.append("YAML 里没有解析到 proxies 节点")
        }
        return result
    }

    private static func stripYAMLQuotes(_ value: String) -> String {
        var result = value
        if result.count >= 2,
           (result.hasPrefix("\"") && result.hasSuffix("\"")) ||
           (result.hasPrefix("'") && result.hasSuffix("'")) {
            result = String(result.dropFirst().dropLast())
        }
        return result
    }

    // MARK: - sing-box JSON

    public static func parseSingBoxJSON(_ text: String) -> NodeParseResult {
        var result = NodeParseResult()
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return NodeParseResult(errors: ["JSON 格式不正确"])
        }
        var outbounds: [[String: Any]] = []
        if let dict = object as? [String: Any] {
            if let list = dict["outbounds"] as? [[String: Any]] {
                outbounds = list
            } else if dict["type"] != nil {
                outbounds = [dict]
            }
        } else if let list = object as? [[String: Any]] {
            outbounds = list
        }
        if outbounds.isEmpty {
            return NodeParseResult(errors: ["JSON 里没有找到 outbounds 节点"])
        }
        for outbound in outbounds {
            let type = (outbound["type"] as? String ?? "").lowercased()
            if ["direct", "block", "dns", "selector", "urltest"].contains(type) { continue }
            func str(_ key: String) -> String {
                if let v = outbound[key] as? String { return v }
                if let v = outbound[key] as? NSNumber { return v.stringValue }
                return ""
            }
            let tls = outbound["tls"] as? [String: Any]
            let transport = outbound["transport"] as? [String: Any]
            var node: ProxyNode?
            let server = str("server")
            let port = Int(str("server_port")) ?? 0
            let name = str("tag")
            switch type {
            case "vmess":
                node = ProxyNode(name: name, proto: .vmess, server: server, port: port,
                                 uuid: str("uuid"), method: str("security").isEmpty ? "auto" : str("security"),
                                 alterId: Int(str("alter_id")) ?? 0)
            case "vless":
                node = ProxyNode(name: name, proto: .vless, server: server, port: port,
                                 uuid: str("uuid"), flow: str("flow"))
            case "shadowsocks":
                node = ProxyNode(name: name, proto: .shadowsocks, server: server, port: port,
                                 password: str("password"), method: str("method"),
                                 plugin: str("plugin"), pluginOpts: str("plugin_opts"))
            case "trojan":
                node = ProxyNode(name: name, proto: .trojan, server: server, port: port,
                                 password: str("password"), tlsEnabled: true)
            case "socks":
                node = ProxyNode(name: name, proto: .socks5, server: server, port: port,
                                 password: str("password"), username: str("username"))
            case "http":
                node = ProxyNode(name: name, proto: .http, server: server, port: port,
                                 password: str("password"), username: str("username"))
            case "hysteria2":
                node = ProxyNode(name: name, proto: .hysteria2, server: server, port: port,
                                 password: str("password"), tlsEnabled: true,
                                 upMbps: Int(str("up_mbps")) ?? 0,
                                 downMbps: Int(str("down_mbps")) ?? 0)
                if let obfs = outbound["obfs"] as? [String: Any] {
                    node?.obfsType = obfs["type"] as? String ?? ""
                    node?.obfsPassword = obfs["password"] as? String ?? ""
                }
            default:
                result.errors.append("JSON outbound 类型 \(type) 暂不支持，已跳过")
                continue
            }
            guard var parsed = node else { continue }
            if let tls {
                parsed.tlsEnabled = (tls["enabled"] as? Bool) ?? parsed.tlsEnabled
                parsed.sni = tls["server_name"] as? String ?? ""
                parsed.allowInsecure = (tls["insecure"] as? Bool) ?? false
                if let alpn = tls["alpn"] as? [String] { parsed.alpn = alpn }
                if let utls = tls["utls"] as? [String: Any] {
                    parsed.fingerprint = utls["fingerprint"] as? String ?? ""
                }
                if let reality = tls["reality"] as? [String: Any],
                   (reality["enabled"] as? Bool) == true {
                    parsed.tlsEnabled = true
                    parsed.realityPublicKey = reality["public_key"] as? String ?? ""
                    parsed.realityShortId = reality["short_id"] as? String ?? ""
                }
            }
            if let transport {
                parsed.network = normalizeTransport(transport["type"] as? String ?? "tcp")
                parsed.path = transport["path"] as? String ?? ""
                parsed.serviceName = transport["service_name"] as? String ?? ""
                if let headers = transport["headers"] as? [String: Any] {
                    parsed.host = headers["Host"] as? String ?? headers["host"] as? String ?? ""
                }
                if let hosts = transport["host"] as? [String], let first = hosts.first {
                    parsed.host = first
                }
            }
            let errors = parsed.validationErrors()
            if errors.isEmpty {
                result.nodes.append(parsed)
            } else {
                result.errors.append("JSON 节点「\(name)」：\(errors.joined(separator: "；"))")
            }
        }
        return result
    }

    // MARK: - 工具

    private static func validate(_ node: ProxyNode) throws {
        let errors = node.validationErrors()
        if !errors.isEmpty {
            throw ParseFailure(errors.joined(separator: "；"))
        }
    }

    public static func base64DecodeString(_ input: String) -> String? {
        var cleaned = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        if cleaned.isEmpty { return nil }
        let remainder = cleaned.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            cleaned += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: cleaned) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func percentDecode(_ input: String) -> String {
        input.removingPercentEncoding ?? input
    }

    public static func parseQuery(_ query: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in query.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 {
                result[percentDecode(kv[0])] = percentDecode(kv[1])
            } else if kv.count == 1 {
                result[percentDecode(kv[0])] = ""
            }
        }
        return result
    }

    /// host:port，支持 [IPv6]:port
    public static func splitHostPort(_ hostPort: String) throws -> (String, Int) {
        let trimmed = hostPort.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else {
                throw ParseFailure("IPv6 地址格式不正确")
            }
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let rest = String(trimmed[trimmed.index(after: close)...])
            guard rest.hasPrefix(":"), let port = Int(rest.dropFirst()) else {
                throw ParseFailure("缺少端口或端口无效")
            }
            return (host, port)
        }
        guard let colon = trimmed.lastIndex(of: ":") else {
            throw ParseFailure("缺少端口")
        }
        let host = String(trimmed[..<colon])
        let portText = String(trimmed[trimmed.index(after: colon)...])
        guard !host.isEmpty, let port = Int(portText) else {
            throw ParseFailure("服务器或端口无效")
        }
        return (percentDecode(host), port)
    }

    public static func normalizeTransport(_ raw: String) -> String {
        switch raw.lowercased() {
        case "", "tcp", "raw", "none": return "tcp"
        case "ws", "websocket": return "ws"
        case "grpc": return "grpc"
        case "http", "h2": return "http"
        case "httpupgrade": return "httpupgrade"
        case "quic": return "quic"
        default: return raw.lowercased()
        }
    }

    public static func splitList(_ raw: String) -> [String] {
        raw.split(whereSeparator: { $0 == "," || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    public static func truthy(_ raw: String) -> Bool {
        ["1", "true", "yes", "on"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
