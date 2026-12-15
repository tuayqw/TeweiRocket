import SwiftUI
import UIKit

/// 工具页：外观、日志、备份、关于等设置项列表。
struct ToolsView: View {
    @EnvironmentObject private var store: NodeStore
    @EnvironmentObject private var tunnel: TunnelManager
    @AppStorage("appearanceMode") private var appearanceRaw = AppearanceMode.system.rawValue
    @State private var showBackupExport = false
    @State private var showBackupImport = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section("外观") {
                    Picker("深色模式", selection: $appearanceRaw) {
                        ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                    HStack {
                        Text("语言")
                        Spacer()
                        Text("简体中文")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("连接") {
                    HStack {
                        Text("VPN 状态")
                        Spacer()
                        Text(tunnel.statusDisplayName)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("出站模式")
                        Spacer()
                        Text(store.routingMode.displayName)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("配置 / 节点")
                        Spacer()
                        Text("\(store.profiles.count) 个配置 · \(store.allNodesCount) 个节点")
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        EngineLogView()
                    } label: {
                        Label("引擎日志", systemImage: "doc.text.magnifyingglass")
                    }
                }

                Section("备份") {
                    Button {
                        showBackupExport = true
                    } label: {
                        Label("导出备份（JSON）", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showBackupImport = true
                    } label: {
                        Label("导入备份", systemImage: "square.and.arrow.down")
                    }
                }

                Section("关于") {
                    HStack {
                        Text("特威火箭 Tewei Rocket")
                        Spacer()
                        Text("1.0.0")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("代理核心")
                        Spacer()
                        Text("sing-box v1.13.14")
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("关于与开源许可证", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("工具")
            .sheet(isPresented: $showBackupExport) {
                BackupExportView(json: store.exportBackupJSON())
            }
            .sheet(isPresented: $showBackupImport) {
                PasteImportView { text in
                    if store.importBackupJSON(text) {
                        message = "备份导入成功"
                    } else {
                        // 不是备份 JSON 时，按节点文本再试一次
                        let result = NodeLinkParser.parseMany(text)
                        if result.nodes.isEmpty {
                            message = "导入失败：内容不是有效的备份 JSON，也没有解析到节点"
                        } else {
                            store.importNodes(result.nodes, name: "导入的配置",
                                              sourceType: "paste")
                            message = "已导入 \(result.nodes.count) 个节点"
                        }
                    }
                }
            }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("知道了", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }
}

struct EngineLogView: View {
    @State private var logText = ""
    @State private var status: [String: String] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !status.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(status.keys.sorted(), id: \.self) { key in
                            HStack {
                                Text(key).foregroundStyle(.secondary)
                                Spacer()
                                Text(status[key] ?? "")
                                    .multilineTextAlignment(.trailing)
                            }
                            .font(.footnote)
                        }
                    }
                    .padding(12)
                    .cardStyle()
                }
                Text(logText)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .cardStyle()
            }
            .padding(16)
        }
        .pageBackground()
        .navigationTitle("引擎日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .onAppear { reload() }
    }

    private func reload() {
        logText = TunnelManager.readEngineLog()
        status = TunnelManager.readExtensionStatus()
    }
}

struct BackupExportView: View {
    let json: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("备份包含全部节点与凭据，请妥善保管，不要发给他人。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ScrollView {
                    Text(json)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    UIPasteboard.general.string = json
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制备份 JSON",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                ShareLink(item: json) {
                    Label("分享 / 保存到文件", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
            .navigationTitle("导出备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("特威火箭 Tewei Rocket")
                    .font(.title2.bold())
                Text("原创 iOS 代理客户端，支持扫码导入、订阅 URL、文件、粘贴与手动添加节点，协议包括 VMess、VLESS、Shadowsocks、Trojan、SOCKS5、HTTP 与 Hysteria2。界面布局借鉴 FlClash 安卓版的四栏形态，代码与素材均为原创。")
                Text("代理核心")
                    .font(.headline)
                Text("隧道核心使用开源项目 sing-box（SagerNet/sing-box，锁定 v1.13.14）的 libbox 库，通过 Packet Tunnel 网络扩展运行。sing-box 以 GNU GPL v3.0 或更高版本授权；本工程随附 THIRD_PARTY_NOTICES.md 说明来源与许可证，构建脚本会从官方仓库拉取对应版本源码编译。")
                Text("签名说明")
                    .font(.headline)
                Text("Packet Tunnel 需要带 Network Extension 权限的证书签名。免费 Apple ID 无法签这种权限，普通证书即使能装上也连不了；请使用付费 Apple Developer 证书，或带 Network Extension + App Group 权限的证书自签。")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .pageBackground()
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
