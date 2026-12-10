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
    @Published private(set) var cores: [Double] = []            // per-core load 0…1
    @Published private(set) var memApp: Double = 0
    @Published private(set) var memWired: Double = 0
    @Published private(set) var memCompressed: Double = 0
    @Published private(set) var pressure: Int = 1               // 1 normal, 2 warning, 4 critical
    struct AppUse: Identifiable, Equatable { let id: String; let name: String; let cpu: Double; let mem: Double; let pid: pid_t; let bundle: URL?; var ram: Double = 0 }
    @Published private(set) var topApps: [AppUse] = []
    /// The biggest memory users, apps and background processes alike (Activity Monitor's "Memory" column).
    @Published private(set) var topMemory: [AppUse] = []
    private var tick = 0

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
        if let (c, per) = Self.cpuUsage(&lastTicks) { cpu = c; cores = per; push(&cpuHistory, c) }
        if let m = Self.memory() {
            memApp = m.app; memWired = m.wired; memCompressed = m.compressed
            memUsed = m.app + m.wired + m.compressed; push(&memHistory, memUsed / memTotal)
        }
        var level: Int32 = 1; var sz = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &sz, nil, 0) == 0 { pressure = Int(level) }
        tick += 1
        if tick % 2 == 1 { Self.readTopApps { [weak self] list, mem in self?.topApps = list; self?.topMemory = mem } }   // every 3 s
        let (rx, tx) = Self.networkBytes()
        let now = Date()
        if let (prx, ptx, t) = lastNet {
            let dt = max(now.timeIntervalSince(t), 0.1)
            down = Double(rx &- prx) / dt; up = Double(tx &- ptx) / dt
            push(&netHistory, down)
        }
        lastNet = (rx, tx, now)
        HealthCache.shared.refreshIfNeeded()
        battery = BatteryInfo.read()
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v); if a.count > Self.historyLength { a.removeFirst(a.count - Self.historyLength) }
    }

    // CPU: busy share of all cores since the last sample.
    private static func cpuUsage(_ last: inout [UInt32]?) -> (Double, [Double])? {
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
        var per: [Double] = []
        for i in 0..<Int(count) {
            let b = i * Int(CPU_STATE_MAX)
            let d = (0..<Int(CPU_STATE_MAX)).map { UInt64(ticks[b + $0] &- prev[b + $0]) }
            let cb = d[Int(CPU_STATE_USER)] + d[Int(CPU_STATE_SYSTEM)] + d[Int(CPU_STATE_NICE)], ct = d.reduce(0, +)
            busy += cb; total += ct
            per.append(ct > 0 ? Double(cb) / Double(ct) : 0)
        }
        return total > 0 ? (Double(busy) / Double(total), per) : nil
    }

    // Memory like Activity Monitor: app + wired + compressed.
    private static func memory() -> (app: Double, wired: Double, compressed: Double)? {
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size) }
        }
        guard r == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size)
        return ((Double(stats.internal_page_count) - Double(stats.purgeable_count)) * page,
                Double(stats.wire_count) * page, Double(stats.compressor_page_count) * page)
    }

    /// Apps using the most CPU, with helper processes counted towards their app (one `ps` call, off the main thread).
    /// Physical footprint of a process: what Activity Monitor calls Memory (includes compressed memory, unlike RSS).
    private static func footprint(_ pid: pid_t) -> Double? {
        var info = rusage_info_v2()
        let r = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        return r == 0 ? Double(info.ri_phys_footprint) : nil
    }

    /// Friendlier names for background processes that commonly use lots of memory.
    private static func friendly(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("virtualization.virtualmachine") || n.contains("virtualmachine") { return "Virtual machine" }
        if n == "windowserver" { return "WindowServer (display)" }
        if n == "kernel_task" { return "macOS kernel" }
        if n.hasPrefix("mds") || n == "mdworker_shared" { return "Spotlight indexing" }
        if n == "photoanalysisd" || n == "mediaanalysisd" { return "Photos analysis" }
        return name
    }

    static func readTopApps(_ done: @escaping ([AppUse], [AppUse]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/ps")
            p.arguments = ["-Axo", "pid=,pcpu=,rss=,comm="]
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            var agg: [String: (cpu: Double, mem: Double, pid: pid_t, url: URL?, app: Bool, ram: Double)] = [:]
            let cores = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
            for line in (String(data: data, encoding: .utf8) ?? "").split(separator: "\n") {
                let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard f.count == 4, let pid = pid_t(f[0]), let cpu = Double(f[1]), let rss = Double(f[2]) else { continue }
                let path = String(f[3])
                let mem = footprint(pid) ?? rss * 1024
                let key: String, url: URL?, isApp: Bool
                if let r = path.range(of: ".app/") {          // an app, its helpers counted with it
                    key = String(path[..<r.lowerBound]) + ".app"; url = URL(fileURLWithPath: key); isApp = true
                } else {                                      // a background process: counted on its own
                    key = (path as NSString).lastPathComponent; url = nil; isApp = false
                }
                var e = agg[key] ?? (0, 0, pid, url, isApp, 0)
                e.cpu += cpu / cores          // ps gives % of one core: make it % of the whole Mac
                e.mem += mem; e.ram += rss * 1024
                if isApp && !path.contains("Helper") { e.pid = pid }
                agg[key] = e
            }
            let all = agg.map { k, v in
                AppUse(id: k, name: v.app ? (k as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") : friendly(k),
                       cpu: v.cpu, mem: v.mem, pid: v.pid, bundle: v.url, ram: v.ram)
            }
            .filter { !$0.name.hasPrefix("NotchIsland") }
            let cpu = all.filter { $0.bundle != nil }.sorted { $0.cpu > $1.cpu }
            let mem = all.sorted { $0.mem > $1.mem }
            DispatchQueue.main.async { done(Array(cpu.prefix(4)), Array(mem.prefix(5))) }
        }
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
    var drawWatts: Double?         // power the Mac is using from the battery
    var cycles: Int?
    var health: Int?               // % of the original capacity
    var temperature: Double?       // °C
    var magSafe = false            // power is coming in through the MagSafe port
    var appleCharger = false
    var condition: String?         // "Normal" / "Service Recommended" (from System Information)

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
            b.appleCharger = (ad["Manufacturer"] as? String)?.hasPrefix("Apple") ?? false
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
                if !b.onAC, w < -0.3 { b.drawWatts = -w }
            }
            b.cycles = prop("CycleCount") as? Int
            // Fallback health if System Information hasn't answered yet: nominal vs. design capacity.
            let data = prop("BatteryData") as? [String: Any]
            let nominal = (data?["NominalChargeCapacity"] as? Int) ?? (prop("NominalChargeCapacity") as? Int) ?? (data?["AppleRawMaxCapacity"] as? Int)
            let design = (data?["DesignCapacity"] as? Int) ?? (prop("DesignCapacity") as? Int)
            if let n = nominal, let d = design, d > 0 { b.health = min(100, Int((Double(n) / Double(d) * 100).rounded())) }
            if let t = prop("Temperature") as? Int { b.temperature = Double(t) / 100 }
            if b.onAC, !b.charging, b.percent < 100,
               let cd = prop("ChargerData") as? [String: Any], let reason = cd["NotChargingReason"] as? Int, reason != 0 {
                b.notChargingReason = reason & 0x80 != 0 ? "Optimised charging" : (reason & 0x4 != 0 ? "Too warm" : "Paused by macOS")
            }
        }
        if b.onAC { b.magSafe = Self.magSafeConnected() }
        // Apple's own figures (same as System Settings › Battery › Battery Health), refreshed in the background.
        if let h = HealthCache.shared.maxCapacity { b.health = h }
        b.condition = HealthCache.shared.condition
        if let c = HealthCache.shared.cycles { b.cycles = c }
        return b
    }

    /// Is the MagSafe 3 port the one supplying power?
    private static func magSafeConnected() -> Bool {
        let match: [String: Any] = ["IOPropertyMatch": ["PortTypeDescription": "MagSafe 3"]]
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match as CFDictionary, &it) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(it) }
        var found = false
        while case let svc = IOIteratorNext(it), svc != 0 {
            if let v = IORegistryEntryCreateCFProperty(svc, "ConnectionActive" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool, v { found = true }
            IOObjectRelease(svc)
        }
        return found
    }

    /// Weaker than ~60 W on a laptop charges slowly.
    var slowCharger: Bool { (adapterWatts ?? 999) < 45 }

    /// "30 W Apple charger · MagSafe" / "96 W USB-C charger".
    var chargerTitle: String {
        let w = adapterWatts.map { "\($0) W " } ?? ""
        let brand = appleCharger ? "Apple " : ""
        return "\(w)\(brand)charger · \(magSafe ? "MagSafe" : "USB-C")"
    }

    var chargerLine: String? {
        guard onAC else { return nil }
        var parts: [String] = []
        parts.append(adapterWatts != nil ? chargerTitle : "On power")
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
    @AppStorage("systemView") private var mode = SystemView.solar.rawValue

    var body: some View {
        ZStack(alignment: .topTrailing) {
            let plugged = m.battery.present && m.battery.onAC
            switch SystemView(rawValue: mode) ?? .solar {
            case .solar: SolarScene().transition(.opacity)
            case .weather: WeatherScene().transition(.opacity)
            case .charging:
                // Unplugged while on Charging: show Solar instead (the choice comes back when you plug in).
                if plugged { ChargingScene().transition(.opacity) } else { SolarScene().transition(.opacity) }
            }
            SystemSwitcher(mode: $mode, plugged: plugged).padding(.top, 6).padding(.trailing, 8)
        }
        .animation(.easeInOut(duration: 0.6), value: m.battery.onAC)
        .onAppear { m.watch() }
        .onDisappear { m.unwatch() }
    }

    private var details: some View {
        VStack(spacing: 8) {
            batteryHero
            HStack(alignment: .top, spacing: 8) {
                cpuTile.frame(width: 136)
                memTile.frame(width: 136)
                netTile.frame(width: 136)
                appsTile.frame(maxWidth: .infinity)
            }
            .frame(height: 104)
        }
    }

    // MARK: Battery hero

    private var batteryColor: Color {
        let b = m.battery
        if b.onAC { return b.slowCharger ? Theme.orange : Theme.green }
        return b.percent <= 20 ? Theme.red : (b.percent <= 40 ? Theme.orange : Theme.green)
    }

    private var batteryHero: some View {
        let b = m.battery, color = batteryColor
        return HStack(spacing: 14) {
            LiquidBattery(level: Double(b.percent) / 100, color: color, charging: b.charging)
                .frame(width: 84, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(b.present ? "\(b.percent)%" : "No battery").font(.system(size: 22 * Appearance.shared.textScale, weight: .bold)).monospacedDigit()
                        .contentTransition(.numericText()).animation(.easeOut, value: b.percent)
                    Text(b.charging ? "Charging" : (b.onAC ? (b.percent >= 99 ? "Full" : "On power") : "On battery"))
                        .font(Theme.md(.semibold)).foregroundStyle(color)
                    if let t = b.timeLine { Text(b.charging ? t.replacingOccurrences(of: "Full in", with: "full in") : t).font(Theme.sm()).foregroundStyle(Theme.ink2) }
                    Spacer(minLength: 0)
                    if b.onAC, b.slowCharger, let w = b.adapterWatts {
                        Label("Slow charger · \(w) W", systemImage: "tortoise.fill").font(Theme.sm(.semibold)).foregroundStyle(Theme.orange)
                    }
                }
                // power flow
                HStack(spacing: 8) {
                    if b.onAC {
                        Label(b.chargerTitle, systemImage: b.magSafe ? "bolt.horizontal.circle.fill" : "powerplug.portrait.fill")
                        FlowLine(color: color, active: b.charging)
                        Text(b.chargingWatts.map { "\(Int($0.rounded())) W in" } ?? (b.notChargingReason ?? (b.percent >= 99 ? "Full" : "Not charging")))
                            .font(Theme.sm(.semibold)).foregroundStyle(Theme.ink)
                        FlowLine(color: color, active: b.charging)
                        Label("Battery", systemImage: "battery.100.bolt")
                    } else {
                        Label("Battery", systemImage: "battery.75")
                        FlowLine(color: color, active: true)
                        Text(b.drawWatts.map { String(format: "%.1f W", $0) } ?? "…").font(Theme.sm(.semibold)).foregroundStyle(Theme.ink)
                        FlowLine(color: color, active: true)
                        Label("Mac", systemImage: "laptopcomputer")
                    }
                }
                .font(Theme.sm()).foregroundStyle(Theme.ink2).labelStyle(.titleAndIcon)
                HStack(spacing: 6) {
                    if let h = b.health {
                        chip("heart.fill", "Health \(h)%" + (b.condition.map { " · \($0)" } ?? ""), h < 80 ? Theme.orange : Theme.red.opacity(0.9))
                    }
                    if let c = b.cycles { chip("arrow.triangle.2.circlepath", "\(c) cycles", Color(red: 0.35, green: 0.78, blue: 0.98)) }
                    if let r = b.notChargingReason { chip("shield.lefthalf.filled", r, Theme.green) }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassTile(tint: b.charging || (!b.onAC && b.percent <= 20) ? color : nil, radius: 12))
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: b.onAC)
    }

    // MARK: Tiles

    private func header(_ icon: String, _ t: String, _ c: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(c)
            Text(t.uppercased()).font(.system(size: 9.5, weight: .semibold)).kerning(0.6).foregroundStyle(Theme.ink3)
        }
    }
    private func value(_ t: String) -> some View {
        Text(t).font(.system(size: 17 * Appearance.shared.textScale, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            .contentTransition(.numericText()).animation(.easeOut(duration: 0.3), value: t)
    }
    private func tile<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) { c() }
            .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(GlassTile(tint: nil, radius: 10))
    }

    private var cpuTile: some View {
        let blue = Color(red: 0.35, green: 0.78, blue: 0.98)
        return tile {
            header("cpu", "CPU", blue)
            value(String(format: "%.0f%%", m.cpu * 100))
            Text("\(m.cores.count) cores").font(Theme.sm()).foregroundStyle(Theme.ink2)
            Spacer(minLength: 2)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(m.cores.enumerated()), id: \.offset) { _, c in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(LinearGradient(colors: [c > 0.75 ? Theme.orange : blue, (c > 0.75 ? Theme.orange : blue).opacity(0.35)], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(2, 26 * c))
                }
            }
            .frame(height: 26, alignment: .bottom)
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: m.cores)
        }
    }

    private var memTile: some View {
        let t = m.memTotal
        let pc: (String, Color) = m.pressure >= 4 ? ("critical", Theme.red) : (m.pressure >= 2 ? ("high", Theme.orange) : ("normal", Theme.green))
        return tile {
            header("memorychip", "Memory", pc.1)
            value(Fmt.bytes(m.memUsed))
            (Text("of \(Fmt.bytes(t)) · ") + Text(pc.0).foregroundStyle(pc.1)).font(Theme.sm()).foregroundStyle(Theme.ink2)
            Spacer(minLength: 2)
            GeometryReader { g in
                HStack(spacing: 1) {
                    Rectangle().fill(Theme.orange).frame(width: g.size.width * m.memApp / t)
                    Rectangle().fill(Color(red: 0.75, green: 0.35, blue: 0.95)).frame(width: g.size.width * m.memWired / t)
                    Rectangle().fill(Color(red: 0.35, green: 0.78, blue: 0.98)).frame(width: g.size.width * m.memCompressed / t)
                    Rectangle().fill(Color.white.opacity(0.1))
                }
                .clipShape(Capsule())
                .animation(.easeOut(duration: 0.5), value: m.memUsed)
            }
            .frame(height: 7)
            Text("apps · wired · compressed").font(.system(size: 9)).foregroundStyle(Theme.ink3)
        }
    }

    private var netTile: some View {
        let purple = Color(red: 0.75, green: 0.35, blue: 0.95)
        return tile {
            header("arrow.up.arrow.down", "Network", purple)
            value("↓ " + Fmt.rate(m.down))
            Text("↑ " + Fmt.rate(m.up)).font(Theme.sm()).foregroundStyle(Theme.ink2)
            Spacer(minLength: 2)
            Spark(values: m.netHistory, color: purple, max: nil).frame(height: 26)
        }
    }

    private var appsTile: some View {
        tile {
            header("flame.fill", "Top apps", Theme.orange)
            if m.topApps.isEmpty {
                Text("Measuring…").font(Theme.sm()).foregroundStyle(Theme.ink3).padding(.top, 4)
            }
            ForEach(m.topApps.prefix(3)) { a in AppUseRow(app: a) }
        }
    }

    private func chip(_ icon: String, _ text: String, _ color: Color? = nil) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color ?? Theme.ink2)
            Text(text).font(.system(size: 11.5 * Appearance.shared.textScale, weight: .semibold)).foregroundStyle(Theme.ink)
        }
        .lineLimit(1)
        .padding(.horizontal, 8).frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.28)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
    }
}

/// A top-app row: icon, name, CPU bar and %, Quit on hover.
struct AppUseRow: View {
    let app: SystemMonitor.AppUse
    @State private var hover = false
    var body: some View {
        HStack(spacing: 6) {
            Group {
                if let u = app.bundle { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable() }
                else { RoundedRectangle(cornerRadius: 3).fill(Theme.btnSec) }
            }
            .frame(width: 15, height: 15)
            Text(app.name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 2)
            if hover {
                Button("Quit") {
                    NSRunningApplication(processIdentifier: app.pid)?.terminate()
                    Haptics.tick()
                }
                .buttonStyle(.plain).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.red)
            } else {
                Text(String(format: "%.0f%%", app.cpu)).font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(app.cpu > 60 ? Theme.orange : Theme.ink2)
            }
        }
        .frame(height: 19)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help("\(app.name): \(Int(app.cpu))% CPU · \(Fmt.bytes(app.mem))")
    }
}

/// A short animated line that shows power moving from left to right.
struct FlowLine: View {
    var color: Color
    var active: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let p = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    if active {
                        Capsule().fill(LinearGradient(colors: [.clear, color, .clear], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * 0.45)
                            .offset(x: g.size.width * (CGFloat(p) * 1.45 - 0.45))
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(minWidth: 24, maxWidth: 70).frame(height: 2.5)
    }
}

/// A battery drawn as a glass shell filled with moving liquid; sparks flow in while charging.
struct LiquidBattery: View {
    var level: Double
    var color: Color
    var charging: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                let w = g.size.width - 5, h = g.size.height
                ZStack(alignment: .leading) {
                    // liquid
                    Wave(level: level, phase: t * (charging ? 3 : 1.2), amp: charging ? 2.2 : 1.2)
                        .fill(LinearGradient(colors: [color.opacity(0.95), color.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                        .frame(width: w, height: h)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    // shine
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                        .frame(width: w, height: h)
                    RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1.2)
                        .frame(width: w, height: h)
                    // terminal
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.white.opacity(0.35))
                        .frame(width: 3, height: h * 0.36).offset(x: w + 1.5)
                    if charging {
                        ForEach(0..<3, id: \.self) { i in
                            let p = fmod(t * 0.9 + Double(i) / 3, 1)
                            Image(systemName: "bolt.fill").font(.system(size: 9, weight: .black)).foregroundStyle(.white)
                                .opacity(sin(p * .pi)).scaleEffect(0.7 + p * 0.5)
                                .offset(x: w * CGFloat(p) - 4, y: CGFloat(sin(p * 6 + Double(i))) * 3)
                        }
                    }
                }
            }
        }
    }
}

/// Horizontal fill with a wavy right edge (battery level from left to right).
struct Wave: Shape {
    var level: Double
    var phase: Double
    var amp: CGFloat
    var animatableData: Double { get { level } set { level = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let x0 = r.width * CGFloat(min(max(level, 0.04), 1))
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: x0, y: 0))
        let steps = 24
        for i in 0...steps {
            let y = r.height * CGFloat(i) / CGFloat(steps)
            let x = x0 + CGFloat(sin(Double(i) / Double(steps) * .pi * 2 + phase)) * (level >= 0.99 ? 0 : amp)
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addLine(to: CGPoint(x: 0, y: r.height))
        p.closeSubpath()
        return p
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


/// Battery health exactly as System Settings shows it, read from System Information every 10 minutes (off the main thread).
final class HealthCache {
    static let shared = HealthCache()
    private(set) var maxCapacity: Int?
    private(set) var condition: String?
    private(set) var cycles: Int?
    private var last = Date.distantPast

    private init() { refresh() }

    func refreshIfNeeded() { if Date().timeIntervalSince(last) > 600 { refresh() } }

    private func refresh() {
        last = Date()
        DispatchQueue.global(qos: .background).async {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPPowerDataType", "-json"]
            let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = root["SPPowerDataType"] as? [[String: Any]] else { return }
            for item in items {
                guard let h = item["sppower_battery_health_info"] as? [String: Any] else { continue }
                let maxCap = (h["sppower_battery_health_maximum_capacity"] as? String).flatMap { Int($0.replacingOccurrences(of: "%", with: "")) }
                let cond = h["sppower_battery_health"] as? String
                let cyc = h["sppower_battery_cycle_count"] as? Int
                DispatchQueue.main.async {
                    self.maxCapacity = maxCap ?? self.maxCapacity
                    self.condition = cond.map { $0 == "Good" ? "Normal" : $0 } ?? self.condition
                    self.cycles = cyc ?? self.cycles
                }
            }
        }
    }
}
