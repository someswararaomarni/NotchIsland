import AppKit
import SwiftUI
import IOKit.ps
import Darwin

// MARK: - Readings

/// Live CPU, memory, network and battery/charger readings. Samples every 1.5 s while someone is watching.
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    static let historyLength = 40

    @Published private(set) var cpu: Double = 0                 // 0…1
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memUsed: Double = 0             // bytes
    @Published private(set) var memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var memHistory: [Double] = []
    @Published private(set) var down: Double = 0                // bytes/s
    @Published private(set) var up: Double = 0
    @Published private(set) var netHistory: [Double] = []
    @Published private(set) var battery = BatteryInfo()

    private var timer: Timer?
    private var watchers = 0
    private var lastTicks: [UInt32]?
    private var lastNet: (UInt64, UInt64, Date)?

    /// Call from onAppear / onDisappear of anything that shows live numbers.
    func watch() {
        watchers += 1
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.sample() }
    }
    func unwatch() {
        watchers = max(0, watchers - 1)
        if watchers == 0 { timer?.invalidate(); timer = nil }
    }

    func sample() {
        if let c = Self.cpuUsage(&lastTicks) { cpu = c; push(&cpuHistory, c) }
        if let m = Self.memoryUsed() { memUsed = m; push(&memHistory, m / memTotal) }
        let (rx, tx) = Self.networkBytes()
        let now = Date()
        if let (prx, ptx, t) = lastNet {
            let dt = max(now.timeIntervalSince(t), 0.1)
            down = Double(rx &- prx) / dt; up = Double(tx &- ptx) / dt
            push(&netHistory, down)
        }
        lastNet = (rx, tx, now)
        battery = BatteryInfo.read()
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v); if a.count > Self.historyLength { a.removeFirst(a.count - Self.historyLength) }
    }

    // CPU: busy share of all cores since the last sample.
    private static func cpuUsage(_ last: inout [UInt32]?) -> Double? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var ticks: [UInt32] = []
        for i in 0..<Int(count) {
            for s in 0..<Int(CPU_STATE_MAX) { ticks.append(UInt32(bitPattern: info[i * Int(CPU_STATE_MAX) + s])) }
        }
        defer { last = ticks }
        guard let prev = last, prev.count == ticks.count else { return nil }
        var busy: UInt64 = 0, total: UInt64 = 0
        for i in 0..<Int(count) {
            let b = i * Int(CPU_STATE_MAX)
            let d = (0..<Int(CPU_STATE_MAX)).map { UInt64(ticks[b + $0] &- prev[b + $0]) }
            busy += d[Int(CPU_STATE_USER)] + d[Int(CPU_STATE_SYSTEM)] + d[Int(CPU_STATE_NICE)]
            total += d.reduce(0, +)
        }
        return total > 0 ? Double(busy) / Double(total) : nil
    }

    // Memory "used" like Activity Monitor: app + wired + compressed.
    private static func memoryUsed() -> Double? {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size)
        let app = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        return (app + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private static func networkBytes() -> (UInt64, UInt64) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return (0, 0) }
        defer { freeifaddrs(addrs) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            let name = String(cString: a.pointee.ifa_name)
            if a.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"),
               let data = a.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                rx += UInt64(data.pointee.ifi_ibytes); tx += UInt64(data.pointee.ifi_obytes)
            }
            p = a.pointee.ifa_next
        }
        return (rx, tx)
    }
}

/// Battery and charger, from IOKit's power sources and the battery's own registry entry.
struct BatteryInfo: Equatable {
    var present = false
    var percent = 0
    var onAC = false
    var charging = false
    var minutesLeft: Int?          // to empty, or to full while charging
    var adapterWatts: Int?         // the charger's rating, e.g. 96
    var adapterName: String?       // e.g. "96W USB-C Power Adapter"
    var chargingWatts: Double?     // power going into the battery right now
    var notChargingReason: String?

    static func read() -> BatteryInfo {
        var b = BatteryInfo()
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return b }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            b.present = true
            b.percent = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            b.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let t = (b.charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int ?? -1
            b.minutesLeft = t > 0 ? t : nil
        }
        if let ad = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            if let w = ad[kIOPSPowerAdapterWattsKey] as? Int, w > 0 { b.adapterWatts = w }
            b.adapterName = ad["Name"] as? String
        }
        // Live power into the battery: voltage (mV) × current (mA, signed).
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(svc, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if let mv = prop("Voltage") as? Int, let raw = prop("InstantAmperage") as? NSNumber {
                let ma = Double(raw.int64Value)
                let w = Double(mv) * ma / 1_000_000
                if b.charging, w > 0.5 { b.chargingWatts = w }
            }
            if b.onAC, !b.charging, b.percent < 100,
               let cd = prop("ChargerData") as? [String: Any], let reason = cd["NotChargingReason"] as? Int, reason != 0 {
                b.notChargingReason = reason & 0x80 != 0 ? "Optimised charging" : (reason & 0x4 != 0 ? "Too warm" : "Paused by macOS")
            }
        }
        return b
    }

    /// Weaker than ~60 W on a laptop charges slowly.
    var slowCharger: Bool { (adapterWatts ?? 999) < 45 }

    var chargerLine: String? {
        guard onAC else { return nil }
        var parts: [String] = []
        if let w = adapterWatts { parts.append("\(w) W charger") } else { parts.append("On power") }
        if let cw = chargingWatts { parts.append("charging at \(Int(cw.rounded())) W") }
        else if let r = notChargingReason { parts.append(r) }
        else if !charging && percent >= 99 { parts.append("Full") }
        return parts.joined(separator: " · ")
    }

    var timeLine: String? {
        guard let m = minutesLeft else { return nil }
        let s = m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) min"
        return charging ? "Full in \(s)" : "\(s) left"
    }
}

enum Fmt {
    static func bytes(_ b: Double) -> String {
        let gb = b / 1_073_741_824
        return gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", b / 1_048_576)
    }
    static func rate(_ b: Double) -> String {
        if b >= 1_048_576 { return String(format: "%.1f MB/s", b / 1_048_576) }
        if b >= 1024 { return String(format: "%.0f KB/s", b / 1024) }
        return "\(Int(b)) B/s"
    }
}

// MARK: - Page

struct SystemPage: View {
    @ObservedObject var m = SystemMonitor.shared
    @ObservedObject private var tint = Tint.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                card("CPU", "cpu", String(format: "%.0f%%", m.cpu * 100), sub: "\(ProcessInfo.processInfo.activeProcessorCount) cores",
                     history: m.cpuHistory, color: Color(red: 0.35, green: 0.78, blue: 0.98), max: 1)
                card("Memory", "memorychip", Fmt.bytes(m.memUsed), sub: "of \(Fmt.bytes(m.memTotal))",
                     history: m.memHistory, color: pressureColor, max: 1)
                card("Network", "arrow.up.arrow.down", "↓ " + Fmt.rate(m.down), sub: "↑ " + Fmt.rate(m.up),
                     history: m.netHistory, color: Color(red: 0.75, green: 0.35, blue: 0.95), max: nil)
            }
            batteryCard
        }
        .onAppear { m.watch() }
        .onDisappear { m.unwatch() }
    }

    private var pressureColor: Color {
        let r = m.memUsed / m.memTotal
        return r > 0.9 ? Theme.red : (r > 0.75 ? Theme.orange : Theme.green)
    }

    private func card(_ title: String, _ icon: String, _ value: String, sub: String, history: [Double], color: Color, max: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
                Text(title.uppercased()).font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3)
            }
            Text(value).font(.system(size: 18 * Appearance.shared.textScale, weight: .bold)).monospacedDigit()
                .foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText()).animation(.easeOut(duration: 0.3), value: value)
            Text(sub).font(Theme.sm()).foregroundStyle(Theme.ink2).lineLimit(1)
            Spark(values: history, color: color, max: max).frame(height: 26)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassTile(tint: nil, radius: 12))
    }

    private var batteryCard: some View {
        let b = m.battery
        let color: Color = b.onAC ? (b.slowCharger ? Theme.orange : Theme.green) : (b.percent <= 20 ? Theme.red : Theme.ink2)
        return HStack(spacing: 14) {
            ProgressRing(progress: Double(b.percent) / 100, color: color, size: 52, line: 5) {
                Image(systemName: b.onAC ? "bolt.fill" : "battery.75").font(.system(size: 15, weight: .bold)).foregroundStyle(color)
                    .symbolEffect(.pulse, isActive: b.charging)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(b.present ? "\(b.percent)%" : "No battery").font(.system(size: 18 * Appearance.shared.textScale, weight: .bold)).monospacedDigit()
                    Text(b.charging ? "Charging" : (b.onAC ? "On power" : "On battery")).font(Theme.md(.semibold)).foregroundStyle(color)
                }
                Text(b.chargerLine ?? (b.timeLine ?? "Unplugged")).font(Theme.md()).foregroundStyle(Theme.ink2).lineLimit(1)
                if b.onAC, let t = b.timeLine { Text(t).font(Theme.sm()).foregroundStyle(Theme.ink3) }
            }
            Spacer()
            if b.onAC, b.slowCharger, let w = b.adapterWatts {
                Label("Slow charger (\(w) W)", systemImage: "tortoise.fill").font(Theme.sm(.semibold)).foregroundStyle(Theme.orange)
            } else if let name = b.adapterName, b.onAC {
                Text(name).font(Theme.sm()).foregroundStyle(Theme.ink3).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassTile(tint: b.charging ? color : nil, radius: 12))
    }
}

/// Tiny area graph of recent values.
struct Spark: View {
    var values: [Double]
    var color: Color
    var max: Double?
    var body: some View {
        GeometryReader { g in
            let top = max ?? Swift.max(values.max() ?? 1, 1)
            let n = Swift.max(values.count - 1, 1)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(n), y: g.size.height * (1 - CGFloat(Swift.min(v / top, 1))))
            }
            ZStack {
                if pts.count > 1 {
                    Path { p in p.move(to: CGPoint(x: pts[0].x, y: g.size.height)); pts.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height)) }
                        .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(pts) }.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
            .animation(.easeOut(duration: 0.4), value: values)
        }
    }
}
