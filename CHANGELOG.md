# Changelog

English | [简体中文](CHANGELOG_ZH-CN.md)

## [0.2.5] - 2026-12-16

### Improved

- **Auto-activate Sandbox Token**: Opening **About → Sandbox Token (blobswap)** now automatically activates and refreshes the transferable sandbox-extension token in the background once per session (without overwriting your clipboard or showing a popup), so you don't need to tap Activate every time you revisit the page.

## [0.2.4] - 2026-12-16

### Added

- **Built-in Activation Helper (Generate & Copy Sandbox Token)**: Facet can now grant and issue transferable read-write sandbox-extension tokens (`Containers/Data/Application`, `Media`, `Library`) directly from **About → Sandbox Token (blobswap)** and copy them to the clipboard, so other Bundle IDs (another Facet build or other hotd0g tools) can paste and run without an explicit App ID match.

### Improved

- Clearer XPC / Bundle ID mismatch error message guiding users to match the Bundle ID to the signing certificate's App ID or sign via SideStore / AltStore / LiveContainer / a wildcard certificate.
- Fixed `isUnsandboxed` detection so importing a `/private/var/mobile/Media` sandbox token can no longer falsely classify a sandboxed build as TrollStore unsandboxed.

## [0.2.3] - 2026-12-14

### Added

- **iPhone Duo & iPad adaptive display support**: supports full-screen resizing on unfolded inner displays and all orientations without triggering the unadapted compatibility prompt.
- **Expanded Camera switches** (automatically filtered by device model and iOS version):
  - Always-on top indicators: live physical lens aperture, manual focus position, and Dual Capture front PIP indicator.
  - Practical switches: single shot on self-timer (disables 10-photo burst), preserve all Camera settings, night starburst mitigation, C2PA provenance capture, orientation guide overlay, mute video recording audio, and alternate Camera UI layout.
  - Advanced overrides: Personal Photographer mode (iOS 27+), plus Smart Framing, Cinematic audio mixing, TrueVideo, and Ultra Wide/Telephoto Night mode on older models.
- **Four new System Tweaks groups** (all with in-place backups and one-tap restore):
  - **Display**: high refresh rate and Variable Refresh Rate (VRR) on external USB-C displays.
  - **Safari**: unlimited tabs (removes the 500-tab limit) and built-in automatic dark mode for web pages (iOS 27+).
  - **Clipboard**: disable Universal Clipboard while keeping Handoff, announce all silent background pastes, and play a sound on paste.
  - **Accessibility**: hide the Back Tap confirmation banner, enhanced percussion/vocals in Music Haptics, and AssistiveTouch bubble mode.

### Fixed

- Fixed Call Tones silencing failing on iOS 27 devices where `StopDisclosure.caf` is absent or replaced by a directory.
- Fixed preference backup permission errors when saving System Tweaks or Camera switches on some systems.
- Fixed "Dual front & rear video" resetting after a force restart.

## [0.2.2] - 2026-12-14

### Fixed

- Since 0.2.0, System Tweaks (and other modules) failed with "Could not obtain access: NSPOSIXErrorDomain 1" — the in-place backup folder is hidden, and FileProvider refuses to grant hidden items; the grant now falls back to the `Library` token, which covers it.

## [0.2.1] - 2026-12-14

### Fixed

- Severe lag / second-generation freeze in the AI Home Organizer — streaming updates are throttled to ~10fps, the plan preview layout is computed once and cached, the message list is lazy, and the miniature page cards skip redraw when unchanged.
- Connecting to a self-hosted / plain-HTTP (`http://…`) AI endpoint was blocked by App Transport Security — added an ATS exception to allow non-HTTPS endpoints.

## [0.2.0] - 2026-12-14

### Added

- **AI Home Organizer**: reads and writes the Home Screen layout directly via `hotd0g` — no pairing, no computer, no VPN tunnel — and applies via a NeoSpring refresh.
  - Conversational organizing over any OpenAI-compatible endpoint (SSE streaming; works with DeepSeek / OpenAI / OpenRouter / Gemini, etc.) with a customizable style prompt; live reasoning display with a "Thinking Ns / Thought for Ns" timer, collapsed by default and expandable to the full chain.
  - Composer uses native iOS 26 Liquid Glass (interactive), expands to a large editor on focus, switches models from a picker, attaches reference images (vision models), and the send button becomes a stop button while generating.
  - Preview before applying: the chat renders a miniature of the resulting layout plus each folder's contents; nothing is written until you confirm.
  - When a request can't be met or has several approaches, the AI asks back and offers tappable options (or type your own).
  - Compact the layout to a target page count: folders, loose apps, and widgets are repacked across the grid, so the page count follows the content.
  - API-free local actions: sort by name (A–Z / Z–A), dissolve folders on selected pages, multiple layout snapshots with one-tap restore.
  - Before writing, it verifies app and widget conservation and a valid layout structure, backs up in place, and keeps the Dock untouched; any failed check aborts without writing.
- **In-place backups**: Wallet card face, custom icons, badges, status bar, system tweaks, and call tones now store backups in their system directories, so they're still recognized and restorable after reinstalling Facet.

### Changed

- Home tools are sorted by rendered title width, shortest to longest.

### Fixed

- On devices without iCloud Drive enabled, `hotd0g` couldn't obtain its carrier and failed — it now falls back to the app's own container, so everything works without iCloud Drive.
- Custom Icons: removing a WebClip on restore failed ("no access") — deletion now goes through `hotd0g` instead of the unprivileged file API.

## [0.1.10] - 2026-12-13

### Added

- **Sandbox Token (`YangJiiii/blobswap` compatibility)**: added **About → Sandbox Token (blobswap)** to import and consume sandbox-extension tokens from the `hotd0g` activation helper, allowing Facet to run with any custom Bundle ID alongside other `hotd0g` tools on a single explicit-App-ID certificate.

## [0.1.9] - 2026-12-13

### Added

- **Control Center Widgets**: added iOS 18+ Control Center buttons (**Clear Badges & Respring**, **Clear All App Badges**, and **Refresh SpringBoard**).
- **Shortcuts (App Intents)**: added **Clear Badges & Respring**, **Clear All App Badges**, **Clear App Badge** (pick any single app), and **Refresh SpringBoard** actions.
- **System Tweaks**: moved **Show seconds in system time (`HH:mm:ss`)** into its own **Date & Time** section and clarified it does not affect the status bar.

## [0.1.8] - 2026-12-13

### Added

- **App Badges**: customize Home Screen red notification badges (any number or text) or clear all badges at once.
- **System Tweaks**: renamed from SpringBoard Tweaks and added **Show seconds in system time (`HH:mm:ss`)** with force-restart guidance.
- **Camera**: added a dedicated Camera tool with verified native switches (Live histogram, Telephoto zoom PIP, Viewfinder pro indicators / shutter speed / white balance, Dual front & rear video).

## [0.1.7] - 2026-12-12

### Added

- **Status Bar (iOS 27+)**: added cellular **Network type** selector (`5G`, `5GA`, `5G+`, `5G UW`, `5G UC`, `5GE`, `4G`, `LTE`, `LTE-A`, `LTE+`, `3G`, `EDGE`, `GPRS`, `1x`, `Satellite`, `None`), defaulting to `5G` so the 5G/4G indicator no longer disappears when overriding the carrier name.
- **Status Bar (iOS 27+)**: added **Hide Bluetooth** toggle (`STStatusBarDataBluetoothEntry`).

## [0.1.6] - 2026-12-12

### Fixed

- **Status Bar Restore**: always remove `StatusBarOverrides.archive` and `statusBarOverrides` directly (with read-back verification) instead of writing back a potentially stale backup from a previous install/re-sign, and keep the restore button always visible.
- **Disclaimer**: strengthened the first-run risk warning to explicitly call out device backup, Recovery Mode / bootloop risk, and user responsibility.

## [0.1.5] - 2026-12-12

### Fixed

- **Status Bar (iOS 27+)**: encode `locationEntry`, `quietModeEntry`, and `ringerSilenceEntry` with their exact `SystemStatus` subclasses (`STStatusBarDataLocationEntry`, `STStatusBarDataQuietModeEntry`, `STStatusBarDataBoolEntry`) instead of base `STStatusBarDataEntry`, preventing SpringBoard crash-loops when hiding those icons.
- **Backup & Restore**: validate backups before restore, preserve original preference values (#3), and restore the original status bar archive when turning off the last hidden icon (#4).

## [0.1.4] - 2026-12-12

### Added

- **Status Bar**: hide VPN, Location, Rotation Lock, Alarm, Silent Bell, and Focus icons on iOS 27+.

## [0.1.3] - 2026-12-12

### Fixed

- **Status Bar**: decode binary `StatusBarOverrides.archive` carrier names in diagnostics and allow reapplying saved carrier overrides after upgrading (#2).
- **Wallet Card Face**: keep the crop centered on the same point when resizing the preview window and constrain the busy overlay width (#1).

## [0.1.2] - 2026-12-12

### Fixed

- **Status Bar (iOS 27+)**: fix `StatusBarOverrides.archive` integer field encoding (`displayRawValue`, `saverModeActive`, `prominentlyShowsDetailString`) so carrier name, battery, and Wi-Fi overrides unarchive cleanly on iOS 27.

## [0.1.1] - 2026-12-12

### Added

- **Custom App Icons**: replace Home Screen app icons with square drag & pinch-to-zoom crop, automatic in-place hiding of original icons, and single or full layout restore.

## [0.1.0] - 2026-12-12

Initial public release of **Facet**.

### Added

- **Wallet Card Face**: list `.pkpass` artwork, card detail page with backup history and one-tap original restore, and interactive drag/pinch-to-zoom crop (`1536×969`) with automatic cache invalidation.
- **Status Bar**: override carrier name (dual-SIM), cellular bars, clock text, battery percentage, and Wi-Fi bars via `StatusBarOverrides.archive` (iOS 27+) or `statusBarOverrides` (iOS 16–26), with iOS 27 restore-reboot protection.
- **SpringBoard / Global Preferences**: `.GlobalPreferences.plist` toggles (build version in status bar, freeze Clock second hand, Metal HUD, accessory developer mode) with NeoSpring refresh.
- **Call Recording Tones**: silent replacement for call recording disclosure tones with automatic backup and restore.
- **NeoSpring**: built-in WebKit-based SpringBoard refresh.
- **Localization**: English, Simplified Chinese, and Traditional Chinese.
- **Diagnostics**: built-in log viewer and signing/channel diagnostics.
