import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 配置页：配置/订阅卡片列表 + 右下角悬浮 + 导入菜单。
enum ImportKind: Identifiable {
    case qr
    case url
    case paste
    case manual

    var id: String {
        switch self {
        case .qr: return "qr"
        case .url: return "url"
        case .paste: return "paste"
        case .manual: return "manual"
        }
    }
}

struct ProfilesView: View {
    @EnvironmentObject private var store: NodeStore
    @State private var importKind: ImportKind?
    @State private var showFileImporter = false
    @State private var message: String?
    @State private var renamingProfile: ProxyProfile?
    @State private var renameText = ""
    @State private var updatingProfileID: UUID?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if store.profiles.isEmpty {
                        emptyView
                    } else {
                        ScrollView {
                            VStack(spacing: 14) {
                                ForEach(store.profiles) { profile in
                                    profileCard(profile)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .padding(.bottom, 80)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                importMenuButton
                    .padding(.trailing, 20)
                    .padding(.bottom, 20)
            }
            .pageBackground()
            .navigationTitle("配置")
            .sheet(item: $importKind) { kind in
                switch kind {
                case .qr:
                    QRImportView { text in
                        handleImportedText(text, sourceType: "qr", suggestedName: "扫码导入")
                    }
                case .url:
                    URLImportView { urlText in
                        Task { await importFromURL(urlText) }
                    }
                case .paste:
                    PasteImportView { text in
                        handleImportedText(text, sourceType: "paste", suggestedName: "粘贴导入")
                    }
                case .manual:
                    NodeEditView(node: ProxyNode()) { node in
                        store.addManualNode(node)
                        message = "已添加节点「\(node.displayName)」"
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.plainText, .json, .data],
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
            }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("知道了", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
            .alert("重命名配置", isPresented: Binding(
                get: { renamingProfile != nil },
                set: { if !$0 { renamingProfile = nil } }
            )) {
                TextField("配置名称", text: $renameText)
                Button("取消", role: .cancel) { renamingProfile = nil }
                Button("保存") {
                    if let profile = renamingProfile, !renameText.isEmpty {
                        store.renameProfile(profile, to: renameText)
                    }
                    renamingProfile = nil
                }
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("还没有配置")
                .font(.headline)
            Text("点右下角 +，扫码导入、粘贴链接或手动添加第一个节点")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 悬浮 + 导入菜单

    private var importMenuButton: some View {
        Menu {
            Button {
                importKind = .qr
            } label: {
                Label("扫码导入", systemImage: "qrcode.viewfinder")
            }
            Button {
                importKind = .url
            } label: {
                Label("URL 导入（订阅）", systemImage: "link")
            }
            Button {
                showFileImporter = true
            } label: {
                Label("文件导入", systemImage: "folder")
            }
            Button {
                importKind = .paste
            } label: {
                Label("粘贴导入", systemImage: "doc.on.clipboard")
            }
            Button {
                importKind = .manual
            } label: {
                Label("手动添加", systemImage: "pencil.line")
            }
        } label: {
            Image(systemName: "plus")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(AppTheme.accent)
                .clipShape(Circle())
                .shadow(color: AppTheme.accent.opacity(0.4), radius: 12, x: 0, y: 6)
        }
        .accessibilityLabel("导入配置")
    }

    // MARK: - 配置卡片

    private func profileCard(_ profile: ProxyProfile) -> some View {
        let isSelected = store.selectedProfile?.id == profile.id
        return Button {
            store.selectProfile(profile)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: profile.sourceType == "subscription" ? "link" : "doc.text")
                    .font(.title3)
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(profile.sourceTypeDisplayName) · \(profile.nodes.count) 个节点")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("更新于 \(profile.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                if updatingProfileID == profile.id {
                    ProgressView()
                } else if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .stroke(isSelected ? AppTheme.accent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if profile.sourceType == "subscription", !profile.sourceURL.isEmpty {
                Button {
                    Task { await updateSubscription(profile) }
                } label: {
                    Label("更新订阅", systemImage: "arrow.clockwise")
                }
            }
            Button {
                renameText = profile.name
                renamingProfile = profile
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button(role: .destructive) {
                store.deleteProfile(profile)
            } label: {
                Label("删除配置", systemImage: "trash")
            }
        }
    }

    // MARK: - 导入处理

    private func handleImportedText(_ text: String, sourceType: String, suggestedName: String) {
        let result = NodeLinkParser.parseMany(text)
        finishImport(result, name: suggestedName, sourceType: sourceType)
    }

    private func finishImport(_ result: NodeParseResult, name: String,
                              sourceType: String, sourceURL: String = "") {
        if result.nodes.isEmpty {
            message = "导入失败：\(result.errors.first ?? "没有解析到节点")"
            return
        }
        store.importNodes(result.nodes, name: name, sourceType: sourceType, sourceURL: sourceURL)
        if result.errors.isEmpty {
            message = "导入成功，共 \(result.nodes.count) 个节点"
        } else {
            message = "导入 \(result.nodes.count) 个节点，\(result.errors.count) 条失败：\n"
                + result.errors.prefix(3).joined(separator: "\n")
        }
    }

    private func importFromURL(_ urlText: String) async {
        do {
            let fetched = try await SubscriptionService.fetch(urlText: urlText)
            finishImport(fetched.result, name: fetched.suggestedName,
                         sourceType: "subscription", sourceURL: urlText)
        } catch {
            message = "订阅导入失败：\(error.localizedDescription)"
        }
    }

    private func updateSubscription(_ profile: ProxyProfile) async {
        updatingProfileID = profile.id
        defer { updatingProfileID = nil }
        do {
            let fetched = try await SubscriptionService.fetch(urlText: profile.sourceURL)
            finishImport(fetched.result, name: profile.name,
                         sourceType: "subscription", sourceURL: profile.sourceURL)
        } catch {
            message = "更新订阅失败：\(error.localizedDescription)"
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            message = "文件导入失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                guard let text = String(data: data, encoding: .utf8) else {
                    message = "文件不是 UTF-8 文本，无法解析"
                    return
                }
                let name = url.deletingPathExtension().lastPathComponent
                let parsed = NodeLinkParser.parseMany(text)
                finishImport(parsed, name: name.isEmpty ? "文件导入" : name,
                             sourceType: "file")
            } catch {
                message = "读取文件失败：\(error.localizedDescription)"
            }
        }
    }
}

// MARK: - URL 导入

struct URLImportView: View {
    var onImport: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("订阅链接 https://…", text: $urlText, axis: .vertical)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("支持 base64 订阅、明文多行链接、Clash/Mihomo YAML 与 sing-box JSON。")
                }
            }
            .navigationTitle("URL 导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        isLoading = true
                        onImport(urlText.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
                }
            }
        }
    }
}

// MARK: - 粘贴导入

struct PasteImportView: View {
    var onImport: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 180)
                        .font(.footnote.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let pasted = UIPasteboard.general.string {
                            text = pasted
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                } footer: {
                    Text("可粘贴 vmess://、vless://、ss://、trojan://、socks5:// 等链接（多行），或整段 base64 订阅、Shadowrocket conf、Clash YAML、sing-box JSON。")
                }
            }
            .navigationTitle("粘贴导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        onImport(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
