import Foundation

// 解析器与配置生成自动化测试（全部假数据）。
// 运行：bash Tests/run-parser-tests.sh

var passed = 0
var failed = 0

func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if condition {
        passed += 1
        print("PASS \(name)")
    } else {
        failed += 1
        print("FAIL \(name) \(detail)")
    }
}

func parseOne(_ link: String) -> ProxyNode? {
    do {
        return try NodeLinkParser.parseSingle(link)
    } catch {
        print("  parse error: \(error)")
        return nil
    }
}

// 1. VMess v2rayN base64 JSON
let vmessLink = "vmess://eyJ2IjogIjIiLCAicHMiOiAiXHU3OTNhXHU0ZjhiVk1lc3MiLCAiYWRkIjogInZtZXNzLmV4YW1wbGUuY29tIiwgInBvcnQiOiAiNDQzIiwgImlkIjogIjExMTExMTExLTIyMjItMzMzMy00NDQ0LTU1NTU1NTU1NTU1NSIsICJhaWQiOiAiMCIsICJzY3kiOiAiYXV0byIsICJuZXQiOiAid3MiLCAidHlwZSI6ICJub25lIiwgImhvc3QiOiAiY2RuLmV4YW1wbGUuY29tIiwgInBhdGgiOiAiL3dzLXBhdGgiLCAidGxzIjogInRscyIsICJzbmkiOiAidm1lc3MuZXhhbXBsZS5jb20iLCAiYWxwbiI6ICJoMixodHRwLzEuMSIsICJmcCI6ICJjaHJvbWUifQ=="
if let node = parseOne(vmessLink) {
    check("vmess 协议", node.proto == .vmess)
    check("vmess 服务器", node.server == "vmess.example.com", node.server)
    check("vmess 端口", node.port == 443)
    check("vmess UUID", node.uuid == "11111111-2222-3333-4444-555555555555")
    check("vmess ws 传输", node.network == "ws" && node.path == "/ws-path" && node.host == "cdn.example.com")
    check("vmess TLS/SNI", node.tlsEnabled && node.sni == "vmess.example.com")
    check("vmess 名称", node.name == "示例VMess", node.name)
} else {
    check("vmess 解析", false)
}

// 2. VLESS + reality + flow
let vlessLink = "vless://11111111-2222-3333-4444-555555555555@vless.example.com:443?encryption=none&security=reality&sni=www.example.com&fp=chrome&pbk=FAKEPUBLICKEYFAKEPUBLICKEYFAKEPUBLICKE&sid=abcd1234&type=tcp&flow=xtls-rprx-vision#示例VLESS"
if let node = parseOne(vlessLink) {
    check("vless 协议/服务器/端口", node.proto == .vless && node.server == "vless.example.com" && node.port == 443)
    check("vless reality", node.tlsEnabled && node.realityPublicKey.hasPrefix("FAKEPUBLICKEY") && node.realityShortId == "abcd1234")
    check("vless flow/fp", node.flow == "xtls-rprx-vision" && node.fingerprint == "chrome")
} else {
    check("vless 解析", false)
}

// 3. VLESS ws
let vlessWS = "vless://11111111-2222-3333-4444-555555555555@vless-ws.example.com:8443?security=tls&sni=vless-ws.example.com&type=ws&host=cdn.example.com&path=%2Fvless-ws#示例VLESS-WS"
if let node = parseOne(vlessWS) {
    check("vless ws", node.network == "ws" && node.path == "/vless-ws" && node.host == "cdn.example.com")
} else {
    check("vless ws 解析", false)
}

// 4. Shadowsocks SIP002
if let node = parseOne("ss://YWVzLTI1Ni1nY206ZmFrZS1wYXNzd29yZC0xMjM@ss.example.com:8388#示例SS") {
    check("ss SIP002", node.proto == .shadowsocks && node.method == "aes-256-gcm"
        && node.password == "fake-password-123" && node.server == "ss.example.com" && node.port == 8388)
} else {
    check("ss SIP002 解析", false)
}

// 5. Shadowsocks 旧版整段 base64
if let node = parseOne("ss://Y2hhY2hhMjAtaWV0Zi1wb2x5MTMwNTpmYWtlLXBhc3N3b3JkLTQ1NkBzczIuZXhhbXBsZS5jb206NDQz#示例SS旧版") {
    check("ss 旧版", node.method == "chacha20-ietf-poly1305" && node.server == "ss2.example.com" && node.port == 443)
} else {
    check("ss 旧版 解析", false)
}

// 6. Shadowsocks plugin
if let node = parseOne("ss://YWVzLTI1Ni1nY206ZmFrZS1wYXNzd29yZC0xMjM@ss.example.com:8388/?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dcdn.example.com#示例SS插件") {
    check("ss plugin", node.plugin == "obfs-local" && node.pluginOpts.contains("obfs=http"))
} else {
    check("ss plugin 解析", false)
}

// 7. Trojan ws
if let node = parseOne("trojan://fake-password@trojan.example.com:443?sni=trojan.example.com&type=ws&host=cdn.example.com&path=%2Ftrojan-ws#示例Trojan") {
    check("trojan", node.proto == .trojan && node.password == "fake-password"
        && node.tlsEnabled && node.network == "ws" && node.path == "/trojan-ws")
} else {
    check("trojan 解析", false)
}

// 8. SOCKS5 带账号密码 / 无账号
if let node = parseOne("socks5://fakeuser:fakepass@socks.example.com:1080#示例SOCKS5") {
    check("socks5 账号", node.proto == .socks5 && node.username == "fakeuser"
        && node.password == "fakepass" && node.port == 1080)
} else {
    check("socks5 解析", false)
}
if let node = parseOne("socks://socks2.example.com:1081#示例SOCKS无账号") {
    check("socks 无账号", node.proto == .socks5 && node.username.isEmpty && node.port == 1081)
} else {
    check("socks 无账号解析", false)
}

// 9. HTTP / HTTPS 代理
if let node = parseOne("http://fakeuser:fakepass@http.example.com:8080#示例HTTP") {
    check("http 代理", node.proto == .http && !node.tlsEnabled && node.port == 8080)
} else {
    check("http 解析", false)
}
if let node = parseOne("https://fakeuser:fakepass@https.example.com:8443#示例HTTPS") {
    check("https 代理", node.proto == .http && node.tlsEnabled && node.port == 8443)
} else {
    check("https 解析", false)
}

// 10. Hysteria2
if let node = parseOne("hysteria2://fake-password@hy2.example.com:443?sni=hy2.example.com&insecure=1&obfs=salamander&obfs-password=fake-obfs#示例HY2") {
    check("hysteria2", node.proto == .hysteria2 && node.password == "fake-password"
        && node.tlsEnabled && node.allowInsecure && node.obfsType == "salamander")
} else {
    check("hysteria2 解析", false)
}

// 11. base64 订阅
let subscription = "dHJvamFuOi8vZmFrZS1wYXNzd29yZEB0cm9qYW4uZXhhbXBsZS5jb206NDQzP3NuaT10cm9qYW4uZXhhbXBsZS5jb20j56S65L6LVHJvamFuCnNvY2tzNTovL2Zha2V1c2VyOmZha2VwYXNzQHNvY2tzLmV4YW1wbGUuY29tOjEwODAj56S65L6LU09DS1M1"
let subResult = NodeLinkParser.parseMany(subscription)
check("base64 订阅", subResult.nodes.count == 2 && subResult.errors.isEmpty,
      "nodes=\(subResult.nodes.count) errors=\(subResult.errors)")

// 12. 明文多行 + 一条坏链接不影响其它
let multi = """
trojan://fake-password@trojan.example.com:443#节点A
not-a-link
socks5://socks.example.com:1080#节点B
"""
let multiResult = NodeLinkParser.parseMany(multi)
check("多行导入容错", multiResult.nodes.count == 2 && multiResult.errors.count == 1,
      "nodes=\(multiResult.nodes.count) errors=\(multiResult.errors)")

// 13. Shadowrocket conf
let conf = """
[General]
dns-server = 223.5.5.5

[Proxy]
示例SS = ss, ss.example.com, 8388, encrypt-method=aes-256-gcm, password=fake-password-123
示例VMess = vmess, vmess.example.com, 443, username=11111111-2222-3333-4444-555555555555, tls=true, ws=true, ws-path=/ws, ws-host=cdn.example.com, sni=vmess.example.com
示例SOCKS5 = socks5, socks.example.com, 1080, username=fakeuser, password=fakepass
示例Trojan = trojan, trojan.example.com, 443, password=fake-password, sni=trojan.example.com

[Rule]
FINAL,DIRECT
"""
let confResult = NodeLinkParser.parseMany(conf)
check("Shadowrocket conf", confResult.nodes.count == 4,
      "nodes=\(confResult.nodes.count) errors=\(confResult.errors)")
check("conf vmess ws", confResult.nodes.first { $0.proto == .vmess }?.network == "ws")

// 14. Clash YAML
let yaml = """
port: 7890
proxies:
  - name: "示例SS-YAML"
    type: ss
    server: ss.example.com
    port: 8388
    cipher: aes-256-gcm
    password: "fake-password-123"
  - name: 示例VMess-YAML
    type: vmess
    server: vmess.example.com
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    alterId: 0
    cipher: auto
    tls: true
    servername: vmess.example.com
    network: ws
    ws-opts:
      path: /ws-path
      headers:
        Host: cdn.example.com
  - name: 示例SOCKS5-YAML
    type: socks5
    server: socks.example.com
    port: 1080
    username: fakeuser
    password: fakepass
proxy-groups:
  - name: 节点选择
    type: select
"""
let yamlResult = NodeLinkParser.parseMany(yaml)
check("Clash YAML", yamlResult.nodes.count == 3,
      "nodes=\(yamlResult.nodes.count) errors=\(yamlResult.errors)")
if let vmessYAML = yamlResult.nodes.first(where: { $0.proto == .vmess }) {
    check("YAML vmess ws-opts", vmessYAML.network == "ws" && vmessYAML.path == "/ws-path"
        && vmessYAML.host == "cdn.example.com" && vmessYAML.tlsEnabled)
} else {
    check("YAML vmess 存在", false)
}

// 15. sing-box JSON
let singBoxJSON = """
{
  "outbounds": [
    {"type": "direct", "tag": "direct"},
    {"type": "vless", "tag": "示例VLESS-JSON", "server": "vless.example.com",
     "server_port": 443, "uuid": "11111111-2222-3333-4444-555555555555",
     "flow": "xtls-rprx-vision",
     "tls": {"enabled": true, "server_name": "www.example.com",
             "utls": {"enabled": true, "fingerprint": "chrome"},
             "reality": {"enabled": true, "public_key": "FAKEPUBLICKEY", "short_id": "abcd"}}},
    {"type": "socks", "tag": "示例SOCKS5-JSON", "server": "socks.example.com",
     "server_port": 1080, "version": "5", "username": "fakeuser", "password": "fakepass"}
  ]
}
"""
let jsonResult = NodeLinkParser.parseMany(singBoxJSON)
check("sing-box JSON", jsonResult.nodes.count == 2,
      "nodes=\(jsonResult.nodes.count) errors=\(jsonResult.errors)")

// 16. 错误输入不崩溃且有中文提示
let badResult = NodeLinkParser.parseMany("vmess://!!!not-base64!!!")
check("坏链接报错", badResult.nodes.isEmpty && !badResult.errors.isEmpty)
let unsupported = NodeLinkParser.parseMany("tuic://fake@example.com:443#x")
check("不支持协议报错", unsupported.nodes.isEmpty
    && (unsupported.errors.first?.contains("暂不支持") ?? false),
    "\(unsupported.errors)")

// 17. sing-box 配置生成（三种模式）
if let node = parseOne(vlessLink) {
    for mode in RoutingMode.allCases {
        do {
            let json = try SingBoxConfigBuilder.buildConfigJSON(node: node, mode: mode)
            let object = try JSONSerialization.jsonObject(
                with: Data(json.utf8)) as? [String: Any]
            let outbounds = object?["outbounds"] as? [[String: Any]]
            let route = object?["route"] as? [String: Any]
            check("配置生成 \(mode.displayName)",
                  outbounds?.first?["type"] as? String == "vless"
                    && route?["final"] as? String == (mode == .direct ? "direct" : "proxy"))
            if mode == .rule {
                let ruleSets = route?["rule_set"] as? [[String: Any]]
                check("规则模式含大陆 rule-set", (ruleSets?.count ?? 0) == 3)
            }
        } catch {
            check("配置生成 \(mode.displayName)", false, "\(error)")
        }
    }
    // reality + utls 出现在配置里
    let outbound = SingBoxConfigBuilder.buildOutbound(node: node)
    let tls = outbound["tls"] as? [String: Any]
    check("配置 reality", (tls?["reality"] as? [String: Any])?["enabled"] as? Bool == true)
}

if let socksNode = parseOne("socks5://fakeuser:fakepass@socks.example.com:1080#示例") {
    let outbound = SingBoxConfigBuilder.buildOutbound(node: socksNode)
    check("配置 socks5 出站", outbound["type"] as? String == "socks"
        && outbound["version"] as? String == "5"
        && outbound["username"] as? String == "fakeuser")
}

print("")
print("结果：通过 \(passed)，失败 \(failed)")
if failed > 0 {
    exit(1)
}
