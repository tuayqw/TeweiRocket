import SwiftUI

/// 手动添加 / 编辑节点表单（图形化设置，字段按协议显隐）。
struct NodeEditView: View {
    var onSave: (ProxyNode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var node: ProxyNode
    @State private var portText: String
    @State private var alterIdText: String
    @State private var alpnText: String
    @State private var errorMessage: String?

    init(node: ProxyNode, onSave: @escaping (ProxyNode) -> Void) {
        self.onSave = onSave
        _node = State(initialValue: node)
        _portText = State(initialValue: "\(node.port)")
        _alterIdText = State(initialValue: "\(node.alterId)")
        _alpnText = State(initialValue: node.alpn.joined(separator: ","))
    }

    private var isNew: Bool { node.rawLink.isEmpty && node.server.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称", text: $node.name)
                    Picker("协议", selection: $node.proto) {
                        ForEach(ProxyProtocol.allCases, id: \.self) { proto in
                            Text(proto.displayName).tag(proto)
                        }
                    }
                    TextField("服务器地址", text: $node.server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("端口", text: $portText)
                        .keyboardType(.numberPad)
                }

                Section("凭据") {
                    if node.proto == .vmess || node.proto == .vless {
                        TextField("UUID", text: $node.uuid)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if node.proto == .socks5 || node.proto == .http {
                        TextField("用户名（可空）", text: $node.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if node.proto != .vmess && node.proto != .vless {
                        SecureField("密码", text: $node.password)
                    }
                    if node.proto == .shadowsocks {
                        TextField("加密方式，如 aes-256-gcm", text: $node.method)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("插件（可空，如 obfs-local）", text: $node.plugin)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("插件参数（可空）", text: $node.pluginOpts)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if node.proto == .vmess {
                        TextField("alterId", text: $alterIdText)
                            .keyboardType(.numberPad)
                        TextField("加密，如 auto", text: $node.method)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if node.proto == .vless {
                        TextField("flow（可空，如 xtls-rprx-vision）", text: $node.flow)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if node.proto == .hysteria2 {
                        TextField("obfs 类型（可空，如 salamander）", text: $node.obfsType)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("obfs 密码（可空）", text: $node.obfsPassword)
                    }
                }

                if node.proto == .vmess || node.proto == .vless || node.proto == .trojan {
                    Section("传输层") {
                        Picker("传输方式", selection: $node.network) {
                            Text("TCP").tag("tcp")
                            Text("WebSocket").tag("ws")
                            Text("gRPC").tag("grpc")
                            Text("HTTP").tag("http")
                            Text("HTTPUpgrade").tag("httpupgrade")
                        }
                        if node.network == "ws" || node.network == "http" || node.network == "httpupgrade" {
                            TextField("路径，如 /ws", text: $node.path)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Host（可空）", text: $node.host)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        if node.network == "grpc" {
                            TextField("gRPC 服务名", text: $node.serviceName)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                }

                if node.proto != .shadowsocks && node.proto != .socks5 {
                    Section("TLS") {
                        Toggle("启用 TLS", isOn: $node.tlsEnabled)
                        if node.tlsEnabled {
                            TextField("SNI（可空，默认服务器地址）", text: $node.sni)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("ALPN（逗号分隔，可空）", text: $alpnText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("uTLS 指纹（可空，如 chrome）", text: $node.fingerprint)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Toggle("跳过证书验证", isOn: $node.allowInsecure)
                            if node.proto == .vless {
                                TextField("Reality 公钥（可空）", text: $node.realityPublicKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                TextField("Reality shortId（可空）", text: $node.realityShortId)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isNew ? "手动添加节点" : "编辑节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    private func save() {
        var updated = node
        updated.port = Int(portText.trimmingCharacters(in: .whitespaces)) ?? 0
        updated.alterId = Int(alterIdText.trimmingCharacters(in: .whitespaces)) ?? 0
        updated.alpn = NodeLinkParser.splitList(alpnText)
        updated.server = updated.server.trimmingCharacters(in: .whitespaces)
        if updated.name.isEmpty {
            updated.name = "\(updated.proto.displayName) \(updated.server)"
        }
        if updated.proto == .trojan || updated.proto == .hysteria2 {
            updated.tlsEnabled = true
        }
        let errors = updated.validationErrors()
        if !errors.isEmpty {
            errorMessage = errors.joined(separator: "；")
            return
        }
        onSave(updated)
        dismiss()
    }
}
