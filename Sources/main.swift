import AppKit
import GameController
import UserNotifications
import IOKit
import IOKit.hid
import SwiftUI
import CoreBluetooth

let kThreshold = 20          // alert when battery is strictly below 20%
let kRearmLevel = 25         // hysteresis: re-arm only after recovering to >= 25% (or charging)
let kCooldown: TimeInterval = 30 * 60   // never re-alert the same controller within 30 min
let kHUDSeconds: TimeInterval = 6
let kPollInterval: TimeInterval = 15
let kAgentLabel = "io.github.jackliu27.GamepadBatteryBar"

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    print("[\(f.string(from: Date()))] \(s)")
    fflush(stdout)
}

struct PadInfo {
    let key: String
    let name: String
    var percent: Int?
    var charging: Bool
    var text: String? = nil     // optional display override, e.g. Joy-Con "L 100% · R 100%"
    var coarseLow: Bool = false // Nintendo coarse level <= critical
    var source: String = "GC"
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

    static func label(for level: Int) -> String {
        switch level {
        case 8: return "Full"
        case 6: return "Medium"
        case 4: return "Low"
        case 2: return "Very low"
        default: return "Empty"
        }
    }
}

// MARK: - Xbox (Bluetooth LE) battery via the standard BLE Battery Service (0x180F / 0x2A19), read-only
final class BLEBatteryReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLEBatteryReader()
    private var central: CBCentralManager?
    private var peripherals: [CBPeripheral] = []
    private(set) var levels: [String: (percent: Int, at: Date)] = [:]   // keyed by peripheral name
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
        let names = Set(found.compactMap { $0.name })
        for k in levels.keys where !names.contains(k) { levels.removeValue(forKey: k) }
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
        if levels[name]?.percent != pct { log("BLE battery \(name) = \(pct)%") }
        levels[name] = (pct, Date())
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

    var displayName: String {
        let l = name.lowercased()
        if l.contains("dualsense") { return l.contains("edge") ? "DualSense Edge" : "PS5 DualSense" }
        if l.contains("dualshock") { return "PS4 DualShock" }
        if l.contains("xbox") { return "Xbox Controller" }
        if isJoyCon { return "Joy-Con" }
        if l.contains("pro controller") { return "Switch Pro Controller" }
        return name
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
        let w: CGFloat = 330, h: CGFloat = 64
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

struct IconBadge: View {
    let kind: PadKind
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
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.16))
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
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

struct ControllerCard: View {
    let pad: PadInfo
    var body: some View {
        let sides = pad.joySides
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                IconBadge(kind: pad.kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pad.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 3) {
                        if pad.charging {
                            Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.green)
                            Text("Charging")
                        } else {
                            Text(pad.percent == nil ? "Connected · Battery unknown" : "Connected")
                        }
                    }
                    .font(.system(size: 11))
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
                    ForEach(model.pads, id: \.key) { ControllerCard(pad: $0) }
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
        .frame(width: 292)
        .background(.ultraThinMaterial)
    }
}

// MARK: - App
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    let model = UIModel()
    var timer: Timer?
    var alerted: [String: Date] = [:]     // key -> time of last alert while still low
    var notificationsOK = false

    func applicationDidFinishLaunching(_ n: Notification) {
        // Read controller state even when another app (e.g. Nightjar, fullscreen games) is frontmost.
        GCController.shouldMonitorBackgroundEvents = true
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
        log("GamepadBatteryBar started; backgroundEvents=\(GCController.shouldMonitorBackgroundEvents)")
    }

    // Battery reading logic unchanged from v2.
    func snapshot() -> [PadInfo] {
        var out: [PadInfo] = []
        var seen: [String: Int] = [:]
        let nintendo = NintendoBatteryMonitor.shared.readings
        for c in GCController.controllers() {
            let name = c.vendorName ?? c.productCategory
            let n = (seen[name] ?? 0) + 1; seen[name] = n
            let key = "\(name)#\(n)"
            var pct: Int? = nil
            var charging = false
            if let b = c.battery {
                if b.batteryState != .unknown { pct = Int((b.batteryLevel * 100).rounded()) }
                charging = (b.batteryState == .charging)
            }
            var info = PadInfo(key: key, name: name, percent: pct, charging: charging)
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
                    if let ble = BLEBatteryReader.shared.levels.first(where: { $0.key.lowercased().contains("xbox") })?.value {
                        info.percent = ble.percent; info.source = "BLE"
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

        let keys = Set(pads.map { $0.key })
        for k in alerted.keys where !keys.contains(k) { alerted.removeValue(forKey: k) }

        for p in pads {
            guard let pct = p.percent else { continue }
            let low = p.coarseLow || pct < kThreshold
            if p.charging || (!low && pct >= kRearmLevel) { alerted.removeValue(forKey: p.key); continue }
            if low && !p.charging {
                if let last = alerted[p.key], Date().timeIntervalSince(last) < kCooldown { continue }
                alerted[p.key] = Date()
                log("LOW BATTERY \(p.name) \(pct)% -> alert")
                alert(name: p.displayName, percent: pct)
            }
        }
        if reason != "poll" {
            log("\(reason): " + (pads.isEmpty ? "no controllers" : pads.map { "\($0.name)=\($0.text ?? ($0.percent.map { "\($0)%" } ?? "unknown"))\($0.charging ? "(charging)" : "")[\($0.source)]" }.joined(separator: ", ")))
        }
    }

    // Menu bar: icon + only the lowest known battery percentage (or icon only).
    // 3-color status: charging -> icon + text green; low (not charging) -> icon + text red;
    // otherwise standard adaptive template (white on dark menu bar / black on light).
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

        let lowest = pads.compactMap { $0.percent }.min()
        if !pads.isEmpty && !model.iconOnly, let lo = lowest {
            b.attributedTitle = NSAttributedString(string: " \(lo)%", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium),
                .foregroundColor: tint ?? NSColor.labelColor,
            ])
        }
        b.toolTip = pads.isEmpty ? "No controllers connected" : pads.map { "\($0.displayName): \($0.text ?? ($0.percent.map { "\($0)%" } ?? "battery unknown"))\($0.charging ? " (charging)" : "")" }.joined(separator: "\n")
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
