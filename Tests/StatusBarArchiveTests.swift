// SPDX-License-Identifier: GPL-3.0-only
// Standalone Foundation regression checks. Run scripts/test-status-bar.sh on macOS.
import Foundation

@main
enum StatusBarArchiveTests {
    static func main() throws {
        try checkHiddenIcons()
        try checkRealBarsExperimental()
        let names: [String?] = ["Primary", "电信🌏", String(repeating: "星", count: 70), nil]
        let bars: [Int?] = [nil, 0, 4]
        for primary in names {
            for secondary in names {
                for count in bars {
                    let data = StatusBarArchive.data(
                        primaryCarrier: primary,
                        secondaryCarrier: secondary,
                        primaryBars: count,
                        secondaryBars: count
                    )!
                    check(data, primary: primary, secondary: secondary)
                }
            }
        }

        // Mixed archives should not require unarchiving unrelated system classes.
        var config = StatusBarConfig()
        config.secondaryCarrierOn = true
        config.secondaryCarrier = "Secondary"
        config.batteryOn = true
        config.wifiOn = true
        config.timeOn = true
        config.time = "12:34"
        let mixed = StatusBarArchive.data(from: config)!
        check(mixed, primary: nil, secondary: config.secondaryCarrier)

        let plist = try PropertyListSerialization.propertyList(from: mixed, format: nil)
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        check(xml, primary: nil, secondary: config.secondaryCarrier)
        precondition(StatusBarArchive.carrierNames(from: Data("invalid".utf8)) == nil)
        print("Status bar archive checks passed")
    }

    /// Experimental real-bars mode: bar fields omitted, type still written,
    /// network-type-only config still produces a cellular entry, and the
    /// default (off) behaviour keeps the fixed bar values.
    private static func checkRealBarsExperimental() throws {
        func entries(_ data: Data) -> [[String: Any]] {
            let plist = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
            return (plist["$objects"] as! [Any]).compactMap { $0 as? [String: Any] }
        }

        // Old saved configs without the new key decode with it off.
        let legacy = try JSONDecoder().decode(StatusBarConfig.self, from: Data("{}".utf8))
        precondition(!legacy.realBarsExperimental)
        precondition(!legacy.hasAnyArchiveOverride)

        // Network type only + experimental on: cellular entry exists,
        // type 14 (Satellite) written, no bar fields anywhere.
        var exp = StatusBarConfig()
        exp.realBarsExperimental = true
        exp.cellularType = 14
        precondition(exp.hasAnyArchiveOverride)
        let expEntries = entries(StatusBarArchive.data(from: exp)!)
        precondition(expEntries.contains { $0["cellularEntry"] != nil })
        precondition(!expEntries.contains { $0["secondaryCellularEntry"] != nil })
        precondition(expEntries.contains { $0["type"] as? Int == 14 })
        precondition(!expEntries.contains { $0["displayValue"] != nil })
        precondition(!expEntries.contains { $0["rawValue"] != nil })
        precondition(!expEntries.contains { $0["displayRawValue"] != nil })

        // Experimental on overrides fixed bar counts, primary and secondary.
        var both = StatusBarConfig()
        both.realBarsExperimental = true
        both.gsmOn = true
        both.gsmBars = 2
        both.secondaryCarrierOn = true
        both.secondaryCarrier = "Secondary"
        both.secondaryGsmOn = true
        both.secondaryGsmBars = 1
        let bothEntries = entries(StatusBarArchive.data(from: both)!)
        precondition(bothEntries.contains { $0["secondaryCellularEntry"] != nil })
        precondition(!bothEntries.contains { $0["displayValue"] != nil || $0["rawValue"] != nil })

        // Experimental off: unchanged upstream behaviour, fixed bars written.
        var fixed = StatusBarConfig()
        fixed.carrierOn = true
        fixed.carrier = "Facet"
        fixed.gsmOn = true
        fixed.gsmBars = 3
        let fixedEntries = entries(StatusBarArchive.data(from: fixed)!)
        precondition(fixedEntries.contains { $0["displayValue"] as? Int == 3 && $0["rawValue"] as? Int == 3 })
    }

    private static func checkHiddenIcons() throws {
        let icons: [WritableKeyPath<StatusBarConfig, Bool>] = [
            \.hideVPN, \.hideLocation, \.hideRotationLock, \.hideAlarm, \.hideRingerSilence, \.hideQuietMode, \.hideBluetooth,
        ]
        let empty = StatusBarConfig()
        precondition(!empty.restoresLastHiddenIcon(from: empty))
        for icon in icons {
            var saved = StatusBarConfig()
            saved[keyPath: icon] = true
            let previous = try JSONDecoder().decode(StatusBarConfig.self, from: JSONEncoder().encode(saved))
            precondition(empty.restoresLastHiddenIcon(from: previous))
            precondition(!saved.restoresLastHiddenIcon(from: previous))
            for remaining in icons where remaining != icon {
                var desired = empty
                desired[keyPath: remaining] = true
                precondition(!desired.restoresLastHiddenIcon(from: previous))
            }
        }

        var previous = StatusBarConfig()
        previous.hideVPN = true
        var desired = StatusBarConfig()
        desired.carrierOn = true
        precondition(!desired.restoresLastHiddenIcon(from: previous))
        desired.carrier = "Primary"
        desired.gsmOn = true
        desired.gsmBars = 0
        previous = desired
        previous.hideVPN = true
        precondition(!desired.restoresLastHiddenIcon(from: previous))
        let data = StatusBarArchive.data(from: desired)!
        check(data, primary: "Primary", secondary: nil)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        let objects = plist["$objects"] as! [Any]
        let entries = objects.compactMap { $0 as? [String: Any] }
        precondition(!entries.contains { $0["vpnEntry"] != nil })
        precondition(entries.contains { $0["displayValue"] as? Int == 0 })
        precondition(entries.contains { $0["type"] as? Int == 10 })

        // Verify cellular network type encoding and clamping (0...15).
        for (raw, expected) in [(-1, 0), (0, 0), (5, 5), (10, 10), (15, 15), (99, 15)] {
            var cfg = StatusBarConfig()
            cfg.carrierOn = true
            cfg.carrier = "Facet"
            cfg.cellularType = raw
            let d = StatusBarArchive.data(from: cfg)!
            let p = try PropertyListSerialization.propertyList(from: d, format: nil) as! [String: Any]
            let objs = (p["$objects"] as! [Any]).compactMap { $0 as? [String: Any] }
            precondition(objs.contains { $0["type"] as? Int == expected && $0["displayValue"] != nil })
        }

        // Verify Bluetooth entry encodes exact STStatusBarDataBluetoothEntry subclass.
        var bt = StatusBarConfig()
        bt.hideBluetooth = true
        let btData = StatusBarArchive.data(from: bt)!
        let btPlist = try PropertyListSerialization.propertyList(from: btData, format: nil) as! [String: Any]
        let btObjs = (btPlist["$objects"] as! [Any]).compactMap { $0 as? [String: Any] }
        precondition(btObjs.contains { $0["$classname"] as? String == "STStatusBarDataBluetoothEntry" })
        precondition(btObjs.contains { $0["bluetoothEntry"] != nil })
        precondition(btObjs.contains { $0["state"] as? Int == 0 && $0["batteryEntry"] != nil && $0["enabled"] as? Bool == false })
    }

    private static func check(_ data: Data, primary: String?, secondary: String?) {
        guard let actual = StatusBarArchive.carrierNames(from: data) else {
            fatalError("Could not decode a valid status bar archive")
        }
        precondition(actual.primary == primary.map { String($0.prefix(64)) })
        precondition(actual.secondary == secondary.map { String($0.prefix(64)) })
    }
}
