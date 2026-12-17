// SPDX-License-Identifier: GPL-3.0-only
//
//  SpringBoard.swift
//  Catalog of SpringBoard / global-domain preference switches and the model
//  that reads, toggles and applies them.
//
//  Key names and target domains are taken from leminlimez/Nugget's tweak_loader
//  (GPL-3.0). Nugget delivers them through the Managed Preferences domain via a
//  backup restore; Facet writes the matching user-domain preference file through
//  hotd0g instead. These are private keys: a project using one does not mean it
//  is honored on every iOS version or device.
//

import Foundation
import SwiftUI

/// One boolean preference switch. "On" means the key is present and true; "off"
/// means the key is removed.
struct SBTweak: Identifiable {
    let key: String
    let domain: PlistDomain
    let group: String
    let titleKey: String
    let detailKey: String
    /// Bound with BSDefaultDomainOptionInternalOnly (0x4) in iOS 27 SpringBoardFoundation;
    /// ignored on customer builds unless internal UI is enabled.
    var internalOnly: Bool = false
    /// Optional non-boolean value to write when toggled on (nil writes `true`).
    var onValue: Any? = nil
    /// Companion boolean keys in the same domain toggled alongside `key`.
    var companionKeys: [String] = []
    /// Minimum iOS major version required to show this tweak.
    var minOSMajor: Int? = nil
    /// Hide on newer iPhone hardware majors that already ship this feature natively
    /// (e.g. `16` shows on iPhone16,* and older, hides on iPhone17,* / 16 series and newer).
    var maxIPhoneMajor: Int? = nil

    var id: String { key }
}

private enum DeviceFilter {
    static let osMajor: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion

    /// Parses `iPhone18,2` -> `18`; returns `nil` on non-iPhone devices.
    static let iPhoneMajor: Int? = {
        var sys = utsname()
        uname(&sys)
        let id = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        guard id.hasPrefix("iPhone") else { return nil }
        let rest = id.dropFirst("iPhone".count)
        let digits = rest.prefix { $0.isNumber }
        return Int(digits)
    }()

    static func matches(_ tweak: SBTweak) -> Bool {
        if let minOS = tweak.minOSMajor, osMajor < minOS { return false }
        if let maxHW = tweak.maxIPhoneMajor, let hw = iPhoneMajor, hw > maxHW { return false }
        return true
    }
}

enum SBCatalog {
    static let groups: [String] = [
        "Dynamic Island", "Lock Screen", "Power", "Date & Time", "Status Bar",
        "Display", "Safari", "Clipboard", "Accessibility",
        "Camera", "Camera Features",
        "Developer",
    ]

    static let tweaks: [SBTweak] = [
        // Dynamic Island
        SBTweak(key: "SBAlwaysShowSystemApertureInSnapshots", domain: .springboard, group: "Dynamic Island",
                titleKey: "Show Dynamic Island in screenshots",
                detailKey: "On a device with a Dynamic Island, screenshots keep showing it even with no Live Activity.",
                internalOnly: true),
        SBTweak(key: "SBSuppressDynamicIslandCompletely", domain: .springboard, group: "Dynamic Island",
                titleKey: "Hide the Dynamic Island UI",
                detailKey: "Suppresses the software Dynamic Island while using the device. The physical cutout stays.",
                internalOnly: true),
        // Lock Screen
        SBTweak(key: "SBShowAuthenticationEngineeringUI", domain: .springboard, group: "Lock Screen",
                titleKey: "Show authentication debug lines",
                detailKey: "Draws the red/green engineering indicators during Lock Screen authentication.",
                internalOnly: true),
        SBTweak(key: "SBNeverBreadcrumb", domain: .springboard, group: "Lock Screen",
                titleKey: "Hide the back-to-app breadcrumb",
                detailKey: "Removes the top-left “back to …” chip after following a link into another app."),
        SBTweak(key: "SBShowSupervisionTextOnLockScreen", domain: .springboard, group: "Lock Screen",
                titleKey: "Show supervision text on Lock Screen",
                detailKey: "Shows the device-supervision line on the Lock Screen."),
        SBTweak(key: "SBDontLockAfterCrash", domain: .springboard, group: "Lock Screen",
                titleKey: "Don’t lock after a crash",
                detailKey: "Keeps the device unlocked after a SpringBoard crash instead of returning to the Lock Screen."),
        // Power
        SBTweak(key: "SBHideACPower", domain: .springboard, group: "Power",
                titleKey: "Hide the charging banner",
                detailKey: "Hides the on-screen charging notice. Charging itself is unchanged."),
        SBTweak(key: "SBDontDimOrLockOnAC", domain: .springboard, group: "Power",
                titleKey: "Stay awake while charging",
                detailKey: "Keeps the screen from auto-dimming and locking while connected to power."),
        SBTweak(key: "SBHideLowPowerAlerts", domain: .springboard, group: "Power",
                titleKey: "Hide low power alerts",
                detailKey: "Hides the low-battery prompts. It does not turn on Low Power Mode."),
        // Date & Time
        SBTweak(key: "AppleICUTimeFormatStrings", domain: .globalPreferences, group: "Date & Time",
                titleKey: "Show seconds in system time (HH:mm:ss)",
                detailKey: "Sets AppleICUTimeFormatStrings so system time displays seconds. Force-restart after applying.",
                onValue: ["1": "HH:mm:ss", "2": "HH:mm:ss"]),
        // Status Bar
        SBTweak(key: "UIStatusBarShowBuildVersion", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Show build number in the status bar",
                detailKey: "Replaces the status-bar clock area with the system build number."),
        SBTweak(key: "SBDisableClockIconSecondsHand", domain: .globalPreferences, group: "Status Bar",
                titleKey: "Freeze the Clock icon second hand",
                detailKey: "Stops the live second hand on the Clock app icon."),
        // Display (verified non-internal QuartzCore preference)
        SBTweak(key: "CAEnableExternalHighRefreshRateAndVRR", domain: .coreAnimation, group: "Display",
                titleKey: "External display high refresh rate & VRR",
                detailKey: "Unlocks high refresh rate and Variable Refresh Rate (VRR) on external USB-C displays."),
        // Safari (verified non-internal MobileSafari / SafariShared preferences)
        SBTweak(key: "DebugUnlimitedTabsEnabled", domain: .safari, group: "Safari",
                titleKey: "Unlimited Safari tabs",
                detailKey: "Removes Safari’s 500-tab limit."),
        SBTweak(key: "WBSAutoDarkModeEnabled", domain: .safari, group: "Safari",
                titleKey: "Safari automatic dark mode for web pages",
                detailKey: "Enables Safari’s built-in automatic dark appearance for light websites (iOS 27+).",
                minOSMajor: 27),
        // Clipboard (verified non-internal pasted preferences)
        SBTweak(key: "UseContinuity", domain: .pasteboard, group: "Clipboard",
                titleKey: "Disable Universal Clipboard only",
                detailKey: "Stops cross-device clipboard sync while keeping Handoff enabled.",
                onValue: false),
        SBTweak(key: "AnnounceAllPastes", domain: .pasteboard, group: "Clipboard",
                titleKey: "Announce all silent pastes",
                detailKey: "Forces the top paste banner even for silently allowed background reads."),
        SBTweak(key: "PlaySoundOnPaste", domain: .pasteboard, group: "Clipboard",
                titleKey: "Play sound on paste",
                detailKey: "Plays a system alert sound whenever an app reads or pastes from the clipboard."),
        // Accessibility & Haptics (verified non-internal AccessibilityUtilities preferences)
        SBTweak(key: "AXSBackTapConfirmationBannerEnabled", domain: .accessibility, group: "Accessibility",
                titleKey: "Hide Back Tap confirmation banner",
                detailKey: "Suppresses the top notification banner when triggering Back Tap.",
                onValue: false),
        SBTweak(key: "AXSHapticMusicEnhancedPercussion", domain: .accessibility, group: "Accessibility",
                titleKey: "Music Haptics enhanced percussion",
                detailKey: "Boosts drum and percussion tactile feedback in Music Haptics."),
        SBTweak(key: "AXSHapticMusicEnhancedVocals", domain: .accessibility, group: "Accessibility",
                titleKey: "Music Haptics enhanced vocals",
                detailKey: "Boosts vocal tactile feedback in Music Haptics."),
        SBTweak(key: "AXSAssistiveTouchBubbleModeEnabled", domain: .accessibility, group: "Accessibility",
                titleKey: "AssistiveTouch bubble mode",
                detailKey: "Enables the floating bubble interaction style for AssistiveTouch."),
        // Camera (verified retail-off preferences in com.apple.camera.plist)
        SBTweak(key: "CAMUserPreferenceEnableHistogram", domain: .camera, group: "Camera",
                titleKey: "Live histogram",
                detailKey: "Shows a real-time luminance/color histogram in the Camera viewfinder.",
                companionKeys: ["CAMFeatureDevelopmentEnableHistogram"]),
        SBTweak(key: "CAMUserPreferenceEnableZoomPIP", domain: .camera, group: "Camera",
                titleKey: "Telephoto zoom PIP",
                detailKey: "Shows a corner framing preview window when zoomed in."),
        SBTweak(key: "CAMUserPreferenceEnableCaptureIndicators", domain: .camera, group: "Camera",
                titleKey: "Viewfinder pro indicators",
                detailKey: "Enables top-bar capture indicators in the Camera viewfinder.",
                companionKeys: ["CAMFeatureDevelopmentCaptureIndicatorsSupported"]),
        SBTweak(key: "CAMUserPreferenceAlwaysShowExposureDurationIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show shutter speed",
                detailKey: "Keeps the live exposure duration visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceAlwaysShowWhiteBalanceIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show white balance",
                detailKey: "Keeps the live white balance visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceAlwaysShowLensApertureIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show lens aperture",
                detailKey: "Keeps the live physical aperture readout visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceAlwaysShowLensPositionIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show focus distance",
                detailKey: "Keeps the live manual focus position indicator visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceAlwaysShowFrontPIPIndicator", domain: .camera, group: "Camera",
                titleKey: "Always show Dual Capture PIP indicator",
                detailKey: "Keeps the front camera PIP status indicator visible in the viewfinder."),
        SBTweak(key: "CAMUserPreferenceDisableBurstFromTimer", domain: .camera, group: "Camera",
                titleKey: "Single shot on timer (no 10-burst)",
                detailKey: "Takes a single photo instead of a 10-photo burst when using the self-timer."),
        SBTweak(key: "CAMUserPreferencePreserveAllSettings", domain: .camera, group: "Camera",
                titleKey: "Preserve all Camera settings",
                detailKey: "Remembers all Camera modes, controls, and parameters across launches."),
        SBTweak(key: "CAMUserPreferenceStarburstMitigation", domain: .camera, group: "Camera",
                titleKey: "Night starburst mitigation",
                detailKey: "Reduces bright point-light starburst glare in night photos."),
        SBTweak(key: "CAMUserPreferenceProvenanceCaptureEnabled", domain: .camera, group: "Camera",
                titleKey: "C2PA provenance capture",
                detailKey: "Embeds tamper-evident C2PA authenticity metadata into captured photos."),
        SBTweak(key: "CAMUserPreferenceSolCamShowOrientationOverlay", domain: .camera, group: "Camera",
                titleKey: "Orientation guide overlay",
                detailKey: "Shows the Camera orientation overlay guide."),
        SBTweak(key: "CAMFeatureDevelopmentDisableAudio", domain: .camera, group: "Camera",
                titleKey: "Mute video recording audio",
                detailKey: "Disables audio capture when recording video in Camera."),
        SBTweak(key: "CAMFeatureDevelopmentUsePhoneAltLayout", domain: .camera, group: "Camera",
                titleKey: "Alternate Camera UI layout",
                detailKey: "Uses the alternate iPhone layout in Camera."),
        SBTweak(key: "CAMFeatureDevelopmentFrontRearSimultaneousVideo", domain: .camera, group: "Camera",
                titleKey: "Dual front & rear video",
                detailKey: "Enables simultaneous front and rear video recording in Camera.",
                companionKeys: [
                    "CAMUserPreferenceEnableFrontRearSimultaneousVideo",
                    "CAMUserPreferencePreserveFrontRearSimultaneousVideoEnabled",
                ]),

        // Camera Features (auto-hidden on devices/OS versions that already ship or lack them)
        SBTweak(key: "CAMFeatureDevelopmentAllowSuperWideTeleNightMode", domain: .camera, group: "Camera Features",
                titleKey: "Ultra Wide & Telephoto Night mode",
                detailKey: "Enables Night mode on Ultra Wide and Telephoto lenses on older models.",
                maxIPhoneMajor: 12),
        SBTweak(key: "CAMFeatureDevelopmentAllowCinematicAudio", domain: .camera, group: "Camera Features",
                titleKey: "Cinematic audio mixing",
                detailKey: "Enables Cinematic audio capture capability on older models.",
                maxIPhoneMajor: 16),
        SBTweak(key: "CAMFeatureDevelopmentAllowTrueVideo", domain: .camera, group: "Camera Features",
                titleKey: "TrueVideo",
                detailKey: "Enables TrueVideo capture capability on older models.",
                maxIPhoneMajor: 16),
        SBTweak(key: "CAMFeatureDevelopmentAllowSmartFraming", domain: .camera, group: "Camera Features",
                titleKey: "Smart Framing",
                detailKey: "Enables Center Stage / Smart Framing capability on older models.",
                minOSMajor: 26,
                maxIPhoneMajor: 17),
        SBTweak(key: "CAMFeatureDevelopmentAllowAutoSmartFraming", domain: .camera, group: "Camera Features",
                titleKey: "Auto Smart Framing",
                detailKey: "Enables automatic Smart Framing adjustment on older models.",
                minOSMajor: 26,
                maxIPhoneMajor: 17),
        SBTweak(key: "CAMFeatureDevelopmentPersonalPhotographerSupported", domain: .camera, group: "Camera Features",
                titleKey: "Personal Photographer mode",
                detailKey: "Enables the iOS 27 Personal Photographer guided capture mode.",
                onValue: 1,
                companionKeys: [
                    "CAMFeatureDevelopmentPersonalPhotographerInVideoModeSupported",
                    "CAMFeatureDevelopmentAlwaysShowPersonalPhotographerCaptureButton",
                ],
                minOSMajor: 27),
        // Developer
        SBTweak(key: "MetalForceHudEnabled", domain: .globalPreferences, group: "Developer",
                titleKey: "Metal performance HUD",
                detailKey: "Forces the Metal performance overlay on apps that render with Metal."),
        SBTweak(key: "AccessoryDeveloperEnabled", domain: .globalPreferences, group: "Developer",
                titleKey: "Accessory developer mode",
                detailKey: "Enables the accessory developer options."),
    ]

    /// On iOS 27+, `/private/var/mobile/Library/Preferences/com.apple.springboard.plist`
    /// is unwritable from a sandboxed app and SpringBoard does not pick up its keys
    /// from `.GlobalPreferences.plist`. Show only `.GlobalPreferences` tweaks on iOS 27+.
    static var springboardDomainWritable: Bool {
        !ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    static var availableTweaks: [SBTweak] {
        let base = springboardDomainWritable ? tweaks : tweaks.filter { $0.domain != .springboard }
        return base.filter { DeviceFilter.matches($0) }
    }

    static var availableGroups: [String] {
        let active = Set(availableTweaks.map(\.group))
        return groups.filter { active.contains($0) }
    }

    static func availableTweaks(for domains: Set<PlistDomain>) -> [SBTweak] {
        availableTweaks.filter { domains.contains($0.domain) }
    }

    static func availableGroups(for domains: Set<PlistDomain>) -> [String] {
        let active = Set(availableTweaks(for: domains).map(\.group))
        return groups.filter { active.contains($0) }
    }

    static func tweaks(in group: String, domains: Set<PlistDomain>) -> [SBTweak] {
        availableTweaks(for: domains).filter { $0.group == group }
    }

    static func tweaks(in group: String) -> [SBTweak] {
        availableTweaks.filter { $0.group == group }
    }

    static func tweaks(for domain: PlistDomain) -> [SBTweak] {
        availableTweaks.filter { $0.domain == domain }
    }
}

@MainActor
final class SpringBoardModel: ObservableObject {
    /// Desired on/off state per key, seeded from disk.
    @Published var state: [String: Bool] = [:]
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var loaded = false
    @Published var diagnostics = ""
    /// Set when an apply succeeded, so the view can offer a NeoSpring respring.
    @Published var suggestRespring = false

    private var baseline: [String: Bool] = [:]

    var accessMethod: String { PlistStore.shared.accessMethod }
    var hasBackup: Bool { PlistDomain.allCases.contains { PlistStore.shared.hasBackup($0) } }

    func hasBackup(for domains: Set<PlistDomain>) -> Bool {
        domains.contains { PlistStore.shared.hasBackup($0) }
    }

    func backupDate(for domains: Set<PlistDomain>) -> Date? {
        domains.compactMap { PlistStore.shared.backupDate($0) }.max()
    }

    var dirty: Bool { state != baseline }

    func isDirty(for domains: Set<PlistDomain>) -> Bool {
        SBCatalog.availableTweaks(for: domains).contains { state[$0.key] != baseline[$0.key] }
    }

    func load() async {
        guard !loaded else { return }
        let store = PlistStore.shared
        let activeDomains = Array(Set(SBCatalog.availableTweaks.map(\.domain)))
        let snapshot: [String: Bool] = await Task.detached {
            var result: [String: Bool] = [:]
            for domain in activeDomains {
                let dict = store.dictionary(for: domain)
                for tweak in SBCatalog.tweaks(for: domain) {
                    if let expectedBool = tweak.onValue as? Bool {
                        result[tweak.key] = (dict[tweak.key] as? Bool) == expectedBool
                    } else if tweak.onValue is Int {
                        result[tweak.key] = ((dict[tweak.key] as? Int) ?? 0) != 0
                    } else if tweak.onValue != nil {
                        result[tweak.key] = dict[tweak.key] != nil
                    } else {
                        result[tweak.key] = (dict[tweak.key] as? Bool) ?? false
                    }
                }
            }
            return result
        }.value
        state = snapshot
        baseline = snapshot
        loaded = true
        FacetLog.shared.append("[springboard] loaded \(snapshot.count) toggles from system plists")
    }

    func apply(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Applying changes…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let desired = state
        let base = baseline
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) }

        let result: Result<Bool, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var usedFallback = false
                for domain in targetDomains {
                    var changes: [String: Any?] = [:]
                    for tweak in SBCatalog.tweaks(for: domain) where desired[tweak.key] != base[tweak.key] {
                        // updateValue keeps an explicit nil in the dictionary; a
                        // plain subscript assignment of nil would drop the key.
                        if desired[tweak.key] == true {
                            changes.updateValue(tweak.onValue ?? true, forKey: tweak.key)
                            for extra in tweak.companionKeys {
                                changes.updateValue(true, forKey: extra)
                            }
                        } else {
                            changes.updateValue(Optional<Any>.none, forKey: tweak.key)
                            for extra in tweak.companionKeys {
                                changes.updateValue(Optional<Any>.none, forKey: extra)
                            }
                        }
                    }
                    if !changes.isEmpty {
                        if try store.write(domain, changes: changes, log: { collector.add($0) }) {
                            usedFallback = true
                        }
                    }
                }
                return .success(usedFallback)
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value

        busy = false
        log = collector.snapshot
        switch result {
        case .success(let requiresReboot):
            for tweak in SBCatalog.availableTweaks(for: domains) {
                baseline[tweak.key] = desired[tweak.key]
            }
            suggestRespring = !requiresReboot
            if requiresReboot {
                alertMessage = L("Changes written directly to disk. Reboot your device immediately without respringing — cfprefsd ignores disk writes on respring and may overwrite them.")
            } else {
                alertMessage = L("Changes written. Refresh SpringBoard to apply them.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal(domains: Set<PlistDomain> = Set(PlistDomain.allCases)) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Restoring…")
        log = []
        let collector = LineCollector(tag: "springboard")
        let store = PlistStore.shared
        let targetDomains = PlistDomain.allCases.filter { domains.contains($0) && store.hasBackup($0) }
        let result: Result<Bool, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var usedFallback = false
                for domain in targetDomains {
                    if try store.restore(domain, log: { collector.add($0) }) {
                        usedFallback = true
                    }
                }
                return .success(usedFallback)
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let requiresReboot):
            loaded = false
            await load()
            suggestRespring = !requiresReboot
            if requiresReboot {
                alertMessage = L("Original preferences restored on disk. Reboot your device immediately without respringing so cfprefsd loads the restored file.")
            } else {
                alertMessage = L("Original preferences restored. Refresh SpringBoard to apply.")
            }
        case .failure(let error):
            suggestRespring = false
            alertMessage = L("Failed: ") + error.localizedDescription
        }
    }

    func runDiagnostics() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Running diagnostics…")
        let text = await Task.detached { PlistStore.shared.diagnostics() }.value
        diagnostics = text
        busy = false
    }
}
