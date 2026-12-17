// SPDX-License-Identifier: GPL-3.0-only
//
//  StatusBarStore.swift
//  Status bar overrides via hotd0g.
//
//  SpringBoard reads /var/mobile/Library/SpringBoard/statusBarOverrides directly
//  (it is not a cfprefs domain), so unlike the SpringBoard preference keys this
//  can be written through the same hotd0g Library lease the Wallet cards use, and
//  it actually takes effect after a respring.
//

import Foundation

enum StatusBarStoreError: LocalizedError {
    case lease(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .lease(let s): return L("Could not obtain access: ") + s
        case .io(let s): return L("Read/write failed: ") + s
        }
    }
}

/// The user-facing override set. Each `…On` flag gates its value.
struct StatusBarConfig: Equatable, Codable {
    var carrierOn = false
    var carrier = ""
    var cellularType = 10
    /// Experimental (iOS 27 archive only): write the cellular entry without
    /// fixed signal-bar fields so SpringBoard may fill in the real bars.
    /// Default off; unverified on device. See CHANGELOG-EXP.md.
    var realBarsExperimental = false
    var secondaryCarrierOn = false
    var secondaryCarrier = ""
    var timeOn = false
    var time = ""
    var batteryOn = false
    var battery = 100
    var gsmOn = false
    var gsmBars = 4
    var secondaryGsmOn = false
    var secondaryGsmBars = 4
    var wifiOn = false
    var wifiBars = 3
    var breadcrumbOn = false
    var breadcrumb = ""
    var hideVPN = false
    var hideLocation = false
    var hideRotationLock = false
    var hideAlarm = false
    var hideRingerSilence = false
    var hideQuietMode = false
    var hideBluetooth = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        carrierOn = try c.decodeIfPresent(Bool.self, forKey: .carrierOn) ?? false
        carrier = try c.decodeIfPresent(String.self, forKey: .carrier) ?? ""
        cellularType = try c.decodeIfPresent(Int.self, forKey: .cellularType) ?? 10
        realBarsExperimental = try c.decodeIfPresent(Bool.self, forKey: .realBarsExperimental) ?? false
        secondaryCarrierOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryCarrierOn) ?? false
        secondaryCarrier = try c.decodeIfPresent(String.self, forKey: .secondaryCarrier) ?? ""
        timeOn = try c.decodeIfPresent(Bool.self, forKey: .timeOn) ?? false
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        batteryOn = try c.decodeIfPresent(Bool.self, forKey: .batteryOn) ?? false
        battery = try c.decodeIfPresent(Int.self, forKey: .battery) ?? 100
        gsmOn = try c.decodeIfPresent(Bool.self, forKey: .gsmOn) ?? false
        gsmBars = try c.decodeIfPresent(Int.self, forKey: .gsmBars) ?? 4
        secondaryGsmOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryGsmOn) ?? false
        secondaryGsmBars = try c.decodeIfPresent(Int.self, forKey: .secondaryGsmBars) ?? 4
        wifiOn = try c.decodeIfPresent(Bool.self, forKey: .wifiOn) ?? false
        wifiBars = try c.decodeIfPresent(Int.self, forKey: .wifiBars) ?? 3
        breadcrumbOn = try c.decodeIfPresent(Bool.self, forKey: .breadcrumbOn) ?? false
        breadcrumb = try c.decodeIfPresent(String.self, forKey: .breadcrumb) ?? ""
        hideVPN = try c.decodeIfPresent(Bool.self, forKey: .hideVPN) ?? false
        hideLocation = try c.decodeIfPresent(Bool.self, forKey: .hideLocation) ?? false
        hideRotationLock = try c.decodeIfPresent(Bool.self, forKey: .hideRotationLock) ?? false
        hideAlarm = try c.decodeIfPresent(Bool.self, forKey: .hideAlarm) ?? false
        hideRingerSilence = try c.decodeIfPresent(Bool.self, forKey: .hideRingerSilence) ?? false
        hideQuietMode = try c.decodeIfPresent(Bool.self, forKey: .hideQuietMode) ?? false
        hideBluetooth = try c.decodeIfPresent(Bool.self, forKey: .hideBluetooth) ?? false
    }

    var isEmpty: Bool { self == StatusBarConfig() }

    var hasHiddenIcons: Bool {
        hideVPN || hideLocation || hideRotationLock || hideAlarm || hideRingerSilence || hideQuietMode || hideBluetooth
    }

    var hasCarrierName: Bool {
        (carrierOn && !carrier.isEmpty) || (secondaryCarrierOn && !secondaryCarrier.isEmpty)
    }

    var hasAnyArchiveOverride: Bool {
        hasCarrierName
            || realBarsExperimental
            || (timeOn && !time.isEmpty)
            || batteryOn
            || gsmOn
            || secondaryGsmOn
            || wifiOn
            || (breadcrumbOn && !breadcrumb.isEmpty)
            || hasHiddenIcons
    }

    /// Only undo an applied icon override. Incomplete text fields must still
    /// go through validation instead of triggering a restore.
    func restoresLastHiddenIcon(from previous: StatusBarConfig) -> Bool {
        previous.hasHiddenIcons && !hasAnyArchiveOverride
            && !carrierOn && !secondaryCarrierOn && !timeOn && !breadcrumbOn
    }

    func toNative() -> FacetStatusBarConfig {
        var c = FacetStatusBarConfig()
        c.overrideCarrier = carrierOn ? 1 : 0
        c.overrideSecondaryCarrier = secondaryCarrierOn ? 1 : 0
        c.overrideTime = timeOn ? 1 : 0
        c.overrideBattery = batteryOn ? 1 : 0
        c.batteryCapacity = Int32(battery)
        c.overrideGSMBars = gsmOn ? 1 : 0
        c.gsmBars = Int32(gsmBars)
        c.overrideSecondaryGSMBars = secondaryGsmOn ? 1 : 0
        c.secondaryGsmBars = Int32(secondaryGsmBars)
        c.overrideWiFiBars = wifiOn ? 1 : 0
        c.wifiBars = Int32(wifiBars)
        c.overrideBreadcrumb = breadcrumbOn ? 1 : 0
        setCString(carrier, into: &c.carrier)
        setCString(secondaryCarrier, into: &c.secondaryCarrier)
        setCString(time, into: &c.timeText)
        setCString(breadcrumb, into: &c.breadcrumb)
        return c
    }
}

/// Copies a Swift string into a fixed C char array tuple, truncating to fit.
private func setCString<T>(_ s: String, into dest: inout T) {
    withUnsafeMutableBytes(of: &dest) { raw in
        guard let base = raw.baseAddress else { return }
        let cap = raw.count
        memset(base, 0, cap)
        let bytes = Array(s.utf8.prefix(cap - 1))
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { memcpy(base, s, bytes.count) }
        }
    }
}

final class StatusBarStore {
    static let shared = StatusBarStore()

    private let fm = FileManager.default
    private let file = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    private let archiveFile = StatusBarArchive.path

    /// iOS 27+ reads StatusBarOverrides.archive instead of the classic struct.
    var usesArchive: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }
    let accessMethod = "hotd0g · AirBeep shim"

    private let inPlaceDir = "/private/var/mobile/Library/SpringBoard/.facet-statusbar"
    private var inPlaceBackupPath: String { inPlaceDir + "/statusBarOverrides.orig" }
    private var inPlaceArchiveBackupPath: String { inPlaceDir + "/StatusBarOverrides.archive.orig" }
    fileprivate var inPlaceConfigPath: String { inPlaceDir + "/statusBar-config.json" }

    private var legacyBackupURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/StatusBarBackup/statusBarOverrides")
    }

    private var legacyArchiveBackupURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/StatusBarBackup/StatusBarOverrides.archive")
    }

    fileprivate func migrateLegacyIfNeeded() {
        if fm.fileExists(atPath: legacyBackupURL.path),
           let data = try? Data(contentsOf: legacyBackupURL) {
            if !Hotd0g.fileExists(inPlaceBackupPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceBackupPath, data)
            }
            if Hotd0g.fileExists(inPlaceBackupPath) {
                try? fm.removeItem(at: legacyBackupURL)
            }
        }
        if fm.fileExists(atPath: legacyArchiveBackupURL.path),
           let data = try? Data(contentsOf: legacyArchiveBackupURL) {
            if !Hotd0g.fileExists(inPlaceArchiveBackupPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceArchiveBackupPath, data)
            }
            if Hotd0g.fileExists(inPlaceArchiveBackupPath) {
                try? fm.removeItem(at: legacyArchiveBackupURL)
            }
        }
        let legacyCfg = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/statusBar-config.json")
        if fm.fileExists(atPath: legacyCfg.path),
           let data = try? Data(contentsOf: legacyCfg) {
            if !Hotd0g.fileExists(inPlaceConfigPath) {
                try? Hotd0g.ensureDirectory(inPlaceDir)
                try? Hotd0g.writeCreating(inPlaceConfigPath, data)
            }
            if Hotd0g.fileExists(inPlaceConfigPath) {
                try? fm.removeItem(at: legacyCfg)
            }
        }
    }

    var hasBackup: Bool {
        migrateLegacyIfNeeded()
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return Hotd0g.fileExists(bakPath) || Hotd0g.fileExists(livePath)
    }

    var backupDate: Date? {
        migrateLegacyIfNeeded()
        let bakPath = usesArchive ? inPlaceArchiveBackupPath : inPlaceBackupPath
        let livePath = usesArchive ? archiveFile : file
        return Hotd0g.modificationDate(bakPath) ?? Hotd0g.modificationDate(livePath)
    }

    /// Snapshots the current override file (in-place in SpringBoard/.facet-statusbar) before writes.
    private func backupOriginalIfNeeded(_ log: (String) -> Void) throws {
        migrateLegacyIfNeeded()
        try Hotd0g.ensureDirectory(inPlaceDir)
        if !Hotd0g.fileExists(inPlaceBackupPath) {
            if let data = try Hotd0g.readOptional(file) {
                try Hotd0g.writeCreating(inPlaceBackupPath, data)
                log("backed up original statusBarOverrides (\(data.count)B)")
            } else {
                try Hotd0g.writeCreating(inPlaceBackupPath, Data())
                log("no original statusBarOverrides; recorded empty backup")
            }
        } else {
            // Touch backup timestamp on each operation while preserving original payload
            if let orig = try? Hotd0g.readOptional(inPlaceBackupPath) {
                try? Hotd0g.writeCreating(inPlaceBackupPath, orig)
            }
        }
        if !Hotd0g.fileExists(inPlaceArchiveBackupPath) {
            if let data = try Hotd0g.readOptional(archiveFile) {
                try Hotd0g.writeCreating(inPlaceArchiveBackupPath, data)
                log("backed up original StatusBarOverrides.archive (\(data.count)B)")
            } else {
                try Hotd0g.writeCreating(inPlaceArchiveBackupPath, Data())
                log("no original StatusBarOverrides.archive; recorded empty backup")
            }
        } else {
            if let orig = try? Hotd0g.readOptional(inPlaceArchiveBackupPath) {
                try? Hotd0g.writeCreating(inPlaceArchiveBackupPath, orig)
            }
        }
    }

    func apply(_ config: StatusBarConfig, log: (String) -> Void) throws {
        try backupOriginalIfNeeded(log)

        if usesArchive {
            guard config.hasAnyArchiveOverride else {
                throw StatusBarStoreError.io(L("Enable at least one status bar override before applying."))
            }
            guard let data = StatusBarArchive.data(from: config) else {
                throw StatusBarStoreError.io(L("could not build StatusBarOverrides.archive"))
            }
            try Hotd0g.writeCreating(archiveFile, data)
            if let readback = try Hotd0g.readOptional(archiveFile), readback == data {
                log("wrote + verified StatusBarOverrides.archive (\(data.count)B)")
            } else {
                throw StatusBarStoreError.io(L("verification failed: StatusBarOverrides.archive"))
            }
            return
        }

        let data = FacetStatusBarOverrideData(config.toNative())
        try Hotd0g.writeCreating(file, data)
        // Read back to confirm SpringBoard will see our bytes.
        if let readback = try Hotd0g.readOptional(file), readback == data {
            log("wrote + verified statusBarOverrides (\(data.count)B)")
        } else {
            throw StatusBarStoreError.io(L("verification failed: statusBarOverrides"))
        }
    }

    func restore(log: (String) -> Void) throws {
        // Stock iOS has neither statusBarOverrides nor StatusBarOverrides.archive.
        // Removing both directly avoids writing back a stale/modified backup
        // captured after a reinstall or bundle-ID change.
        try Hotd0g.remove(file)
        log("removed statusBarOverrides")
        try Hotd0g.remove(archiveFile)
        log("removed StatusBarOverrides.archive (reboot required; do not respring)")

        let activePath = usesArchive ? archiveFile : file
        if try Hotd0g.readOptional(activePath) != nil {
            let name = usesArchive ? "StatusBarOverrides.archive" : "statusBarOverrides"
            throw StatusBarStoreError.io(L("verification failed: ") + name)
        }
        try? Hotd0g.remove(inPlaceBackupPath)
        try? Hotd0g.remove(inPlaceArchiveBackupPath)
    }

    /// Undo the active archive when the user turns off the last hidden icon.
    func restoreIconArchive(log: (String) -> Void) throws {
        try Hotd0g.remove(archiveFile)
        guard try Hotd0g.readOptional(archiveFile) == nil else {
            throw StatusBarStoreError.io(L("verification failed: StatusBarOverrides.archive"))
        }
        try? Hotd0g.remove(inPlaceArchiveBackupPath)
        log("removed and verified StatusBarOverrides.archive (reboot required)")
    }

    func diagnostics() -> String {
        var lines: [String] = ["signing: " + Hotd0g.signingSummary()]
        lines.append("connect: " + (Hotd0g.connect() ? "ok" : "failed"))
        lines.append("route: \(usesArchive ? "StatusBarOverrides.archive (iOS 27+)" : "classic struct")")
        do {
            let current = try Hotd0g.readOptional(file)
            lines.append("statusBarOverrides: \(current.map { "\($0.count)B" } ?? "absent") (struct \(FacetStatusBarOverrideDataSize())B)")
        } catch {
            lines.append("statusBarOverrides: read failed (\(error.localizedDescription))")
        }
        do {
            let archive = try Hotd0g.readOptional(archiveFile)
            if let archive {
                let summary: String
                if let names = StatusBarArchive.carrierNames(from: archive) {
                    summary = "carrier=\(names.primary ?? "-")/\(names.secondary ?? "-")"
                } else {
                    summary = "carrier decode failed"
                }
                lines.append("StatusBarOverrides.archive: \(archive.count)B \(summary)")
            } else {
                lines.append("StatusBarOverrides.archive: absent")
            }
        } catch {
            lines.append("StatusBarOverrides.archive: read failed (\(error.localizedDescription))")
        }
        lines.append("backup: \(hasBackup)")
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class StatusBarModel: ObservableObject {
    @Published var config = StatusBarConfig()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var diagnostics = ""
    /// Controls whether the alert offers NeoSpring respring.
    /// Must stay false after an iOS 27+ restore (respringing causes SpringBoard
    /// to write systemstatusd's cached override back to disk).
    @Published var offerRespring = false

    private var applied = StatusBarConfig()

    /// Persisted in-place under `/private/var/mobile/Library/SpringBoard/.facet-statusbar`
    /// so it survives both immediate respring and Facet uninstall/reinstall.
    private var inPlaceConfigPath: String {
        StatusBarStore.shared.inPlaceConfigPath
    }

    private func loadConfig() -> StatusBarConfig? {
        StatusBarStore.shared.migrateLegacyIfNeeded()
        guard let data = (try? Hotd0g.readOptional(inPlaceConfigPath)) ?? nil,
              let saved = try? JSONDecoder().decode(StatusBarConfig.self, from: data) else { return nil }
        return saved
    }

    private func saveConfig(_ config: StatusBarConfig) {
        let dir = (inPlaceConfigPath as NSString).deletingLastPathComponent
        try? Hotd0g.ensureDirectory(dir)
        if let data = try? JSONEncoder().encode(config) {
            try? Hotd0g.writeCreating(inPlaceConfigPath, data)
        }
    }

    var accessMethod: String { StatusBarStore.shared.accessMethod }
    var usesArchive: Bool { StatusBarStore.shared.usesArchive }
    var hasBackup: Bool { StatusBarStore.shared.hasBackup }
    var backupDate: Date? { StatusBarStore.shared.backupDate }

    // Saved preferences can outlive the archive or come from a previous encoder.
    var canApply: Bool {
        config != applied || (usesArchive && config.hasCarrierName)
    }

    init() {
        if let saved = loadConfig() {
            config = saved
            applied = saved
        }
    }

    func apply() async {
        guard !busy else { return }
        let desired = config
        let restoringIcons = usesArchive && desired.restoresLastHiddenIcon(from: applied)
        busy = true
        busyTitle = restoringIcons ? L("Restoring…") : L("Applying changes…")
        log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = StatusBarStore.shared
                if restoringIcons {
                    try store.restoreIconArchive(log: { collector.add($0) })
                } else {
                    try store.apply(desired, log: { collector.add($0) })
                }
                return .success(())
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            applied = desired
            saveConfig(desired)
            if restoringIcons {
                offerRespring = false
                alertMessage = L("Original status bar restored. Restart your device without refreshing SpringBoard.")
                return
            }
            offerRespring = true
            if StatusBarStore.shared.usesArchive {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply. When restoring later, reboot immediately without respringing.")
            } else {
                alertMessage = L("Status bar overrides written. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Restoring…"); log = []
        let collector = LineCollector()
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try StatusBarStore.shared.restore(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("[Err] \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success:
            config = StatusBarConfig()
            applied = config
            try? Hotd0g.remove(inPlaceConfigPath)
            if StatusBarStore.shared.usesArchive {
                offerRespring = false
                alertMessage = L("Status bar archive removed. Reboot your device immediately without respringing — respringing causes SpringBoard to write the old override back from systemstatusd.")
            } else {
                offerRespring = true
                alertMessage = L("Status bar restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Running diagnostics…")
        diagnostics = await Task.detached { StatusBarStore.shared.diagnostics() }.value
        busy = false
    }
}
