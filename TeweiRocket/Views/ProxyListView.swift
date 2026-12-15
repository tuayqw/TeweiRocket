import SwiftUI

/// 代理页：按协议分组的卡片，节点双列小卡片网格，选中高亮，延迟绿/黄/红。
struct ProxyListView: View {
    @EnvironmentObject private var store: NodeStore
    @State private var editingNode: ProxyNode?
    @State private var detailNode: ProxyNode?
    @State private var isTesting = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if let profile = store.selectedProfile, !profile.nodes.isEmpty {
                    ScrollView {
                        VStack(spacing: 16) {
                            headerCard(profile)
                            ForEach(groupedNodes(profile), id: \.proto) { group in
                                groupCard(profile: profile, proto: group.proto, nodes: group.nodes)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                } else {
                    emptyView
                }
            }
            .pageBackground()
            .navigationTitle("代理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        testAll()
                    } label: {
                        if isTesting {
                            ProgressView()
                        } else {
                            Label("测速", systemImage: "bolt.fill")
                        }
                    }
                    .disabled(isTesting || (store.selectedProfile?.nodes.isEmpty ?? true))
                }
            }
            .sheet(item: $editingNode) { node in
                if let profile = store.selectedProfile {
                    NodeEditView(node: node) { updated in
                        store.updateNode(updated, in: profile)
                    }
                }
            }
            .sheet(item: $detailNode) { node in
                NodeDetailView(node: node)
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("当前配置没有节点")
                .font(.headline)
            Text("到「配置」页导入订阅、扫码或手动添加节点")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func headerCard(_ profile: ProxyProfile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(profile.nodes.count) 个节点 · 延迟为 TCP 直连测量")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if store.profiles.count > 1 {
                Menu {
                    ForEach(store.profiles) { item in
                        Button {
                            store.selectProfile(item)
                        } label: {
                            Label(item.name,
                                  systemImage: item.id == profile.id ? "checkmark" : "doc")
                        }
                    }
                } label: {
                    Label("切换配置", systemImage: "arrow.left.arrow.right")
                        .font(.subheadline)
                }
            }
        }
        .padding(16)
        .cardStyle()
    }

    private func groupedNodes(_ profile: ProxyProfile)
        -> [(proto: ProxyProtocol, nodes: [ProxyNode])] {
        ProxyProtocol.allCases.compactMap { proto in
            let nodes = profile.nodes.filter { $0.proto == proto }
            return nodes.isEmpty ? nil : (proto: proto, nodes: nodes)
        }
    }

    private func groupCard(profile: ProxyProfile, proto: ProxyProtocol,
                           nodes: [ProxyNode]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(proto.displayName)
                    .font(.headline)
                Text("\(nodes.count)")
                    .font(.footnote.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(AppTheme.accentSoft)
                    .clipShape(Capsule())
                Spacer()
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(nodes) { node in
                    nodeCard(profile: profile, node: node)
                }
            }
        }
        .padding(16)
        .cardStyle()
    }

    private func nodeCard(profile: ProxyProfile, node: ProxyNode) -> some View {
        let isSelected = store.selectedNode?.id == node.id
            && store.selectedProfile?.id == profile.id
        return Button {
            store.selectNode(node, in: profile)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text(node.displayName)
                        .font(.subheadline.bold())
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                Text("\(node.server):\(node.port)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack {
                    Text(node.proto.displayName)
                        .font(.caption2.bold())
                        .foregroundStyle(AppTheme.accent)
                    Spacer()
                    latencyLabel(node)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? AppTheme.accentSoft : Color(.tertiarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? AppTheme.accent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                detailNode = node
            } label: {
                Label("查看详情", systemImage: "info.circle")
            }
            Button {
                editingNode = node
            } label: {
                Label("编辑节点", systemImage: "pencil")
            }
            Button(role: .destructive) {
                store.deleteNode(node, in: profile)
            } label: {
                Label("删除节点", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func latencyLabel(_ node: ProxyNode) -> some View {
        if let ms = store.latencies[node.id] {
            if ms >= 0 {
                Text("\(ms) ms")
                    .font(.caption.bold())
                    .foregroundStyle(AppTheme.latencyColor(ms))
            } else {
                Text("超时")
                    .font(.caption.bold())
                    .foregroundStyle(.red)
            }
        } else {
            Text("未测速")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private func testAll() {
        guard let profile = store.selectedProfile else { return }
        isTesting = true
        let nodes = profile.nodes
        LatencyTester.measure(nodes: nodes) { id, ms in
            store.latencies[id] = ms ?? -1
        }
        // 测速是并发异步的，这里只负责恢复按钮状态的大致时机；
        // 每个结果到达时都会单独刷新对应卡片。
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            isTesting = false
        }
    }
}

/// 节点详情
struct NodeDetailView: View {
    let node: ProxyNode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("基本信息") {
                    row("名称", node.displayName)
                    row("协议", node.proto.displayName)
                    row("服务器", node.server)
                    row("端口", "\(node.port)")
                    if !node.uuid.isEmpty { row("UUID", node.uuid) }
                    if !node.username.isEmpty { row("用户名", node.username) }
                    if !node.password.isEmpty { row("密码", "••••••••") }
                    if !node.method.isEmpty {
                        row(node.proto == .shadowsocks ? "加密方式" : "加密", node.method)
                    }
                    if node.alterId != 0 { row("alterId", "\(node.alterId)") }
                    if !node.flow.isEmpty { row("flow", node.flow) }
                }
                Section("传输与 TLS") {
                    row("传输层", node.network)
                    row("TLS", node.tlsEnabled ? "开启" : "关闭")
                    if !node.sni.isEmpty { row("SNI", node.sni) }
                    if !node.host.isEmpty { row("Host", node.host) }
                    if !node.path.isEmpty { row("路径", node.path) }
                    if !node.serviceName.isEmpty { row("gRPC 服务名", node.serviceName) }
                    if !node.alpn.isEmpty { row("ALPN", node.alpn.joined(separator: ", ")) }
                    if !node.fingerprint.isEmpty { row("uTLS 指纹", node.fingerprint) }
                    if !node.realityPublicKey.isEmpty { row("Reality 公钥", node.realityPublicKey) }
                    if node.allowInsecure { row("跳过证书验证", "是") }
                    if !node.plugin.isEmpty { row("插件", node.plugin) }
                }
                if !node.rawLink.isEmpty {
                    Section("原始链接") {
                        Text(node.rawLink)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("节点详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
