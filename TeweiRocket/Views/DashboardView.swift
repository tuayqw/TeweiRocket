import SwiftUI

/// 仪表盘：出站模式分段切换 + 中央大圆形启动/停止按钮 + 状态卡片。
struct DashboardView: View {
    @EnvironmentObject private var store: NodeStore
    @EnvironmentObject private var tunnel: TunnelManager
    @State private var showError = false
    @State private var now = Date()

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    modePicker
                    startButton
                    statusCard
                    trafficCard
                    if let node = store.selectedNode {
                        currentNodeCard(node)
                    } else {
                        emptyNodeCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .pageBackground()
            .navigationTitle("特威火箭")
            .onReceive(timer) { now = $0 }
            .alert("出错了", isPresented: $showError) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(tunnel.lastError ?? "未知错误")
            }
            .onChange(of: tunnel.lastError) { error in
                if error != nil { showError = true }
            }
        }
    }

    // MARK: - 模式切换（规则 / 全局 / 直连）

    private var modePicker: some View {
        VStack(spacing: 8) {
            Picker("出站模式", selection: Binding(
                get: { store.routingMode },
                set: { store.setRoutingMode($0) }
            )) {
                ForEach(RoutingMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(store.routingMode.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .cardStyle()
    }

    // MARK: - 中央大圆按钮

    private var startButton: some View {
        Button {
            toggleConnection()
        } label: {
            ZStack {
                Circle()
                    .fill(buttonColor)
                    .frame(width: 168, height: 168)
                    .shadow(color: buttonColor.opacity(0.35), radius: 18, x: 0, y: 8)
                VStack(spacing: 8) {
                    if tunnel.isTransitioning || tunnel.isBusy {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    } else {
                        Image(systemName: tunnel.isConnected ? "stop.fill" : "play.fill")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(buttonTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(buttonTitle)
        .padding(.vertical, 8)
    }

    private var buttonColor: Color {
        if tunnel.isConnected { return AppTheme.accent }
        if tunnel.isTransitioning || tunnel.isBusy { return AppTheme.accent.opacity(0.65) }
        return Color(.systemGray3)
    }

    private var buttonTitle: String {
        if tunnel.isBusy { return "处理中" }
        switch tunnel.status {
        case .connected: return "已连接"
        case .connecting, .reasserting: return "连接中"
        case .disconnecting: return "断开中"
        default: return "未连接"
        }
    }

    private func toggleConnection() {
        if tunnel.isConnected || tunnel.isTransitioning {
            tunnel.disconnect()
            return
        }
        guard let node = store.selectedNode else {
            tunnel.lastError = "还没有节点。请到「配置」页扫码导入、粘贴导入或手动添加一个节点。"
            return
        }
        Task {
            await tunnel.connect(node: node, mode: store.routingMode)
        }
    }

    // MARK: - 状态 / 流量 / 当前节点卡片

    private var statusCard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("连接状态")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(tunnel.statusDisplayName)
                    .font(.title3.bold())
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("连接时长")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(durationText)
                    .font(.title3.bold())
                    .monospacedDigit()
            }
        }
        .padding(16)
        .cardStyle()
    }

    private var durationText: String {
        guard tunnel.isConnected, let connectedDate = tunnel.connectedDate else {
            return "--:--:--"
        }
        let seconds = max(0, Int(now.timeIntervalSince(connectedDate)))
        return String(format: "%02d:%02d:%02d",
                      seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }

    /// 流量统计尚未接入核心的统计接口，如实占位，不编造数字。
    private var trafficCard: some View {
        HStack(spacing: 16) {
            trafficItem(title: "上传速率", systemImage: "arrow.up")
            Divider().frame(height: 36)
            trafficItem(title: "下载速率", systemImage: "arrow.down")
        }
        .padding(16)
        .cardStyle()
    }

    private func trafficItem(title: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("—")
                .font(.title3.bold())
            Text("统计未接入")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func currentNodeCard(_ node: ProxyNode) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "paperplane.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.accent)
                .frame(width: 44, height: 44)
                .background(AppTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("当前节点")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(node.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(node.proto.displayName) · \(node.server):\(node.port)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let ms = store.latencies[node.id], ms >= 0 {
                Text("\(ms) ms")
                    .font(.subheadline.bold())
                    .foregroundStyle(AppTheme.latencyColor(ms))
            }
        }
        .padding(16)
        .cardStyle()
    }

    private var emptyNodeCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "qrcode.viewfinder")
                .font(.largeTitle)
                .foregroundStyle(AppTheme.accent)
            Text("还没有节点")
                .font(.headline)
            Text("到「配置」页点右下角 +，扫码导入或手动添加 vmess / ss / socks5 等节点")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .cardStyle()
    }
}
