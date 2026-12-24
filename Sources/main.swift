import AppKit
import GameController
import CoreHaptics
import UserNotifications
import IOKit
import IOKit.hid
import SwiftUI
import CoreBluetooth

let kThreshold = 20                     // alert when battery is strictly below 20%
let kRearmLevel = 25                    // hysteresis: re-arm only after recovering to >= 25% (or charging)
let kCooldown: TimeInterval = 30 * 60   // never re-alert the same controller within 30 min
let kHUDSeconds: TimeInterval = 6
let kPollInterval: TimeInterval = 15
let kAgentLabel = "io.github.jackliu27.GamepadBatteryBar"

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    print("[\(f.string(from: Date()))] \(s)")
    fflush(stdout)
}

// MARK: - Controller Shell Color Tags
struct ControllerColorTag: Identifiable, Equatable {
    let id: String
    let name: String
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
    let needsBorderInLight: Bool
    let needsBorderInDark: Bool

    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0) }
    var swiftUIColor: Color { Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: 1.0) }
    var gcColor: GCColor { GCColor(red: Float(r), green: Float(g), blue: Float(b)) }

    static let presets: [ControllerColorTag] = [
        ControllerColorTag(id: "white",          name: "White",           r: 0.96, g: 0.96, b: 0.97, needsBorderInLight: true,  needsBorderInDark: false),
        ControllerColorTag(id: "midnight_black", name: "Midnight Black",  r: 0.14, g: 0.15, b: 0.18, needsBorderInLight: false, needsBorderInDark: true),
        ControllerColorTag(id: "cosmic_red",     name: "Cosmic Red",      r: 0.80, g: 0.12, b: 0.31, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "volcanic_red",   name: "Volcanic Red",    r: 0.78, g: 0.16, b: 0.18, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "starlight_blue", name: "Starlight Blue",  r: 0.22, g: 0.64, b: 0.91, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "cobalt_blue",    name: "Cobalt Blue",     r: 0.12, g: 0.33, b: 0.86, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "galactic_purple",name: "Galactic Purple", r: 0.50, g: 0.27, b: 0.88, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "nova_pink",      name: "Nova Pink",       r: 0.92, g: 0.30, b: 0.60, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "chroma_teal",    name: "Chroma Teal",     r: 0.08, g: 0.72, b: 0.65, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "xbox_green",     name: "Velocity Green",  r: 0.18, g: 0.72, b: 0.24, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "electric_volt",  name: "Electric Volt",   r: 0.85, g: 0.86, b: 0.13, needsBorderInLight: true,  needsBorderInDark: false),
        ControllerColorTag(id: "sunset_orange",  name: "Sunset Orange",   r: 0.96, g: 0.48, b: 0.12, needsBorderInLight: false, needsBorderInDark: false),
        ControllerColorTag(id: "sterling_silver",name: "Sterling Silver", r: 0.62, g: 0.65, b: 0.70, needsBorderInLight: false, needsBorderInDark: false),
    ]

    static let autoOrder: [String] = [
        "starlight_blue", "cosmic_red", "xbox_green", "sunset_orange", "galactic_purple", "chroma_teal", "nova_pink", "electric_volt"
    ]

    static func byID(_ id: String?) -> ControllerColorTag? {
        guard let id else { return nil }
        return presets.first { $0.id == id }
    }

    static func autoTag(for index: Int) -> ControllerColorTag {
        let id = autoOrder[abs(index) % autoOrder.count]
        return byID(id) ?? presets[0]
    }
}

// MARK: - Persistent Per-Controller Profile Store (keyed by hardware MAC / persistent ID)
struct ControllerProfile: Codable, Equatable {
    var nickname: String?
    var colorID: String?
}

final class ControllerStore {
    static let shared = ControllerStore()
    private let defaultsKey = "controllerProfiles_v1"
    private(set) var profiles: [String: ControllerProfile] = [:]

    private init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([String: ControllerProfile].self, from: data) else {
            return
        }
        profiles = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func profile(for deviceID: String) -> ControllerProfile {
        profiles[deviceID] ?? ControllerProfile()
    }

    func setNickname(_ nickname: String?, for deviceID: String) {
        let trimmed = nickname?.trimmingCharacters(in: .whitespacesAndNewlines)
        var p = profile(for: deviceID)
        p.nickname = (trimmed?.isEmpty == false) ? trimmed : nil
        store(p, for: deviceID)
    }

    func setColorID(_ colorID: String?, for deviceID: String) {
        var p = profile(for: deviceID)
        p.colorID = colorID
        store(p, for: deviceID)
    }

    private func store(_ p: ControllerProfile, for deviceID: String) {
        if p.nickname == nil && p.colorID == nil {
            profiles.removeValue(forKey: deviceID)
        } else {
            profiles[deviceID] = p
        }
        save()
    }
}

// MARK: - Read-only HID metadata lookup (Bluetooth MAC / Serial / Transport)
struct HIDDeviceMeta {
    let product: String
    let serial: String      // normalized MAC (AA:BB:CC:DD:EE:FF) or serial string
    let transport: String   // "Bluetooth", "USB", etc.
    let vendorID: Int
    let productID: Int
}

final class HIDMetadataReader {
    static let shared = HIDMetadataReader()
    private var mgr: IOHIDManager?

    func start() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_GamePad],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Joystick],
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_MultiAxisController]
        ]
        IOHIDManagerSetDeviceMatchingMultiple(m, matches as CFArray)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        if r != kIOReturnSuccess { log("HIDMetadataReader open failed: \(r)") }
        mgr = m
    }

    func currentDevices() -> [HIDDeviceMeta] {
        guard let m = mgr, let set = IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice> else { return [] }
        return set.map { d in
            let prod = (IOHIDDeviceGetProperty(d, kIOHIDProductKey as CFString) as? String) ?? ""
            let rawSerial = (IOHIDDeviceGetProperty(d, kIOHIDSerialNumberKey as CFString) as? String) ?? ""
            let transport = (IOHIDDeviceGetProperty(d, kIOHIDTransportKey as CFString) as? String) ?? ""
            let vid = (IOHIDDeviceGetProperty(d, kIOHIDVendorIDKey as CFString) as? Int) ?? 0
            let pid = (IOHIDDeviceGetProperty(d, kIOHIDProductIDKey as CFString) as? Int) ?? 0
            return HIDDeviceMeta(
                product: prod,
                serial: Self.normalizeIdentifier(rawSerial),
                transport: transport,
                vendorID: vid,
                productID: pid
            )
        }
    }

    // Extract a canonical uppercase colon-separated MAC (e.g. "7C:A8:5D:54:49:9E") if present.
    static func extractMAC(from raw: String) -> String? {
        let pattern = #"([0-9A-Fa-f]{2}[:\-]){5}[0-9A-Fa-f]{2}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let range = Range(match.range, in: raw) else {
            return nil
        }
        return String(raw[range]).replacingOccurrences(of: "-", with: ":").uppercased()
    }

    static func normalizeIdentifier(_ raw: String) -> String {
        if let mac = extractMAC(from: raw) { return mac }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func shortSuffix(for deviceID: String) -> String? {
        if let mac = extractMAC(from: deviceID) {
            let parts = mac.split(separator: ":")
            if parts.count == 6 { return "\(parts[4]):\(parts[5])" }
        }
        let cleaned = deviceID.filter { $0.isLetter || $0.isNumber }
        if cleaned.count >= 4 { return String(cleaned.suffix(4)).uppercased() }
        return nil
    }
}

// MARK: - Controller Hardware Identity & Identification (Rumble + Lightbar Flash)
enum ControllerIdentifier {
    static func persistentID(for c: GCController, fallbackKey: String) -> String {
        let keys = ["identifier", "persistentIdentifier", "physicalDeviceUniqueID"]
        for k in keys {
            if c.responds(to: Selector((k))), let raw = c.value(forKey: k) as? String, !raw.isEmpty {
                if let mac = HIDMetadataReader.extractMAC(from: raw) { return mac }
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return fallbackKey
    }
}

final class ControllerLocator {
    static let shared = ControllerLocator()
    private var activeEngines: [String: CHHapticEngine] = [:]

    func identify(controller: GCController, deviceID: String, tagColor: ControllerColorTag?, completion: @escaping () -> Void) {
        log("Identify triggered for \(controller.vendorName ?? controller.productCategory) [\(deviceID)]")
        let group = DispatchGroup()

        // 1. Double-pulse haptic vibration via CoreHaptics (works on PS5, PS4, Xbox, Switch)
        if let haptics = controller.haptics, let engine = haptics.createEngine(withLocality: .default) {
            group.enter()
            do {
                try engine.start()
                let pulse1 = CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.92),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.50)
                    ],
                    relativeTime: 0.0,
                    duration: 0.18
                )
                let pulse2 = CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.92),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.50)
                    ],
                    relativeTime: 0.34,
                    duration: 0.22
                )
                let pattern = try CHHapticPattern(events: [pulse1, pulse2], parameters: [])
                let player = try engine.makePlayer(with: pattern)
                activeEngines[deviceID] = engine
                try player.start(atTime: CHHapticTimeImmediate)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
                    engine.stop(completionHandler: nil)
                    self?.activeEngines.removeValue(forKey: deviceID)
                    group.leave()
                }
            } catch {
                log("Identify haptics error: \(error.localizedDescription)")
                group.leave()
            }
        }

        // 2. Lightbar flash on DualSense / DualShock (restores original color afterward)
        if let light = controller.light {
            group.enter()
            let original = light.color
            let flashColor = tagColor?.gcColor ?? GCColor(red: 0.20, green: 0.85, blue: 1.0)
            let dimColor = GCColor(red: 0.02, green: 0.02, blue: 0.02)
            let steps: [(TimeInterval, GCColor)] = [
                (0.00, flashColor),
                (0.16, dimColor),
                (0.30, flashColor),
                (0.46, dimColor),
                (0.60, flashColor),
                (0.82, original)
            ]
            for (delay, color) in steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    light.color = color
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.88) {
                group.leave()
            }
        }

        group.notify(queue: .main) {
            completion()
        }
    }
}

struct PadInfo: Identifiable {
    let key: String              // unique within current snapshot
    let deviceID: String         // persistent hardware ID (BT MAC / persistentIdentifier / fallback)
    let name: String             // raw vendorName / productCategory
    var nickname: String? = nil  // user-assigned custom name
    var customColorID: String? = nil
    var resolvedColor: ControllerColorTag
    var slotIndex: Int = 1       // 1-based index among same-model controllers
    var sameModelCount: Int = 1  // total connected controllers of this same model
    var playerIndex: Int? = nil  // 1..4 if GCController.playerIndex is set
    var shortID: String? = nil   // e.g. "49:9E"
    var transport: String? = nil // e.g. "Bluetooth", "USB"
    var supportsIdentify: Bool = false
    var supportsLight: Bool = false
    var percent: Int?
    var charging: Bool
    var text: String? = nil      // optional display override, e.g. Joy-Con "L 100% · R 100%"
    var coarseLow: Bool = false  // Nintendo coarse level <= critical
    var source: String = "GC"

    var id: String { key }
}

// MARK: - Joy-Con / Switch Pro battery from passive HID input reports
// macOS GameController reports Joy-Con battery as 0% (discharging). The real level is in the
// standard full input report (0x30 / 0x21 / 0x31), byte 2 high nibble: 8=full 6=medium 4=low 2=critical 0=empty.
final class NintendoBatteryMonitor {
    static let shared = NintendoBatteryMonitor()
    struct Reading { var level: Int; var charging: Bool; var at: Date }
    private var mgr: IOHIDManager?
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    private(set) var readings: [String: Reading] = [:]   // "Joy-Con (L)" / "Joy-Con (R)" / product name
    private var opened: [IOHIDDevice] = []

    func start() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [kIOHIDVendorIDKey: 0x057E]
        IOHIDManagerSetDeviceMatching(m, match as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, dev in
            NintendoBatteryMonitor.shared.attach(dev)
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, dev in
            NintendoBatteryMonitor.shared.detach(dev)
        }, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        if r != kIOReturnSuccess { log("Nintendo HID manager open failed: \(r)") }
        mgr = m
    }

    static func name(_ d: IOHIDDevice) -> String {
        (IOHIDDeviceGetProperty(d, kIOHIDProductKey as CFString) as? String) ?? "Nintendo Controller"
    }

    private func attach(_ d: IOHIDDevice) {
        // Non-exclusive open: only listen to input reports, never send anything to the controller.
        let o = IOHIDDeviceOpen(d, IOOptionBits(kIOHIDOptionsTypeNone))
        if o != kIOReturnSuccess { log("Nintendo HID open failed for \(Self.name(d)): \(o)") }
        let maxIn = max((IOHIDDeviceGetProperty(d, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? 64, 64)
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: maxIn)
        buffers.append(buf)
        opened.append(d)
        IOHIDDeviceScheduleWithRunLoop(d, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceRegisterInputReportCallback(d, buf, maxIn, { _, _, sender, _, reportID, report, length in
            guard let sender = sender else { return }
            let dev = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
            NintendoBatteryMonitor.shared.handle(dev, reportID: reportID, report: report, length: length)
        }, nil)
        log("Nintendo HID attached: \(Self.name(d))")
    }

    private func detach(_ d: IOHIDDevice) {
        let n = Self.name(d)
        readings.removeValue(forKey: n)
        opened.removeAll { CFEqual($0, d) }
        log("Nintendo HID detached: \(n)")
    }

    private func handle(_ d: IOHIDDevice, reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        guard length >= 3 else { return }
        let rid = report[0] != 0 ? UInt32(report[0]) : reportID
        guard rid == 0x30 || rid == 0x21 || rid == 0x31 else { return }
        let b = report[2]
        let level = Int(b >> 4)          // 0,2,4,6,8 (low bit may flag charging)
        let charging = (b & 0x10) != 0
        readings[Self.name(d)] = Reading(level: min(level & 0x0E, 8), charging: charging, at: Date())
    }

    // Approximate percentage for Nintendo's 5 coarse levels.
    static func percent(for level: Int) -> Int {
        switch level {
        case 8: return 100
        case 6: return 70
        case 4: return 40
        case 2: return 15
        default: return 5
        }
    }
}

// MARK: - Xbox (Bluetooth LE) battery via the standard BLE Battery Service (0x180F / 0x2A19), read-only
// Keyed by CBPeripheral.identifier so multiple connected Xbox controllers don't overwrite each other.
final class BLEBatteryReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEBatteryReader()
    struct Reading { let name: String; let percent: Int; let at: Date }
    private var central: CBCentralManager?
    private var peripherals: [CBPeripheral] = []
    private(set) var readings: [UUID: Reading] = [:]
    var onUpdate: (() -> Void)?
    private var lastScan = Date.distantPast

    func start() {
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func refreshIfNeeded(force: Bool = false) {
        guard let c = central, c.state == .poweredOn else { return }
        if !force && Date().timeIntervalSince(lastScan) < 60 { return }
        lastScan = Date()
        let found = c.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180F")])
        for p in found where (p.name ?? "").lowercased().contains("xbox") {
            if !peripherals.contains(p) { peripherals.append(p) }
            p.delegate = self
            if p.state == .connected {
                if let s = p.services?.first(where: { $0.uuid == CBUUID(string: "180F") }) {
                    readBattery(p, s)
                } else {
                    p.discoverServices([CBUUID(string: "180F")])
                }
            } else {
                c.connect(p, options: nil)
            }
        }
        let ids = Set(found.map { $0.identifier })
        for k in readings.keys where !ids.contains(k) { readings.removeValue(forKey: k) }
    }

    func orderedXboxReadings() -> [Reading] {
        readings
            .filter { $0.value.name.lowercased().contains("xbox") }
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map { $0.value }
    }

    private func readBattery(_ p: CBPeripheral, _ s: CBService) {
        if let ch = s.characteristics?.first(where: { $0.uuid == CBUUID(string: "2A19") }) {
            p.readValue(for: ch)
        } else {
            p.discoverCharacteristics([CBUUID(string: "2A19")], for: s)
        }
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("CoreBluetooth state=\(c.state.rawValue) auth=\(CBCentralManager.authorization.rawValue)")
        if c.state == .poweredOn { refreshIfNeeded(force: true) }
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([CBUUID(string: "180F")])
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] where s.uuid == CBUUID(string: "180F") { readBattery(p, s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] where ch.uuid == CBUUID(string: "2A19") { p.readValue(for: ch) }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard ch.uuid == CBUUID(string: "2A19"), let v = ch.value?.first, let name = p.name else { return }
        let pct = Int(v)
        if readings[p.identifier]?.percent != pct { log("BLE battery \(name) [\(p.identifier.uuidString.prefix(8))] = \(pct)%") }
        readings[p.identifier] = Reading(name: name, percent: pct, at: Date())
        onUpdate?()
    }
}

// MARK: - UI model
enum PadKind { case playstation, xbox, nintendo, generic }

struct JoySide: Identifiable {
    let id: String      // "L" / "R"
    let percent: Int
}

extension PadInfo {
    var kind: PadKind {
        let l = name.lowercased()
        if l.contains("dualsense") || l.contains("dualshock") || l.contains("playstation") { return .playstation }
        if l.contains("xbox") { return .xbox }
        if l.contains("joy-con") || l.contains("joycon") || l.contains("switch") || l.contains("nintendo") || l.contains("pro controller") { return .nintendo }
        return .generic
    }
    var isJoyCon: Bool { let l = name.lowercased(); return l.contains("joy-con") || l.contains("joycon") }
    var isLow: Bool { coarseLow || ((percent ?? 100) < kThreshold && !charging) }
    var hasCustomColor: Bool { customColorID != nil }

    var baseModelName: String {
        let l = name.lowercased()
        if l.contains("dualsense") { return l.contains("edge") ? "DualSense Edge" : "PS5 DualSense" }
        if l.contains("dualshock") { return "PS4 DualShock" }
        if l.contains("xbox") { return "Xbox Controller" }
        if isJoyCon { return "Joy-Con" }
        if l.contains("pro controller") { return "Switch Pro Controller" }
        return name
    }

    var displayName: String {
        if let nick = nickname, !nick.isEmpty { return nick }
        if sameModelCount > 1 { return "\(baseModelName) #\(slotIndex)" }
        return baseModelName
    }

    var subtitleParts: [String] {
        var parts: [String] = []
        if let t = transport, !t.isEmpty { parts.append(t) }
        if let s = shortID, !s.isEmpty { parts.append(s) }
        return parts
    }

    // Parse "L 100% · R 70%" produced by the Joy-Con snapshot.
    var joySides: [JoySide] {
        guard isJoyCon, let t = text else { return [] }
        return t.components(separatedBy: " · ").compactMap { part in
            let bits = part.split(separator: " ")
            guard bits.count == 2, let v = Int(bits[1].replacingOccurrences(of: "%", with: "")) else { return nil }
            return JoySide(id: String(bits[0]), percent: v)
        }
    }
}

final class UIModel: ObservableObject {
    @Published var pads: [PadInfo] = []
    @Published var identifyingDeviceID: String? = nil
    @Published var iconOnly: Bool = UserDefaults.standard.bool(forKey: "menuBarIconOnly") {
        didSet { UserDefaults.standard.set(iconOnly, forKey: "menuBarIconOnly") }
    }
    @Published var launchAtLogin: Bool = true
}

// MARK: - Low-battery HUD: frosted capsule, non-activating, all Spaces incl. fullscreen
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var hideItem: DispatchWorkItem?

    func show(name: String, percent: Int, test: Bool = false) {
        hideItem?.cancel()
        let w: CGFloat = 340, h: CGFloat = 64
        let pad: CGFloat = 18   // room for shadow
        let pw = w + pad * 2, ph = h + pad * 2

        let p: NSPanel
        if let e = panel { p = e } else {
            p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: pw, height: ph),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            panel = p
        }

        let container = NSView(frame: NSRect(x: 0, y: 0, width: pw, height: ph))
        container.wantsLayer = true
        container.layer?.masksToBounds = false

        let capsule = NSVisualEffectView(frame: NSRect(x: pad, y: pad, width: w, height: h))
        capsule.material = .hudWindow
        capsule.state = .active
        capsule.blendingMode = .behindWindow
        capsule.wantsLayer = true
        capsule.layer?.cornerRadius = h / 2
        capsule.layer?.cornerCurve = .continuous
        capsule.layer?.masksToBounds = true
        capsule.layer?.borderWidth = 1
        capsule.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        capsule.shadow = shadow
        container.addSubview(capsule)

        let badge = NSView(frame: NSRect(x: 12, y: 12, width: 40, height: 40))
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 20
        badge.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.18).cgColor
        let icon = NSImageView(frame: NSRect(x: 7, y: 8, width: 26, height: 24))
        let cfg = NSImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        icon.image = (NSImage(systemSymbolName: "battery.25percent", accessibilityDescription: nil)
                      ?? NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil))?.withSymbolConfiguration(cfg)
        icon.contentTintColor = .systemRed
        icon.imageScaling = .scaleProportionallyUpOrDown
        badge.addSubview(icon)
        capsule.addSubview(badge)

        let t = NSTextField(labelWithString: "\(name) — \(percent)% left" + (test ? " (test)" : ""))
        t.font = .systemFont(ofSize: 15, weight: .semibold)
        t.textColor = .labelColor
        t.lineBreakMode = .byTruncatingTail
        t.frame = NSRect(x: 62, y: 33, width: w - 78, height: 20)
        capsule.addSubview(t)

        let s = NSTextField(labelWithString: "Battery is below \(kThreshold)%. Please recharge soon.")
        s.font = .systemFont(ofSize: 12.5, weight: .regular)
        s.textColor = .secondaryLabelColor
        s.frame = NSRect(x: 62, y: 12, width: w - 78, height: 18)
        capsule.addSubview(s)

        p.contentView = container

        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let scr = screen else { return }
        let sf = scr.frame
        let topInset = max(sf.maxY - scr.visibleFrame.maxY, 28)
        let x = sf.midX - pw / 2
        let y = sf.maxY - topInset - h - 10 - pad
        p.setFrame(NSRect(x: x, y: y + 16, width: pw, height: ph), display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.38
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            p.animator().setFrame(NSRect(x: x, y: y, width: pw, height: ph), display: true)
            p.animator().alphaValue = 1
        }
        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + kHUDSeconds, execute: item)
    }

    func hide() {
        guard let p = panel else { return }
        var f = p.frame; f.origin.y += 12
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
            p.animator().setFrame(f, display: true)
        }, completionHandler: { p.orderOut(nil) })
    }
}

// MARK: - SwiftUI popover
func batteryColor(_ pct: Int?, charging: Bool) -> Color {
    if charging { return .green }
    guard let p = pct else { return .secondary }
    if p < 20 { return .red }
    if p < 50 { return .orange }
    return .green
}

struct CapsuleBar: View {
    let percent: Int?
    let charging: Bool
    var height: CGFloat = 5
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                if let p = percent {
                    Capsule()
                        .fill(batteryColor(p, charging: charging))
                        .frame(width: max(height, g.size.width * CGFloat(min(max(p, 0), 100)) / 100))
                }
            }
        }
        .frame(height: height)
    }
}

struct ColorDotView: View {
    let tag: ControllerColorTag
    var size: CGFloat = 10
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let needsStroke = (colorScheme == .light && tag.needsBorderInLight) || (colorScheme == .dark && tag.needsBorderInDark)
        Circle()
            .fill(tag.swiftUIColor)
            .frame(width: size, height: size)
            .overlay(
                Circle().strokeBorder(
                    needsStroke ? Color.primary.opacity(0.35) : Color.primary.opacity(0.12),
                    lineWidth: needsStroke ? 1.1 : 0.6
                )
            )
    }
}

struct IconBadge: View {
    let kind: PadKind
    let colorTag: ControllerColorTag
    let showColorBadge: Bool

    var body: some View {
        let tint: Color = {
            switch kind {
            case .playstation: return Color(red: 0.0, green: 0.44, blue: 0.88)
            case .xbox: return Color(red: 0.10, green: 0.55, blue: 0.18)
            case .nintendo: return Color(red: 0.90, green: 0.12, blue: 0.15)
            case .generic: return .secondary
            }
        }()
        let candidates: [String] = {
            switch kind {
            case .playstation: return ["playstation.logo", "gamecontroller.fill"]
            case .xbox: return ["xbox.logo", "gamecontroller.fill"]
            default: return ["gamecontroller.fill"]
            }
        }()
        let symbol = candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "gamecontroller.fill"
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.16))
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(tint)
            }
            .frame(width: 34, height: 34)

            if showColorBadge {
                ColorDotView(tag: colorTag, size: 11)
                    .padding(1.5)
                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                    .offset(x: 3, y: 3)
            }
        }
        .frame(width: 34, height: 34)
    }
}

struct PercentLabel: View {
    let percent: Int?
    let charging: Bool
    var size: CGFloat = 17
    var body: some View {
        HStack(spacing: 3) {
            if charging {
                Image(systemName: "bolt.fill").font(.system(size: size * 0.65, weight: .bold)).foregroundStyle(.green)
            }
            Text(percent.map { "\($0)%" } ?? "--")
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(percent == nil ? Color.secondary : ((percent! < 20 && !charging) ? Color.red : Color.primary))
        }
    }
}

struct JoySideView: View {
    let side: JoySide
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(side.id)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(side.percent)%")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(side.percent < 20 ? Color.red : Color.primary)
            }
            CapsuleBar(percent: side.percent, charging: false, height: 4)
        }
    }
}

struct CardActionButton: View {
    let title: String
    let symbol: String
    var active: Bool = false
    var disabled: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .medium))
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(active ? Color.accentColor : (disabled ? Color.secondary.opacity(0.45) : Color.secondary))
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hover && !disabled ? 0.08 : 0.04))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover = $0 }
    }
}

struct ControllerCard: View {
    let pad: PadInfo
    let totalPads: Int
    let isIdentifying: Bool
    let onIdentify: () -> Void
    let onRename: () -> Void
    let onSelectColor: (String?) -> Void

    @State private var showColorPicker = false

    var body: some View {
        let sides = pad.joySides
        let showDot = totalPads > 1 || pad.hasCustomColor
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconBadge(kind: pad.kind, colorTag: pad.resolvedColor, showColorBadge: showDot)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(pad.displayName)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                        if let pIdx = pad.playerIndex {
                            Text("P\(pIdx)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }
                    }
                    HStack(spacing: 4) {
                        if pad.charging {
                            Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.green)
                            Text("Charging")
                        } else {
                            Text(pad.percent == nil ? "Battery unknown" : "Connected")
                        }
                        if !pad.subtitleParts.isEmpty {
                            Text("·")
                            Text(pad.subtitleParts.joined(separator: " · "))
                                .lineLimit(1)
                        }
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if sides.count <= 1 {
                    PercentLabel(percent: pad.percent, charging: pad.charging)
                }
            }

            if sides.count > 1 {
                HStack(spacing: 14) {
                    ForEach(sides) { JoySideView(side: $0) }
                }
                .padding(.leading, 44)
            } else if sides.count == 1 {
                HStack(spacing: 6) {
                    Text(sides[0].id).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                    CapsuleBar(percent: pad.percent, charging: pad.charging)
                }
                .padding(.leading, 44)
            } else {
                CapsuleBar(percent: pad.percent, charging: pad.charging)
                    .padding(.leading, 44)
            }

            // Compact per-controller controls: Identify (buzz + flash), Color tag, Rename
            HStack(spacing: 6) {
                if pad.supportsIdentify {
                    CardActionButton(
                        title: isIdentifying ? "Buzzing…" : "Identify",
                        symbol: pad.supportsLight ? "sparkles" : "dot.radiowaves.left.and.right",
                        active: isIdentifying,
                        disabled: isIdentifying,
                        action: onIdentify
                    )
                    .help(pad.supportsLight ? "Vibrate and flash lightbar to find this controller" : "Vibrate to find this controller")
                }

                Button(action: { withAnimation(.easeInOut(duration: 0.16)) { showColorPicker.toggle() } }) {
                    HStack(spacing: 4) {
                        ColorDotView(tag: pad.resolvedColor, size: 9)
                        Text(pad.hasCustomColor ? pad.resolvedColor.name : "Color")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(showColorPicker ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(showColorPicker ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
                .help("Pick a shell color tag for this controller")

                CardActionButton(title: "Rename", symbol: "pencil", action: onRename)
                    .help("Give this controller a custom name (remembered by device ID)")

                Spacer(minLength: 0)
            }
            .padding(.leading, 44)

            if showColorPicker {
                VStack(alignment: .leading, spacing: 6) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(20), spacing: 6), count: 8), alignment: .leading, spacing: 6) {
                        ForEach(ControllerColorTag.presets) { preset in
                            let selected = pad.customColorID == preset.id
                            Button(action: {
                                onSelectColor(preset.id)
                                withAnimation(.easeInOut(duration: 0.14)) { showColorPicker = false }
                            }) {
                                ZStack {
                                    ColorDotView(tag: preset, size: 15)
                                    if selected {
                                        Circle()
                                            .strokeBorder(Color.accentColor, lineWidth: 2)
                                            .frame(width: 20, height: 20)
                                    }
                                }
                                .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .help(preset.name)
                        }
                    }
                    if pad.hasCustomColor {
                        Button(action: {
                            onSelectColor(nil)
                            withAnimation(.easeInOut(duration: 0.14)) { showColorPicker = false }
                        }) {
                            Text("Reset to Auto")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 44)
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

struct FooterButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                Text(title).font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct PopoverView: View {
    @ObservedObject var model: UIModel
    var onIdentify: (PadInfo) -> Void
    var onRename: (PadInfo) -> Void
    var onSelectColor: (PadInfo, String?) -> Void
    var onTest: () -> Void
    var onToggleLogin: () -> Void
    var onQuit: () -> Void
    var onStyleChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Controller Battery").font(.system(size: 14, weight: .semibold))
                Spacer()
                if !model.pads.isEmpty {
                    Text("\(model.pads.count) connected")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            if model.pads.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No controllers connected").font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
            } else {
                VStack(spacing: 8) {
                    ForEach(model.pads) { pad in
                        ControllerCard(
                            pad: pad,
                            totalPads: model.pads.count,
                            isIdentifying: model.identifyingDeviceID == pad.deviceID,
                            onIdentify: { onIdentify(pad) },
                            onRename: { onRename(pad) },
                            onSelectColor: { colorID in onSelectColor(pad, colorID) }
                        )
                    }
                }
            }

            Divider().opacity(0.6).padding(.vertical, 1)

            HStack {
                Text("Menu bar").font(.system(size: 12)).foregroundStyle(.primary)
                Spacer()
                Picker("", selection: $model.iconOnly) {
                    Text("Battery %").tag(false)
                    Text("Icon only").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 140)
                .onChange(of: model.iconOnly) { _ in onStyleChange() }
            }
            .padding(.horizontal, 4)

            HStack {
                Text("Launch at login").font(.system(size: 12))
                Spacer()
                Toggle("", isOn: Binding(get: { model.launchAtLogin }, set: { _ in onToggleLogin() }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
            }
            .padding(.horizontal, 4)

            HStack {
                FooterButton(title: "Test Alert", symbol: "bell.badge", action: onTest)
                Spacer()
                FooterButton(title: "Quit", symbol: "power", action: onQuit)
            }
        }
        .padding(12)
        .frame(width: 316)
        .background(.ultraThinMaterial)
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    let model = UIModel()
    var timer: Timer?
    var alerted: [String: Date] = [:]     // deviceID -> time of last alert while still low
    var notificationsOK = false

    func applicationDidFinishLaunching(_ n: Notification) {
        // Read controller state even when another app (e.g. Nightjar, fullscreen games) is frontmost.
        GCController.shouldMonitorBackgroundEvents = true
        HIDMetadataReader.shared.start()
        NintendoBatteryMonitor.shared.start()
        BLEBatteryReader.shared.onUpdate = { [weak self] in self?.refresh(reason: "ble") }
        BLEBatteryReader.shared.start()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.target = self
            b.action = #selector(togglePopover(_:))
        }
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let host = NSHostingController(rootView: PopoverView(
            model: model,
            onIdentify: { [weak self] pad in self?.identifyPad(pad) },
            onRename: { [weak self] pad in self?.renamePad(pad) },
            onSelectColor: { [weak self] pad, colorID in self?.setColor(colorID, for: pad) },
            onTest: { [weak self] in self?.testAlert() },
            onToggleLogin: { [weak self] in self?.toggleLogin() },
            onQuit: { [weak self] in self?.quit() },
            onStyleChange: { [weak self] in self?.updateStatusItem(self?.model.pads ?? []) }
        ))
        if #available(macOS 13.0, *) { host.sizingOptions = [.preferredContentSize] }
        popover.contentViewController = host

        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self?.refresh(reason: "connect") }
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.refresh(reason: "disconnect")
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh(reason: "wake")
        }

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, err in
            DispatchQueue.main.async { self.notificationsOK = ok }
            log("notification authorization: \(ok) \(err?.localizedDescription ?? "")")
        }

        timer = Timer.scheduledTimer(withTimeInterval: kPollInterval, repeats: true) { [weak self] _ in self?.refresh(reason: "poll") }
        timer?.tolerance = 3
        refresh(reason: "launch")
        log("GamepadBatteryBar v1.2.0 started; backgroundEvents=\(GCController.shouldMonitorBackgroundEvents)")
    }

    func snapshot() -> [PadInfo] {
        var out: [PadInfo] = []
        var seen: [String: Int] = [:]
        let nintendo = NintendoBatteryMonitor.shared.readings
        let hidDevices = HIDMetadataReader.shared.currentDevices()
        let xboxBLEReadings = BLEBatteryReader.shared.orderedXboxReadings()
        var xboxBLEIndex = 0

        let controllers = GCController.controllers()
        var modelTotals: [String: Int] = [:]
        for c in controllers {
            let name = c.vendorName ?? c.productCategory
            modelTotals[name, default: 0] += 1
        }

        for (idx, c) in controllers.enumerated() {
            let name = c.vendorName ?? c.productCategory
            let slot = (seen[name] ?? 0) + 1
            seen[name] = slot
            let fallbackKey = "\(name)#\(slot)"
            let deviceID = ControllerIdentifier.persistentID(for: c, fallbackKey: fallbackKey)
            let key = "\(deviceID)#\(slot)"

            // Match read-only HID metadata for transport & MAC verification
            let matchedHID = hidDevices.first { !$0.serial.isEmpty && $0.serial == deviceID }
                ?? hidDevices.first { $0.product.caseInsensitiveCompare(name) == .orderedSame }

            let profile = ControllerStore.shared.profile(for: deviceID)
            let resolvedColor = ControllerColorTag.byID(profile.colorID) ?? ControllerColorTag.autoTag(for: idx)
            let pIndex: Int? = (c.playerIndex != .indexUnset) ? (c.playerIndex.rawValue + 1) : nil
            let shortID = HIDMetadataReader.shortSuffix(for: deviceID)

            var pct: Int? = nil
            var charging = false
            if let b = c.battery {
                if b.batteryState != .unknown { pct = Int((b.batteryLevel * 100).rounded()) }
                charging = (b.batteryState == .charging)
            }

            var info = PadInfo(
                key: key,
                deviceID: deviceID,
                name: name,
                nickname: profile.nickname,
                customColorID: profile.colorID,
                resolvedColor: resolvedColor,
                slotIndex: slot,
                sameModelCount: modelTotals[name] ?? 1,
                playerIndex: pIndex,
                shortID: shortID,
                transport: matchedHID?.transport,
                supportsIdentify: (c.haptics != nil || c.light != nil),
                supportsLight: (c.light != nil),
                percent: pct,
                charging: charging
            )

            let lname = name.lowercased()
            if lname.contains("joy-con") || lname.contains("joycon") || c.productCategory.lowercased().contains("joy-con") {
                // GameController reports Joy-Con as 0%; use the level from the controller's input reports instead.
                let sides = nintendo.filter { $0.key.lowercased().contains("joy-con") }
                if sides.isEmpty {
                    info.percent = nil; info.source = "none"
                } else {
                    let lowest = sides.values.map { $0.level }.min() ?? 0
                    info.percent = NintendoBatteryMonitor.percent(for: lowest)
                    info.charging = sides.values.contains { $0.charging }
                    info.coarseLow = lowest <= 2
                    info.source = "HID"
                    let order = ["Joy-Con (L)", "Joy-Con (R)"]
                    let parts = sides.sorted { (order.firstIndex(of: $0.key) ?? 9) < (order.firstIndex(of: $1.key) ?? 9) }.map { kv -> String in
                        let side = kv.key.contains("(L)") ? "L" : (kv.key.contains("(R)") ? "R" : kv.key)
                        return "\(side) \(NintendoBatteryMonitor.percent(for: kv.value.level))%"
                    }
                    info.text = parts.joined(separator: " · ")
                }
            } else if lname.contains("switch") || lname.contains("pro controller") {
                if pct == nil || pct == 0, let r = nintendo.first(where: { !$0.key.lowercased().contains("joy-con") })?.value {
                    info.percent = NintendoBatteryMonitor.percent(for: r.level); info.charging = r.charging
                    info.coarseLow = r.level <= 2; info.source = "HID"
                }
            } else if lname.contains("xbox") {
                if pct == nil {
                    if xboxBLEIndex < xboxBLEReadings.count {
                        info.percent = xboxBLEReadings[xboxBLEIndex].percent
                        info.source = "BLE"
                        xboxBLEIndex += 1
                    } else if let ble = xboxBLEReadings.first {
                        info.percent = ble.percent
                        info.source = "BLE"
                    } else {
                        info.source = "none"
                    }
                }
            }

            // A literal 0% from GameController with no corroborating source is treated as unknown.
            if info.source == "GC" && info.percent == 0 && !info.charging { info.percent = nil; info.source = "none" }
            out.append(info)
        }
        return out
    }

    func refresh(reason: String) {
        BLEBatteryReader.shared.refreshIfNeeded(force: reason == "connect" || reason == "wake")
        let pads = snapshot()
        model.pads = pads
        updateStatusItem(pads)

        let ids = Set(pads.map { $0.deviceID })
        for k in alerted.keys where !ids.contains(k) { alerted.removeValue(forKey: k) }

        for p in pads {
            guard let pct = p.percent else { continue }
            let low = p.coarseLow || pct < kThreshold
            if p.charging || (!low && pct >= kRearmLevel) { alerted.removeValue(forKey: p.deviceID); continue }
            if low && !p.charging {
                if let last = alerted[p.deviceID], Date().timeIntervalSince(last) < kCooldown { continue }
                alerted[p.deviceID] = Date()
                log("LOW BATTERY \(p.displayName) [\(p.deviceID)] \(pct)% -> alert")
                alert(name: p.displayName, percent: pct)
            }
        }
        if reason != "poll" {
            log("\(reason): " + (pads.isEmpty ? "no controllers" : pads.map { "\($0.displayName)[\($0.shortID ?? $0.deviceID)]=\($0.text ?? ($0.percent.map { "\($0)%" } ?? "unknown"))\($0.charging ? "(charging)" : "")[\($0.source)]" }.joined(separator: ", ")))
        }
    }

    // Build a crisp inline colored dot NSTextAttachment for the menu bar.
    private func dotAttachment(for tag: ControllerColorTag, diameter: CGFloat = 7.5) -> NSAttributedString {
        let img = NSImage(size: NSSize(width: diameter + 2, height: diameter + 2), flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(ovalIn: insetRect)
            tag.nsColor.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
            path.lineWidth = 0.8
            path.stroke()
            return true
        }
        img.isTemplate = false
        let att = NSTextAttachment()
        att.image = img
        att.bounds = CGRect(x: 0, y: -0.5, width: diameter + 2, height: diameter + 2)
        return NSAttributedString(attachment: att)
    }

    // Menu bar:
    // - Single controller: classic v1.1.0 unified 3-color indicator (green charging / red low / adaptive),
    //   plus an optional subtle color dot when the user has assigned a custom shell color tag.
    // - Multi-controller (2+): icon + each controller's color dot & battery % side-by-side so you can
    //   tell which controller has which charge at a single glance.
    func updateStatusItem(_ pads: [PadInfo]) {
        guard let b = statusItem.button else { return }
        let anyCharging = !pads.isEmpty && pads.contains { $0.charging }
        let anyLow = !pads.isEmpty && !anyCharging && pads.contains { $0.isLow }
        let tint: NSColor? = anyCharging ? .systemGreen : (anyLow ? .systemRed : nil)
        let symbol = pads.isEmpty ? "gamecontroller" : "gamecontroller.fill"
        var img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Controller battery")
        if let tint, let base = img,
           let colored = base.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint])) {
            colored.isTemplate = false
            img = colored
        } else {
            img?.isTemplate = true
        }
        b.image = img
        b.imagePosition = .imageLeading
        b.contentTintColor = nil
        b.title = ""

        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)

        if pads.count == 1 && !model.iconOnly {
            let p = pads[0]
            if let pct = p.percent {
                let s = NSMutableAttributedString(string: " ")
                if p.hasCustomColor {
                    s.append(dotAttachment(for: p.resolvedColor, diameter: 7.0))
                    s.append(NSAttributedString(string: " "))
                }
                s.append(NSAttributedString(string: "\(pct)%", attributes: [
                    .font: font,
                    .foregroundColor: tint ?? NSColor.labelColor,
                ]))
                b.attributedTitle = s
            }
        } else if pads.count > 1 && !model.iconOnly {
            let s = NSMutableAttributedString(string: " ")
            for (i, p) in pads.enumerated() {
                if i > 0 {
                    s.append(NSAttributedString(string: "  ", attributes: [.font: font]))
                }
                s.append(dotAttachment(for: p.resolvedColor, diameter: 7.5))
                let pctText = p.percent.map { " \($0)%" } ?? " --"
                let pctColor: NSColor = p.charging ? .systemGreen : (p.isLow ? .systemRed : .labelColor)
                s.append(NSAttributedString(string: pctText, attributes: [
                    .font: font,
                    .foregroundColor: pctColor,
                ]))
            }
            b.attributedTitle = s
        } else {
            b.attributedTitle = NSAttributedString(string: "")
        }

        b.toolTip = pads.isEmpty ? "No controllers connected" : pads.map { p in
            let level = p.text ?? (p.percent.map { "\($0)%" } ?? "battery unknown")
            let colorNote = (pads.count > 1 || p.hasCustomColor) ? " [\(p.resolvedColor.name)]" : ""
            let idNote = p.shortID.map { " (\($0))" } ?? ""
            return "\(p.displayName)\(colorNote)\(idNote): \(level)\(p.charging ? " (charging)" : "")"
        }.joined(separator: "\n")
    }

    // MARK: - Per-controller Actions
    func identifyPad(_ pad: PadInfo) {
        let controllers = GCController.controllers()
        var matched: GCController?
        for (i, c) in controllers.enumerated() {
            let name = c.vendorName ?? c.productCategory
            let cid = ControllerIdentifier.persistentID(for: c, fallbackKey: "\(name)#\(i + 1)")
            if cid == pad.deviceID {
                matched = c
                break
            }
        }
        guard let ctrl = matched else {
            log("Identify: controller not found for \(pad.deviceID)")
            return
        }
        model.identifyingDeviceID = pad.deviceID
        ControllerLocator.shared.identify(
            controller: ctrl,
            deviceID: pad.deviceID,
            tagColor: pad.hasCustomColor || model.pads.count > 1 ? pad.resolvedColor : nil
        ) { [weak self] in
            if self?.model.identifyingDeviceID == pad.deviceID {
                self?.model.identifyingDeviceID = nil
            }
        }
    }

    func setColor(_ colorID: String?, for pad: PadInfo) {
        ControllerStore.shared.setColorID(colorID, for: pad.deviceID)
        log("Set color for \(pad.deviceID) -> \(colorID ?? "auto")")
        refresh(reason: "color")
    }

    func renamePad(_ pad: PadInfo) {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Rename Controller"
        let detail = pad.shortID.map { "\(pad.baseModelName) (\($0))" } ?? pad.baseModelName
        alert.informativeText = "Choose a custom name for \(detail). Leave blank to restore the default name."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        if pad.nickname != nil {
            alert.addButton(withTitle: "Reset")
        }

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        input.placeholderString = pad.baseModelName
        input.stringValue = pad.nickname ?? ""
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            ControllerStore.shared.setNickname(input.stringValue, for: pad.deviceID)
            log("Renamed \(pad.deviceID) -> '\(input.stringValue)'")
            refresh(reason: "rename")
        } else if resp == .alertThirdButtonReturn {
            ControllerStore.shared.setNickname(nil, for: pad.deviceID)
            log("Reset name for \(pad.deviceID)")
            refresh(reason: "rename")
        }
    }

    @objc func togglePopover(_ sender: Any?) {
        guard let b = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            refresh(reason: "menu")
            model.launchAtLogin = FileManager.default.fileExists(atPath: agentPlist)
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func alert(name: String, percent: Int) {
        HUD.shared.show(name: name, percent: percent)
        NSSound(named: "Sosumi")?.play()
        if notificationsOK {
            let c = UNMutableNotificationContent()
            c.title = "Controller Battery Low"
            c.body = "\(name) has \(percent)% left. Please recharge soon."
            c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "gpb-\(UUID().uuidString)", content: c, trigger: nil))
        }
    }

    func testAlert() {
        let p = model.pads.min { ($0.percent ?? 101) < ($1.percent ?? 101) }
        log("test alert")
        HUD.shared.show(name: p?.displayName ?? "Controller", percent: 15, test: true)
        NSSound(named: "Sosumi")?.play()
    }

    var agentPlist: String { NSHomeDirectory() + "/Library/LaunchAgents/\(kAgentLabel).plist" }

    func launchctl(_ args: [String]) -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
    }

    func toggleLogin() {
        let uid = getuid()
        if FileManager.default.fileExists(atPath: agentPlist) {
            // Stop auto-start without killing the running app.
            _ = launchctl(["disable", "gui/\(uid)/\(kAgentLabel)"])
            try? FileManager.default.moveItem(atPath: agentPlist, toPath: agentPlist + ".disabled")
            log("launch at login: off")
        } else {
            if FileManager.default.fileExists(atPath: agentPlist + ".disabled") {
                try? FileManager.default.moveItem(atPath: agentPlist + ".disabled", toPath: agentPlist)
            }
            _ = launchctl(["enable", "gui/\(uid)/\(kAgentLabel)"])
            log("launch at login: on")
        }
        model.launchAtLogin = FileManager.default.fileExists(atPath: agentPlist)
    }

    func quit() {
        if ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == kAgentLabel {
            _ = launchctl(["bootout", "gui/\(getuid())/\(kAgentLabel)"])
        }
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
