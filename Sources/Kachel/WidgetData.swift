import AppKit
import Darwin
import IOKit
import IOKit.ps
import SystemConfiguration

/// The busiest processes, for the CPU and memory details: like Activity
/// Monitor's lists, but only your own processes (others' need admin rights).
final class ProcessSampler {
    struct Item: Identifiable, Equatable {
        var id: pid_t { pid }
        var pid: pid_t
        var name: String
        /// Percent of one core, like Activity Monitor (can pass 100).
        var cpu: Double
        /// Bytes, Activity Monitor's "Memory" (the footprint).
        var memory: UInt64
        /// The app it belongs to, for its icon.
        var appPath: String?
    }

    private var last: [pid_t: (time: UInt64, at: UInt64)] = [:]
    private var names: [pid_t: (name: String, app: String?)] = [:]

    /// Every process of yours, with CPU since the last call (0 the first time).
    func sample() -> [Item] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 32)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let now = mach_absolute_time()
        var items: [Item] = []
        var seen: [pid_t: (time: UInt64, at: UInt64)] = [:]
        for pid in pids.prefix(Int(max(0, count))) where pid > 0 {
            var info = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard r == 0 else { continue }                     // not yours, or gone
            let time = info.ri_user_time + info.ri_system_time   // in Mach time units
            seen[pid] = (time, now)
            var cpu = 0.0
            if let before = last[pid], now > before.at, time >= before.time {
                cpu = Double(time - before.time) / Double(now - before.at) * 100
            }
            let (name, app) = nameAndApp(pid)
            items.append(Item(pid: pid, name: name, cpu: cpu, memory: info.ri_phys_footprint, appPath: app))
        }
        last = seen
        names = names.filter { seen[$0.key] != nil }
        return items
    }

    static func top(_ items: [Item], by key: KeyPath<Item, Double>, _ n: Int = 5) -> [Item] {
        Array(items.sorted { $0[keyPath: key] > $1[keyPath: key] }.prefix(n))
    }

    static func topMemory(_ items: [Item], _ n: Int = 5) -> [Item] {
        Array(items.sorted { $0.memory > $1.memory }.prefix(n))
    }

    /// An app's own name ("Safari"), else the program's ("Google Chrome
    /// Helper (Renderer)"), and the .app it lives in.
    private func nameAndApp(_ pid: pid_t) -> (String, String?) {
        if let known = names[pid] { return known }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        let path = len > 0 ? String(cString: buf) : ""
        var name = (path as NSString).lastPathComponent
        if let app = NSRunningApplication(processIdentifier: pid), let n = app.localizedName { name = n }
        if name.isEmpty {
            var short = [CChar](repeating: 0, count: 64)
            proc_name(pid, &short, UInt32(short.count))
            name = String(cString: short)
        }
        let app = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
        names[pid] = (name, app)
        return (name, app)
    }
}

/// How busy memory is, as Activity Monitor's "Memory Pressure" puts it.
enum MemoryDetails {
    enum Pressure: String { case normal = "Normal", warning = "Elevated", critical = "Critical" }

    static func pressure() -> Pressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return level >= 4 ? .critical : level >= 2 ? .warning : .normal
    }

    /// Swap in use, in bytes.
    static func swapUsed() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return usage.xsu_used
    }
}

/// The connection the Mac uses now: its name ("Wi-Fi"), address and router.
enum NetworkDetails {
    struct Snapshot: Equatable {
        var interface: String          // "en0"
        var name: String               // "Wi-Fi"
        var address: String?
        var router: String?
    }

    static func current() -> Snapshot? {
        guard let store = SCDynamicStoreCreate(nil, "Kachel" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = global["PrimaryInterface"] as? String else { return nil }
        var name = interface
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],
           let i = all.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == interface }),
           let n = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? {
            name = n
        }
        return Snapshot(interface: interface, name: name, address: ipv4(of: interface), router: global["Router"] as? String)
    }

    private static func ipv4(of interface: String) -> String? {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return nil }
        defer { freeifaddrs(ifap) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard String(cString: p.pointee.ifa_name) == interface, let a = p.pointee.ifa_addr,
                  a.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}

extension Battery {
    /// Everything the battery's details show.
    struct Details: Equatable {
        var percent: Int
        var charging: Bool
        var onPower: Bool
        /// Minutes until empty or full; nil while macOS is still working it out.
        var minutesLeft: Int?
        var health: String?            // "Good", "Service Recommended"
        var maximumCapacity: Int?      // percent of what it had when new
        var cycles: Int?
        var adapterWatts: Int?
        var lowPowerMode: Bool
    }

    static func details() -> Details? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onPower = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = (charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int
            var out = Details(percent: current * 100 / max, charging: charging, onPower: onPower,
                              minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil },
                              health: d[kIOPSBatteryHealthKey] as? String,
                              lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
            let smart = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            if smart != 0 {
                defer { IOObjectRelease(smart) }
                func int(_ key: String) -> Int? {
                    IORegistryEntryCreateCFProperty(smart, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
                }
                out.cycles = int("CycleCount")
                if let design = int("DesignCapacity"), design > 0,
                   let full = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity") {
                    out.maximumCapacity = Swift.min(100, full * 100 / design)
                }
            }
            if onPower, let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
                out.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
            }
            return out
        }
        return nil
    }
}

/// The disks: free space like Finder counts it (purgeable space is free).
enum Disks {
    struct Volume: Identifiable, Equatable {
        var id: URL { url }
        var url: URL
        var name: String
        var total: Int64
        var free: Int64
        var isStartup: Bool
        var isInternal: Bool
        var ejectable: Bool
        var used: Double { total > 0 ? Double(total - free) / Double(total) : 0 }
    }

    private static let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsRootFileSystemKey,
        .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsBrowsableKey, .volumeIsLocalKey]

    /// The disks Finder shows: the startup disk first.
    static func volumes() -> [Volume] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap(volume).sorted { a, b in a.isStartup != b.isStartup ? a.isStartup : a.name < b.name }
    }

    static func startup() -> Volume? { volume(URL(fileURLWithPath: "/")) }

    private static func volume(_ url: URL) -> Volume? {
        guard let v = try? url.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable != false,
              let total = v.volumeTotalCapacity, total > 0 else { return nil }
        let free = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
        return Volume(url: url, name: v.volumeLocalizedName ?? url.lastPathComponent, total: Int64(total), free: free,
                      isStartup: v.volumeIsRootFileSystem == true, isInternal: v.volumeIsInternal == true,
                      ejectable: v.volumeIsEjectable == true || v.volumeIsRemovable == true)
    }

    /// "245 GB", counted like Finder (1 GB = 1000³ bytes); whole numbers
    /// from 10 GB on, as decimals there only jiggle.
    static func size(_ b: Int64) -> String {
        let gb = Double(b) / 1e9
        if gb >= 1000 { return String(format: "%.1f TB", gb / 1000) }
        if gb >= 10 { return "\(Int(gb.rounded())) GB" }
        return ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    static func eject(_ v: Volume) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: v.url)
        Log.info("disk: ejected \(v.name)")
    }
}
