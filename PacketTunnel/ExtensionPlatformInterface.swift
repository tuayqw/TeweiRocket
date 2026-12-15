import Foundation
import Libbox
import Network
import NetworkExtension
import UserNotifications
import os.log

/// libbox 平台接口实现（原创代码）。
/// 方法集依据 sing-box v1.13.14 experimental/libbox/platform.go 与
/// command_server.go 的 CommandServerHandler 核对。
final class ExtensionPlatformInterface: NSObject,
    LibboxPlatformInterfaceProtocol,
    LibboxCommandServerHandlerProtocol
{
    private static let logger = Logger(
        subsystem: "cn.teweikj.teweirocket", category: "PlatformInterface")

    private weak var provider: PacketTunnelProvider?
    private var networkSettings: NEPacketTunnelNetworkSettings?
    private var pathMonitor: NWPathMonitor?
    private var lastInterfaceName: String?

    init(provider: PacketTunnelProvider) {
        self.provider = provider
        super.init()
    }

    func reset() {
        networkSettings = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        lastInterfaceName = nil
    }

    // MARK: - LibboxPlatformInterfaceProtocol

    func localDNSTransport() -> LibboxLocalDNSTransportProtocol? {
        // 不借用系统 DNS 解析器，核心用配置里的 DNS 服务器。
        nil
    }

    func usePlatformAutoDetectInterfaceControl() -> Bool {
        // iOS 上不需要（也没有）Android 的 protect(fd) 机制。
        false
    }

    func autoDetectInterfaceControl(_ fd: Int32) throws {}

    func openTun(_ options: LibboxTunOptionsProtocol?,
                 ret0_: UnsafeMutablePointer<Int32>?) throws {
        guard let options else {
            throw NSError(domain: "TeweiRocket", code: -10,
                          userInfo: [NSLocalizedDescriptionKey: "TUN 选项为空"])
        }
        guard let ret0_ else {
            throw NSError(domain: "TeweiRocket", code: -11,
                          userInfo: [NSLocalizedDescriptionKey: "TUN 返回指针为空"])
        }
        guard let provider else {
            throw NSError(domain: "TeweiRocket", code: -12,
                          userInfo: [NSLocalizedDescriptionKey: "隧道扩展已释放"])
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: options.getMTU())

        if options.getAutoRoute() {
            // DNS 劫持地址：核心给出的 TUN 内 DNS 地址
            var dnsError: NSError?
            if let dnsBox = options.getDNSServerAddress(&dnsError) {
                let dnsServer = dnsBox.value
                if !dnsServer.isEmpty {
                    settings.dnsSettings = NEDNSSettings(servers: [dnsServer])
                }
            } else if let dnsError {
                throw dnsError
            }

            let ipv4Prefixes = Self.routePrefixes(options.getInet4Address())
            if !ipv4Prefixes.isEmpty {
                let ipv4Settings = NEIPv4Settings(
                    addresses: ipv4Prefixes.map(\.address),
                    subnetMasks: ipv4Prefixes.map(\.mask))
                var routes = Self.routePrefixes(options.getInet4RouteAddress()).map {
                    NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask)
                }
                if routes.isEmpty {
                    routes = [NEIPv4Route.default()]
                }
                ipv4Settings.includedRoutes = routes
                ipv4Settings.excludedRoutes =
                    Self.routePrefixes(options.getInet4RouteExcludeAddress()).map {
                        NEIPv4Route(destinationAddress: $0.address, subnetMask: $0.mask)
                    }
                settings.ipv4Settings = ipv4Settings
            }

            let ipv6Prefixes = Self.routePrefixes(options.getInet6Address())
            if !ipv6Prefixes.isEmpty {
                let ipv6Settings = NEIPv6Settings(
                    addresses: ipv6Prefixes.map(\.address),
                    networkPrefixLengths: ipv6Prefixes.map { NSNumber(value: $0.prefix) })
                var routes = Self.routePrefixes(options.getInet6RouteAddress()).map {
                    NEIPv6Route(destinationAddress: $0.address,
                                networkPrefixLength: NSNumber(value: $0.prefix))
                }
                if routes.isEmpty {
                    routes = [NEIPv6Route.default()]
                }
                ipv6Settings.includedRoutes = routes
                ipv6Settings.excludedRoutes =
                    Self.routePrefixes(options.getInet6RouteExcludeAddress()).map {
                        NEIPv6Route(destinationAddress: $0.address,
                                    networkPrefixLength: NSNumber(value: $0.prefix))
                    }
                settings.ipv6Settings = ipv6Settings
            }
        }

        if options.isHTTPProxyEnabled() {
            let proxySettings = NEProxySettings()
            let proxyServer = NEProxyServer(
                address: options.getHTTPProxyServer(),
                port: Int(options.getHTTPProxyServerPort()))
            proxySettings.httpServer = proxyServer
            proxySettings.httpsServer = proxyServer
            proxySettings.httpEnabled = true
            proxySettings.httpsEnabled = true
            settings.proxySettings = proxySettings
        }

        networkSettings = settings

        // setTunnelNetworkSettings 是异步的，这里同步等待完成再把 TUN fd 交给核心。
        let semaphore = DispatchSemaphore(value: 0)
        var applyError: Error?
        provider.setTunnelNetworkSettings(settings) { error in
            applyError = error
            semaphore.signal()
        }
        semaphore.wait()
        if let applyError {
            throw applyError
        }

        if let tunFd = provider.packetFlow.value(
            forKeyPath: "socket.fileDescriptor") as? Int32 {
            ret0_.pointee = tunFd
            return
        }
        let tunFd = LibboxGetTunnelFileDescriptor()
        if tunFd != -1 {
            ret0_.pointee = tunFd
            return
        }
        throw NSError(domain: "TeweiRocket", code: -13,
                      userInfo: [NSLocalizedDescriptionKey: "找不到 TUN 文件描述符"])
    }

    func useProcFS() -> Bool {
        false
    }

    func findConnectionOwner(_ ipProtocol: Int32, sourceAddress: String?,
                             sourcePort: Int32, destinationAddress: String?,
                             destinationPort: Int32) throws -> LibboxConnectionOwner {
        throw NSError(domain: "TeweiRocket", code: -14,
                      userInfo: [NSLocalizedDescriptionKey: "iOS 不提供连接所属进程信息"])
    }

    func startDefaultInterfaceMonitor(
        _ listener: LibboxInterfaceUpdateListenerProtocol?) throws {
        guard let listener else { return }
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        let semaphore = DispatchSemaphore(value: 0)
        var first = true
        monitor.pathUpdateHandler = { [weak self] path in
            self?.notifyDefaultInterface(listener: listener, path: path)
            if first {
                first = false
                semaphore.signal()
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        // 等第一次路径回调，避免核心在不知道默认接口时就开始拨号
        _ = semaphore.wait(timeout: .now() + 3)
    }

    func closeDefaultInterfaceMonitor(
        _ listener: LibboxInterfaceUpdateListenerProtocol?) throws {
        pathMonitor?.cancel()
        pathMonitor = nil
        lastInterfaceName = nil
    }

    private func notifyDefaultInterface(
        listener: LibboxInterfaceUpdateListenerProtocol, path: NWPath) {
        guard path.status != .unsatisfied,
              let interface = path.availableInterfaces.first else {
            if lastInterfaceName != nil {
                lastInterfaceName = nil
                listener.updateDefaultInterface("", interfaceIndex: -1,
                                                isExpensive: false, isConstrained: false)
            }
            return
        }
        if interface.name == lastInterfaceName {
            return
        }
        lastInterfaceName = interface.name
        listener.updateDefaultInterface(
            interface.name,
            interfaceIndex: Int32(interface.index),
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained)
    }

    func getInterfaces() throws -> LibboxNetworkInterfaceIteratorProtocol {
        let monitor = pathMonitor ?? NWPathMonitor()
        let path = monitor.currentPath
        var interfaces: [LibboxNetworkInterface] = []
        if path.status != .unsatisfied {
            for interface in path.availableInterfaces {
                let item = LibboxNetworkInterface()
                item.index = Int32(interface.index)
                item.mtu = 0
                item.name = interface.name
                item.addresses = StringArrayIterator([])
                item.flags = 0
                switch interface.type {
                case .wifi:
                    item.type = LibboxInterfaceTypeWIFI
                case .cellular:
                    item.type = LibboxInterfaceTypeCellular
                case .wiredEthernet:
                    item.type = LibboxInterfaceTypeEthernet
                default:
                    item.type = LibboxInterfaceTypeOther
                }
                item.dnsServer = StringArrayIterator([])
                item.metered = path.isExpensive
                interfaces.append(item)
            }
        }
        return NetworkInterfaceArrayIterator(interfaces)
    }

    func underNetworkExtension() -> Bool {
        true
    }

    func includeAllNetworks() -> Bool {
        false
    }

    func readWIFIState() -> LibboxWIFIState? {
        // 未申请 HotspotConfiguration/定位权限，不提供 Wi-Fi 状态；
        // 规则里不要依赖 ssid/bssid 匹配。
        nil
    }

    func systemCertificates() -> LibboxStringIteratorProtocol? {
        nil
    }

    func clearDNSCache() {
        guard let provider, let networkSettings else { return }
        provider.reasserting = true
        provider.setTunnelNetworkSettings(nil) { _ in
            provider.setTunnelNetworkSettings(networkSettings) { _ in
                provider.reasserting = false
            }
        }
    }

    func sendNotification(_ notification: LibboxNotification?) throws {
        guard let notification else { return }
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.subtitle = notification.subtitle
        content.body = notification.body
        let identifier = notification.identifier.isEmpty
            ? UUID().uuidString : notification.identifier
        let request = UNNotificationRequest(
            identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Self.logger.error("post notification failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - LibboxCommandServerHandlerProtocol

    func serviceStop() throws {
        provider?.stopFromCore()
    }

    func serviceReload() throws {
        try provider?.reloadFromCore()
    }

    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus {
        let status = LibboxSystemProxyStatus()
        if let proxySettings = networkSettings?.proxySettings,
           proxySettings.httpServer != nil {
            status.available = true
            status.enabled = proxySettings.httpEnabled
        } else {
            status.available = false
            status.enabled = false
        }
        return status
    }

    func setSystemProxyEnabled(_ enabled: Bool) throws {
        guard let provider, let networkSettings,
              let proxySettings = networkSettings.proxySettings,
              proxySettings.httpServer != nil else {
            return
        }
        proxySettings.httpEnabled = enabled
        proxySettings.httpsEnabled = enabled
        networkSettings.proxySettings = proxySettings
        let semaphore = DispatchSemaphore(value: 0)
        var applyError: Error?
        provider.setTunnelNetworkSettings(networkSettings) { error in
            applyError = error
            semaphore.signal()
        }
        semaphore.wait()
        if let applyError {
            throw applyError
        }
    }

    func writeDebugMessage(_ message: String?) {
        guard let message else { return }
        Self.logger.debug("\(message)")
    }

    // MARK: - 迭代器工具

    private struct RoutePrefixValue {
        var address: String
        var mask: String
        var prefix: Int32
    }

    private static func routePrefixes(
        _ iterator: LibboxRoutePrefixIteratorProtocol?) -> [RoutePrefixValue] {
        guard let iterator else { return [] }
        var result: [RoutePrefixValue] = []
        while iterator.hasNext() {
            guard let prefix = iterator.next() else { break }
            result.append(RoutePrefixValue(
                address: prefix.address(),
                mask: prefix.mask(),
                prefix: prefix.prefix()))
        }
        return result
    }
}

/// libbox StringIterator 的 Swift 实现
final class StringArrayIterator: NSObject, LibboxStringIteratorProtocol {
    private var values: [String]
    private var index = 0

    init(_ values: [String]) {
        self.values = values
        super.init()
    }

    func len() -> Int32 {
        Int32(values.count - index)
    }

    func hasNext() -> Bool {
        index < values.count
    }

    func next() -> String {
        guard index < values.count else { return "" }
        defer { index += 1 }
        return values[index]
    }
}

/// libbox NetworkInterfaceIterator 的 Swift 实现
final class NetworkInterfaceArrayIterator: NSObject,
    LibboxNetworkInterfaceIteratorProtocol
{
    private var values: [LibboxNetworkInterface]
    private var index = 0

    init(_ values: [LibboxNetworkInterface]) {
        self.values = values
        super.init()
    }

    func hasNext() -> Bool {
        index < values.count
    }

    func next() -> LibboxNetworkInterface? {
        guard index < values.count else { return nil }
        defer { index += 1 }
        return values[index]
    }
}
