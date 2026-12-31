import Foundation
import AppKit
import IOKit
import Darwin

struct ProcessUsage: Identifiable {
    var id: String { path ?? name }
    let name: String
    let value: String
    let icon: NSImage?
    var path: String? = nil
    var rawValue: Double = 0
}

struct CleanableTarget: Identifiable {
    let id: String
    let labelID: String
    let labelEN: String
    let path: String
    let bytes: UInt64
    let defaultSelected: Bool
}

struct SystemStorageBreakdown {
    var osBytes: UInt64 = 0
    var prebootRecoveryBytes: UInt64 = 0
    var vmSwapBytes: UInt64 = 0
}

struct HardwareInfo {
    var modelName: String = "Mac"
    var osVersion: String = "macOS"
    var chipName: String = "Apple Silicon"
    var totalCores: Int = 0
    var perfCores: Int = 0
    var effCores: Int = 0
    var memoryGB: Int = 0
    var diskName: String = "Macintosh HD"
    var diskCapacityGB: Double = 0
}

struct SystemMetrics {

    var avgTemp: Double = 0
    var cpuTemp: Double = 0
    var cpuPCoreTemp: Double = 0
    var cpuECoreTemp: Double = 0
    var gpuTemp: Double = 0
    var socTemp: Double = 0
    var aneTemp: Double = 0
    var ispTemp: Double = 0
    var ssdTemp: Double = 0
    var batteryTemp: Double = 0
    var pmuTemp: Double = 0

    var cpuTotal: Double = 0
    var cpuUser: Double = 0
    var cpuSystem: Double = 0

    var gpuUsage: Double = 0
    var gpuRenderer: Double = 0
    var gpuTiler: Double = 0

    var ramUsedBytes: UInt64 = 0
    var ramAppBytes: UInt64 = 0
    var ramWiredBytes: UInt64 = 0
    var ramCompressedBytes: UInt64 = 0
    var ramTotalBytes: UInt64 = 0
    var ramPercent: Double = 0
    var swapUsedBytes: UInt64 = 0
    var swapTotalBytes: UInt64 = 0

    var diskTotalBytes: UInt64 = 0
    var diskUsedBytes: UInt64 = 0
    var diskFreeBytes: UInt64 = 0
    var diskPureFreeBytes: UInt64 = 0

    var netUploadBps: Double = 0
    var netDownloadBps: Double = 0
    var netTotalUpBytes: UInt64 = 0
    var netTotalDownBytes: UInt64 = 0
    var netInterface: String = "-"
    var netLocalIP: String = "-"
}

final class SystemMonitor {

    private var prevUser: UInt64 = 0
    private var prevSystem: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var hasPrevCPU = false

    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTime: TimeInterval = 0
    private var sessionNetIn: UInt64 = 0
    private var sessionNetOut: UInt64 = 0
    private var hasPrevNet = false

    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (UnsafeMutableRawPointer, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (UnsafeMutableRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloatValueFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

    private var ioKitHandle: UnsafeMutableRawPointer?
    private var hidClient: UnsafeMutableRawPointer?
    private var copyServicesFn: CopyServicesFn?
    private var copyPropertyFn: CopyPropertyFn?
    private var copyEventFn: CopyEventFn?
    private var getFloatFn: GetFloatValueFn?

    let hardwareInfo: HardwareInfo

    init() {
        self.hardwareInfo = SystemMonitor.readHardwareInfo()
        setupHIDThermalClient()
        _ = readCPU()
        _ = readNetwork()
    }

    private static func sysctlString(_ name: String) -> String {
        var size: Int = 0
        sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname(name, &buf, &size, nil, 0)
        return String(cString: buf)
    }

    private static func sysctlInt(_ name: String) -> Int {
        var val: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &val, &size, nil, 0) == 0 {
            return Int(val)
        }
        return 0
    }

    private static func readHardwareInfo() -> HardwareInfo {
        var info = HardwareInfo()
        let rawModel = sysctlString("hw.model")
        let chip = sysctlString("machdep.cpu.brand_string")
        info.chipName = chip.isEmpty ? "Apple Silicon" : chip

        if rawModel.hasPrefix("MacBookAir") {
            info.modelName = "MacBook Air (\(info.chipName))"
        } else if rawModel.hasPrefix("MacBookPro") {
            info.modelName = "MacBook Pro (\(info.chipName))"
        } else if rawModel.hasPrefix("Macmini") {
            info.modelName = "Mac mini (\(info.chipName))"
        } else if rawModel.hasPrefix("iMac") {
            info.modelName = "iMac (\(info.chipName))"
        } else if rawModel.hasPrefix("MacStudio") {
            info.modelName = "Mac Studio (\(info.chipName))"
        } else {
            info.modelName = rawModel.isEmpty ? "Mac (\(info.chipName))" : "\(rawModel) (\(info.chipName))"
        }

        let v = ProcessInfo.processInfo.operatingSystemVersion
        info.osVersion = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        info.totalCores = ProcessInfo.processInfo.processorCount
        info.perfCores = sysctlInt("hw.perflevel0.physicalcpu")
        info.effCores = sysctlInt("hw.perflevel1.physicalcpu")
        info.memoryGB = Int(round(Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0))
        info.diskName = FileManager.default.displayName(atPath: "/")

        let dataURL = URL(fileURLWithPath: "/System/Volumes/Data")
        if let vals = try? dataURL.resourceValues(forKeys: [.volumeTotalCapacityKey]),
           let cap = vals.volumeTotalCapacity {
            info.diskCapacityGB = Double(cap) / 1_000_000_000.0
        }
        return info
    }

    deinit {
        if let client = hidClient {
            Unmanaged<AnyObject>.fromOpaque(client).release()
        }
        if let handle = ioKitHandle {
            dlclose(handle)
        }
    }

    private func setupHIDThermalClient() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return }
        ioKitHandle = handle

        guard
            let createSym = dlsym(handle, "IOHIDEventSystemClientCreate"),
            let matchSym = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
            let servicesSym = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
            let propSym = dlsym(handle, "IOHIDServiceClientCopyProperty"),
            let eventSym = dlsym(handle, "IOHIDServiceClientCopyEvent"),
            let floatSym = dlsym(handle, "IOHIDEventGetFloatValue")
        else { return }

        let createClient = unsafeBitCast(createSym, to: CreateClientFn.self)
        let setMatching = unsafeBitCast(matchSym, to: SetMatchingFn.self)
        copyServicesFn = unsafeBitCast(servicesSym, to: CopyServicesFn.self)
        copyPropertyFn = unsafeBitCast(propSym, to: CopyPropertyFn.self)
        copyEventFn = unsafeBitCast(eventSym, to: CopyEventFn.self)
        getFloatFn = unsafeBitCast(floatSym, to: GetFloatValueFn.self)

        if let client = createClient(kCFAllocatorDefault) {
            let match: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]
            setMatching(client, match as CFDictionary)
            hidClient = client
        }
    }

    func sample() -> SystemMetrics {
        var m = SystemMetrics()

        let cpu = readCPU()
        m.cpuTotal = cpu.total
        m.cpuUser = cpu.user
        m.cpuSystem = cpu.system

        let gpu = readGPU()
        m.gpuUsage = gpu.device
        m.gpuRenderer = gpu.renderer
        m.gpuTiler = gpu.tiler

        let ram = readRAM()
        m.ramUsedBytes = ram.used
        m.ramAppBytes = ram.app
        m.ramWiredBytes = ram.wired
        m.ramCompressedBytes = ram.compressed
        m.ramTotalBytes = ram.total
        m.ramPercent = ram.percent
        m.swapUsedBytes = ram.swapUsed
        m.swapTotalBytes = ram.swapTotal

        let disk = readDisk()
        m.diskTotalBytes = disk.total
        m.diskUsedBytes = disk.used
        m.diskFreeBytes = disk.available
        m.diskPureFreeBytes = disk.pureFree

        let temps = readTemperatures()
        m.avgTemp = temps.avg
        m.cpuTemp = temps.cpu
        m.cpuPCoreTemp = temps.cpuP
        m.cpuECoreTemp = temps.cpuE
        m.gpuTemp = temps.gpu
        m.socTemp = temps.soc
        m.aneTemp = temps.ane
        m.ispTemp = temps.isp
        m.ssdTemp = temps.ssd
        m.batteryTemp = temps.battery
        m.pmuTemp = temps.pmu

        let net = readNetwork()
        m.netUploadBps = net.upBps
        m.netDownloadBps = net.downBps
        m.netTotalUpBytes = net.totalUp
        m.netTotalDownBytes = net.totalDown
        m.netInterface = net.iface
        m.netLocalIP = net.ip

        return m
    }

    private func readNetwork() -> (upBps: Double, downBps: Double, totalUp: UInt64, totalDown: UInt64, iface: String, ip: String) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return (0, 0, sessionNetOut, sessionNetIn, "-", "-")
        }
        defer { freeifaddrs(firstAddr) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var activeIface = "-"
        var activeIP = "-"

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback, let namePtr = current.pointee.ifa_name {
                let name = String(cString: namePtr)

                if name.hasPrefix("en"), let addr = current.pointee.ifa_addr {
                    let family = Int32(addr.pointee.sa_family)
                    if family == AF_LINK, let dataPtr = current.pointee.ifa_data {
                        let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                        totalIn &+= UInt64(data.ifi_ibytes)
                        totalOut &+= UInt64(data.ifi_obytes)
                    } else if family == AF_INET && activeIP == "-" {
                        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                            activeIP = String(cString: hostname)
                            activeIface = name
                        }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }

        let now = Date().timeIntervalSinceReferenceDate
        defer {
            prevNetIn = totalIn
            prevNetOut = totalOut
            prevNetTime = now
            hasPrevNet = true
        }

        guard hasPrevNet else {
            return (0, 0, 0, 0, activeIface, activeIP)
        }

        let dt = max(0.2, now - prevNetTime)
        let dIn = totalIn >= prevNetIn ? (totalIn - prevNetIn) : 0
        let dOut = totalOut >= prevNetOut ? (totalOut - prevNetOut) : 0
        sessionNetIn &+= dIn
        sessionNetOut &+= dOut

        return (Double(dOut) / dt, Double(dIn) / dt, sessionNetOut, sessionNetIn, activeIface, activeIP)
    }

    private var cachedDiskItems: [ProcessUsage] = []
    private var lastDiskScanTime: TimeInterval = 0
    private let diskLock = NSLock()
    private var isDiskScanning = false
    private let cleanLock = NSLock()
    private var isCleaning = false

    private let iconCacheLock = NSLock()
    private var iconCache: [String: NSImage] = [:]

    private func resizedIcon(_ source: NSImage) -> NSImage {
        let targetSize = NSSize(width: 18, height: 18)
        let img = NSImage(size: targetSize, flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        return img
    }

    private func cachedIcon(forFile path: String) -> NSImage {
        iconCacheLock.lock()
        if let existing = iconCache[path] {
            iconCacheLock.unlock()
            return existing
        }
        iconCacheLock.unlock()
        let img = autoreleasepool {
            resizedIcon(NSWorkspace.shared.icon(forFile: path))
        }
        iconCacheLock.lock()
        if iconCache.count >= 40 { iconCache.removeAll() }
        iconCache[path] = img
        iconCacheLock.unlock()
        return img
    }

    func trimCaches() {
        iconCacheLock.lock()
        iconCache.removeAll()
        iconCacheLock.unlock()
    }

    private func runningAppsByPID() -> [Int32: (name: String, path: String?)] {
        var map: [Int32: (String, String?)] = [:]
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if let name = app.localizedName {
                map[pid] = (name, app.bundleURL?.path)
            }
        }
        return map
    }

    private func resolveAppInfo(pid: Int32, fallbackName: String, runningMap: [Int32: (name: String, path: String?)]) -> (name: String, icon: NSImage?) {
        if let found = runningMap[pid] {
            let icon = found.path.map { cachedIcon(forFile: $0) }
            return (found.name, icon)
        }
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
        if len > 0 {
            let fullPath = String(cString: pathBuf)
            if let range = fullPath.range(of: ".app/") {
                let appPath = String(fullPath[..<range.upperBound].dropLast())
                let icon = cachedIcon(forFile: appPath)
                let bundleName = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
                return (bundleName, icon)
            }
        }
        return (fallbackName, nil)
    }

    func readTopCPU() -> [ProcessUsage] {
        guard let output = runQuickCommand("/bin/ps", ["-Aceo", "pid,pcpu,comm", "-r"]) else { return [] }
        let runningMap = runningAppsByPID()
        let cores = Double(max(1, hardwareInfo.totalCores))
        var agg: [String: (val: Double, icon: NSImage?)] = [:]
        for line in output.split(separator: "\n").dropFirst() {
            let parts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 3,
                  let pid = Int32(parts[0]),
                  let rawPct = Double(String(parts[1]).replacingOccurrences(of: ",", with: ".")),
                  rawPct > 0.0 else { continue }
            let pct = rawPct / cores
            guard pct >= 0.05 else { continue }
            let rawName = String(parts[2])
            let resolved = resolveAppInfo(pid: pid, fallbackName: rawName, runningMap: runningMap)
            let cur = agg[resolved.name]
            agg[resolved.name] = ((cur?.val ?? 0) + pct, cur?.icon ?? resolved.icon)
        }
        return agg.sorted { $0.value.val > $1.value.val }
            .map { ProcessUsage(name: $0.key, value: String(format: "%.1f%%", $0.value.val), icon: $0.value.icon, rawValue: $0.value.val) }
    }

    func readTopGPU() -> [ProcessUsage] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        let runningMap = runningAppsByPID()
        var agg: [String: (ns: UInt64, icon: NSImage?)] = [:]
        var accel = IOIteratorNext(iterator)
        while accel != 0 {
            defer {
                IOObjectRelease(accel)
                accel = IOIteratorNext(iterator)
            }
            var childIt: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accel, kIOServicePlane, &childIt) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(childIt) }

            var child = IOIteratorNext(childIt)
            while child != 0 {
                defer {
                    IOObjectRelease(child)
                    child = IOIteratorNext(childIt)
                }
                var props: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(child, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = props?.takeRetainedValue() as? [String: Any],
                      let creator = dict["IOUserClientCreator"] as? String,
                      let appUsage = dict["AppUsage"] as? [[String: Any]] else { continue }

                var totalNs: UInt64 = 0
                for entry in appUsage {
                    if let t = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value {
                        totalNs &+= t
                    }
                }
                guard totalNs > 0 else { continue }

                var pid: Int32 = 0
                var fallbackName = creator
                if let commaIdx = creator.firstIndex(of: ",") {
                    let pidPart = creator[..<commaIdx].replacingOccurrences(of: "pid", with: "").trimmingCharacters(in: .whitespaces)
                    pid = Int32(pidPart) ?? 0
                    fallbackName = String(creator[creator.index(after: commaIdx)...]).trimmingCharacters(in: .whitespaces)
                }

                let resolved: (name: String, icon: NSImage?) = pid > 0
                    ? resolveAppInfo(pid: pid, fallbackName: fallbackName, runningMap: runningMap)
                    : (name: fallbackName, icon: nil)
                let cur = agg[resolved.name]
                agg[resolved.name] = ((cur?.ns ?? 0) &+ totalNs, cur?.icon ?? resolved.icon)
            }
        }

        return agg.sorted { $0.value.ns > $1.value.ns }
            .map { item in
                let sec = Double(item.value.ns) / 1_000_000_000.0
                let val: String
                if sec >= 3600 { val = String(format: "%.1fh", sec / 3600.0) }
                else if sec >= 60 { val = String(format: "%.1fm", sec / 60.0) }
                else if sec >= 1 { val = String(format: "%.1fs", sec) }
                else { val = String(format: "%.0fms", sec * 1000.0) }
                return ProcessUsage(name: item.key, value: val, icon: item.value.icon, rawValue: sec)
            }
    }

    func readTopRAM() -> [ProcessUsage] {
        guard let output = runQuickCommand("/bin/ps", ["-Aceo", "pid,rss,comm"]) else { return [] }
        let runningMap = runningAppsByPID()
        var agg: [String: (val: UInt64, icon: NSImage?)] = [:]
        for line in output.split(separator: "\n").dropFirst() {
            let parts = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 3,
                  let pid = Int32(parts[0]),
                  let kb = UInt64(parts[1]) else { continue }
            var info = rusage_info_v4()
            let res = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rptr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rptr)
                }
            }
            let bytes: UInt64 = (res == 0) ? info.ri_phys_footprint : (kb * 1024)
            guard bytes >= 1_048_576 else { continue }
            let rawName = String(parts[2])
            let resolved = resolveAppInfo(pid: pid, fallbackName: rawName, runningMap: runningMap)
            let cur = agg[resolved.name]
            agg[resolved.name] = ((cur?.val ?? 0) + bytes, cur?.icon ?? resolved.icon)
        }
        return agg.sorted { $0.value.val > $1.value.val }
            .map { item in
                let mb = Double(item.value.val) / 1_048_576.0
                let val = mb >= 1024 ? String(format: "%.2f GB", mb / 1024.0) : String(format: "%.0f MB", mb)
                return ProcessUsage(name: item.key, value: val, icon: item.value.icon, rawValue: Double(item.value.val))
            }
    }

    private func readInstalledApplications() -> [(name: String, bytes: UInt64, path: String)] {
        var appPaths: [String] = []
        let fm = FileManager.default
        let homeApps = "\(fm.homeDirectoryForCurrentUser.path)/Applications"
        let skipNames: Set<String> = ["Utilities", ".localized"]
        for dir in ["/Applications", homeApps] {
            if let entries = try? fm.contentsOfDirectory(atPath: dir) {
                for name in entries where !name.hasPrefix(".") && !skipNames.contains(name) {
                    let full = "\(dir)/\(name)"
                    if name.hasSuffix(".app") {
                        appPaths.append(full)
                    } else {
                        var isDir: ObjCBool = false
                        if fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                            appPaths.append(full)
                        }
                    }
                }
            }
        }
        guard !appPaths.isEmpty else { return [] }

        var sizeByPath: [String: UInt64] = [:]
        var missingPaths: [String] = []

        if let mdOut = runQuickCommand("/usr/bin/mdls", ["-name", "kMDItemPhysicalSize", "-raw"] + appPaths) {
            let values = mdOut.components(separatedBy: "\0")
            for (idx, path) in appPaths.enumerated() {
                if idx < values.count,
                   let bytes = UInt64(values[idx].trimmingCharacters(in: .whitespacesAndNewlines)),
                   bytes >= 1_000_000 {
                    sizeByPath[path] = bytes
                } else {
                    missingPaths.append(path)
                }
            }
        } else {
            missingPaths = appPaths
        }

        if !missingPaths.isEmpty,
           let duOut = runQuickCommand("/usr/bin/du", ["-skL"] + missingPaths) {
            for line in duOut.split(separator: "\n") {
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\t" || $0 == " " })
                guard parts.count == 2, let kb = UInt64(parts[0]), kb > 0 else { continue }
                sizeByPath[String(parts[1])] = kb * 1024
            }
        }

        return appPaths.compactMap { path in
            guard let bytes = sizeByPath[path], bytes > 0 else { return nil }
            let displayName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            return (displayName, bytes, path)
        }
    }

    func readTopDisk(forceRefresh: Bool = false) -> [ProcessUsage] {
        let now = Date().timeIntervalSinceReferenceDate
        diskLock.lock()
        if !forceRefresh && !cachedDiskItems.isEmpty && (now - lastDiskScanTime) < 60.0 {
            let items = cachedDiskItems
            diskLock.unlock()
            return items
        }
        diskLock.unlock()

        let rawItems = readInstalledApplications()

        let sorted = rawItems.sorted { $0.bytes > $1.bytes }
            .map { item -> ProcessUsage in
                let d = Double(item.bytes)
                let val: String
                if d >= 1_000_000_000 {
                    val = String(format: "%.1f GB", d / 1_000_000_000.0)
                } else if d >= 1_000_000 {
                    val = String(format: "%.0f MB", d / 1_000_000.0)
                } else {
                    val = String(format: "%.0f KB", d / 1_000.0)
                }
                let icon = cachedIcon(forFile: item.path)
                return ProcessUsage(name: item.name, value: val, icon: icon, path: item.path, rawValue: Double(item.bytes))
            }

        diskLock.lock()
        cachedDiskItems = sorted
        lastDiskScanTime = Date().timeIntervalSinceReferenceDate
        diskLock.unlock()
        return sorted
    }

    func scanStorageDirectories() -> [ProcessUsage] {
        diskLock.lock()
        if isDiskScanning {
            diskLock.unlock()
            return []
        }
        isDiskScanning = true
        diskLock.unlock()

        defer {
            diskLock.lock()
            isDiskScanning = false
            diskLock.unlock()
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var targets: [(label: String, path: String)] = []

        let librarySubs = [
            "Library/Caches",
            "Library/Developer",
            "Library/Application Support",
            "Library/Logs",
            "Library/Android",
            "Library/Group Containers",
            "Library/pnpm",
            "Library/Python",
            "Library/CloudStorage"
        ]
        for sub in librarySubs {
            let full = "\(home)/\(sub)"
            if FileManager.default.fileExists(atPath: full) {
                targets.append((sub, full))
            }
        }

        let extraRoots: [(label: String, path: String)] = [
            ("opt", "/opt"),
            ("System Library", "/Library")
        ]
        for root in extraRoots {
            if FileManager.default.fileExists(atPath: root.path) {
                targets.append(root)
            }
        }

        let skipHome: Set<String> = [".", "..", ".Trash", "Library", "Music", "Pictures", "Movies"]
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: home) {
            for name in entries where !skipHome.contains(name) {
                let full = "\(home)/\(name)"
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                    targets.append((name, full))
                }
            }
        }

        let paths = targets.map { $0.path }
        let labelByPath = Dictionary(uniqueKeysWithValues: targets.map { ($0.path, $0.label) })

        var items: [(name: String, bytes: UInt64, path: String)] = readInstalledApplications()

        if !paths.isEmpty,
           let output = runQuickCommand("/usr/bin/du", ["-sk"] + paths) {
            for line in output.split(separator: "\n") {
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\t" || $0 == " " })
                guard parts.count == 2, let kb = UInt64(parts[0]), kb >= 1024 else { continue }
                let path = String(parts[1])
                let displayName = labelByPath[path] ?? URL(fileURLWithPath: path).lastPathComponent
                items.append((displayName, kb * 1024, path))
            }
        }

        return items.sorted { $0.bytes > $1.bytes }
            .map { item in
                let d = Double(item.bytes)
                let val: String
                if d >= 1_000_000_000 {
                    val = String(format: "%.1f GB", d / 1_000_000_000.0)
                } else if d >= 1_000_000 {
                    val = String(format: "%.0f MB", d / 1_000_000.0)
                } else {
                    val = String(format: "%.0f KB", d / 1_000.0)
                }
                return ProcessUsage(name: item.name, value: val, icon: cachedIcon(forFile: item.path), path: item.path, rawValue: Double(item.bytes))
            }
    }

    func scanCleanableTargets() -> [CleanableTarget] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let specs: [(id: String, labelID: String, labelEN: String, path: String, defaultSelected: Bool)] = [
            ("trash", "Sampah", "Trash", "\(home)/.Trash", true),
            ("caches", "Cache Aplikasi", "App Caches", "\(home)/Library/Caches", true),
            ("logs", "Log Aplikasi", "App Logs", "\(home)/Library/Logs", true),
            ("xcode", "Xcode DerivedData", "Xcode DerivedData", "\(home)/Library/Developer/Xcode/DerivedData", false),
            ("npm", "Cache NPM", "NPM Cache", "\(home)/.npm/_cacache", false),
            ("homebrew", "Cache Homebrew", "Homebrew Cache", "\(home)/Library/Caches/Homebrew", false),
            ("uv", "Cache UV", "UV Cache", "\(home)/.cache/uv", false)
        ]
        let existing = specs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty,
              let output = runQuickCommand("/usr/bin/du", ["-sk"] + existing.map { $0.path }) else {
            return []
        }

        var sizeByPath: [String: UInt64] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == "\t" || $0 == " " })
            guard parts.count == 2, let kb = UInt64(parts[0]) else { continue }
            sizeByPath[String(parts[1])] = kb * 1024
        }

        return existing.compactMap { spec in
            let bytes = sizeByPath[spec.path] ?? 0
            guard bytes >= 1_000_000 else { return nil }
            return CleanableTarget(
                id: spec.id,
                labelID: spec.labelID,
                labelEN: spec.labelEN,
                path: spec.path,
                bytes: bytes,
                defaultSelected: spec.defaultSelected
            )
        }
    }

    func cleanTargets(ids: [String]) -> Bool {
        cleanLock.lock()
        if isCleaning {
            cleanLock.unlock()
            return false
        }
        isCleaning = true
        cleanLock.unlock()

        defer {
            cleanLock.lock()
            isCleaning = false
            cleanLock.unlock()
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fm = FileManager.default

        for id in ids {
            let targetPath: String
            switch id {
            case "trash":    targetPath = "\(home)/.Trash"
            case "caches":   targetPath = "\(home)/Library/Caches"
            case "logs":     targetPath = "\(home)/Library/Logs"
            case "xcode":    targetPath = "\(home)/Library/Developer/Xcode/DerivedData"
            case "npm":      targetPath = "\(home)/.npm/_cacache"
            case "homebrew": targetPath = "\(home)/Library/Caches/Homebrew"
            case "uv":       targetPath = "\(home)/.cache/uv"
            default:         continue
            }

            let dirURL = URL(fileURLWithPath: targetPath, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil) else {
                continue
            }

            for child in children {
                autoreleasepool {
                    let name = child.lastPathComponent
                    if id == "caches" {
                        if name.contains("CloudKit") || name.contains("com.apple.nsurlsessiond") {
                            return
                        }
                    }
                    try? fm.removeItem(at: child)
                }
            }
        }
        return true
    }

    func readSystemStorageBreakdown() -> SystemStorageBreakdown {
        var result = SystemStorageBreakdown()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        proc.arguments = ["apfs", "list", "-plist"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let containers = plist["Containers"] as? [[String: Any]] else {
                return result
            }
            for container in containers {
                guard let volumes = container["Volumes"] as? [[String: Any]] else { continue }
                let hasDataRole = volumes.contains { ($0["Roles"] as? [String] ?? []).contains("Data") }
                guard hasDataRole else { continue }
                for vol in volumes {
                    let roles = vol["Roles"] as? [String] ?? []
                    let used = (vol["CapacityInUse"] as? NSNumber)?.uint64Value ?? 0
                    if roles.contains("System") {
                        result.osBytes &+= used
                    } else if roles.contains("Preboot") || roles.contains("Recovery") || roles.contains("Update") {
                        result.prebootRecoveryBytes &+= used
                    } else if roles.contains("VM") {
                        result.vmSwapBytes &+= used
                    }
                }
                break
            }
        } catch {
            return result
        }
        return result
    }

    func readTopNetwork() -> [ProcessUsage] {
        guard let output = runQuickCommand("/usr/bin/nettop", ["-t", "external", "-P", "-L", "1", "-J", "bytes_in,bytes_out", "-x"]) else { return [] }
        let runningMap = runningAppsByPID()
        var agg: [String: (val: UInt64, icon: NSImage?)] = [:]
        for line in output.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { continue }
            let rawName = String(cols[0])
            let dotParts = rawName.split(separator: ".")
            let pid = dotParts.last.flatMap { Int32($0) } ?? 0
            let fallbackName = dotParts.count > 1 ? dotParts.dropLast().joined(separator: ".") : rawName
            let bIn = UInt64(cols[1]) ?? 0
            let bOut = UInt64(cols[2]) ?? 0
            let total = bIn + bOut
            if total > 0 && !fallbackName.isEmpty {
                let resolved: (name: String, icon: NSImage?) = pid > 0
                    ? resolveAppInfo(pid: pid, fallbackName: fallbackName, runningMap: runningMap)
                    : (name: fallbackName, icon: nil)
                let cur = agg[resolved.name]
                agg[resolved.name] = ((cur?.val ?? 0) + total, cur?.icon ?? resolved.icon)
            }
        }
        return agg.sorted { $0.value.val > $1.value.val }
            .map { item in
                let d = Double(item.value.val)
                let val: String
                if d >= 1_000_000_000 { val = String(format: "%.2f GB", d / 1_000_000_000) }
                else if d >= 1_000_000 { val = String(format: "%.1f MB", d / 1_000_000) }
                else { val = String(format: "%.0f KB", d / 1_000) }
                return ProcessUsage(name: item.key, value: val, icon: item.value.icon, rawValue: d)
            }
    }

    private func runQuickCommand(_ path: String, _ args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func readCPU() -> (total: Double, user: Double, system: Double) {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard result == KERN_SUCCESS, let info = cpuInfo else {
            return (0, 0, 0)
        }

        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        var nice: UInt64 = 0

        for i in 0..<Int(numCPUs) {
            let base = i * Int(CPU_STATE_MAX)
            user &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            system &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            idle &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            nice &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }

        defer {
            prevUser = user
            prevSystem = system
            prevIdle = idle
            prevNice = nice
            hasPrevCPU = true
        }

        guard hasPrevCPU else { return (0, 0, 0) }

        let dUser = user &- prevUser
        let dSystem = system &- prevSystem
        let dIdle = idle &- prevIdle
        let dNice = nice &- prevNice
        let total = dUser &+ dSystem &+ dIdle &+ dNice
        guard total > 0 else { return (0, 0, 0) }

        let userPct = Double(dUser &+ dNice) / Double(total) * 100.0
        let sysPct = Double(dSystem) / Double(total) * 100.0
        return (min(100, userPct + sysPct), userPct, sysPct)
    }

    private func readGPU() -> (device: Double, renderer: Double, tiler: Double) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return (0, 0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let perf = dict["PerformanceStatistics"] as? [String: Any] {
                let device = (perf["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0
                let renderer = (perf["Renderer Utilization %"] as? NSNumber)?.doubleValue ?? 0
                let tiler = (perf["Tiler Utilization %"] as? NSNumber)?.doubleValue ?? 0
                return (device, renderer, tiler)
            }
        }
        return (0, 0, 0)
    }

    private func readRAM() -> (used: UInt64, app: UInt64, wired: UInt64, compressed: UInt64, total: UInt64, percent: Double, swapUsed: UInt64, swapTotal: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let ps = UInt64(pageSize)

        var appBytes: UInt64 = 0
        var wiredBytes: UInt64 = 0
        var compressedBytes: UInt64 = 0
        var used: UInt64 = 0
        if kr == KERN_SUCCESS {
            let internalPages = UInt64(vmStats.internal_page_count)
            let purgeablePages = UInt64(vmStats.purgeable_count)
            let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
            let wiredPages = UInt64(vmStats.wire_count)
            let compressedPages = UInt64(vmStats.compressor_page_count)
            appBytes = appPages * ps
            wiredBytes = wiredPages * ps
            compressedBytes = compressedPages * ps
            used = appBytes + wiredBytes + compressedBytes
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)

        let pct = total > 0 ? (Double(used) / Double(total) * 100.0) : 0
        return (used, appBytes, wiredBytes, compressedBytes, total, min(100, pct), swap.xsu_used, swap.xsu_total)
    }

    private func readDisk() -> (total: UInt64, used: UInt64, available: UInt64, pureFree: UInt64) {
        let dataURL = URL(fileURLWithPath: "/System/Volumes/Data")
        let fallbackURL = URL(fileURLWithPath: "/")
        let targetURL = FileManager.default.fileExists(atPath: dataURL.path) ? dataURL : fallbackURL

        var total: UInt64 = 0
        var available: UInt64 = 0
        var pureFree: UInt64 = 0

        if let values = try? targetURL.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]) {
            if let t = values.volumeTotalCapacity { total = UInt64(max(0, t)) }
            if let avail = values.volumeAvailableCapacityForImportantUsage {
                available = UInt64(max(0, avail))
            } else if let avail = values.volumeAvailableCapacity {
                available = UInt64(max(0, avail))
            }
        }

        var fs = statfs()
        if statfs(targetURL.path, &fs) == 0 {
            pureFree = UInt64(fs.f_bavail) * UInt64(fs.f_bsize)
            if total == 0 {
                total = UInt64(fs.f_blocks) * UInt64(fs.f_bsize)
            }
            if available == 0 {
                available = pureFree
            }
        }

        let used = total > pureFree ? (total - pureFree) : 0
        return (total, used, available, pureFree)
    }

    private func readTemperatures() -> (
        avg: Double, cpu: Double, cpuP: Double, cpuE: Double,
        gpu: Double, soc: Double, ane: Double, isp: Double,
        ssd: Double, battery: Double, pmu: Double
    ) {
        guard
            let client = hidClient,
            let copyServices = copyServicesFn,
            let copyProp = copyPropertyFn,
            let copyEvent = copyEventFn,
            let getFloat = getFloatFn,
            let servicesUnmanaged = copyServices(client)
        else {
            return (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        }
        let services = servicesUnmanaged.takeRetainedValue() as [AnyObject]

        var cpuPVals: [Double] = []
        var cpuEVals: [Double] = []
        var gpuVals: [Double] = []
        var socVals: [Double] = []
        var aneVals: [Double] = []
        var ispVals: [Double] = []
        var ssdVals: [Double] = []
        var batVals: [Double] = []
        var pmuVals: [Double] = []

        for svc in services {
            let ptr = Unmanaged.passUnretained(svc).toOpaque()
            guard let propUnmanaged = copyProp(ptr, "Product" as CFString),
                  let name = propUnmanaged.takeRetainedValue() as? String else { continue }
            guard let ev = copyEvent(ptr, 15, 0, 0) else { continue }
            let temp = getFloat(ev, 15 << 16)
            Unmanaged<AnyObject>.fromOpaque(ev).release()

            guard temp > 5.0 && temp < 125.0 else { continue }
            if name.lowercased().contains("tcal") { continue }

            if name.hasPrefix("pACC MTR Temp") {
                cpuPVals.append(temp)
            } else if name.hasPrefix("eACC MTR Temp") {
                cpuEVals.append(temp)
            } else if name.hasPrefix("GPU MTR Temp") {
                gpuVals.append(temp)
            } else if name.hasPrefix("SOC MTR Temp") || name.hasPrefix("PMGR SOC Die Temp") {
                socVals.append(temp)
            } else if name.hasPrefix("ANE MTR Temp") {
                aneVals.append(temp)
            } else if name.hasPrefix("ISP MTR Temp") {
                ispVals.append(temp)
            } else if name.contains("NAND") {
                ssdVals.append(temp)
            } else if name.lowercased().contains("battery") {
                batVals.append(temp)
            } else if name.hasPrefix("PMU tdie") || name.hasPrefix("PMU2 tdie") {
                pmuVals.append(temp)
            }
        }

        let mean: ([Double]) -> Double = { arr in
            guard !arr.isEmpty else { return 0 }
            return arr.reduce(0, +) / Double(arr.count)
        }

        let cpuP = mean(cpuPVals)
        let cpuE = mean(cpuEVals)
        let allCPU = cpuPVals + cpuEVals
        let cpu = !allCPU.isEmpty ? mean(allCPU) : mean(pmuVals)
        let gpu = mean(gpuVals)
        let soc = mean(socVals)
        let ane = mean(aneVals)
        let isp = mean(ispVals)
        let ssd = mean(ssdVals)
        let bat = mean(batVals)
        let pmu = mean(pmuVals)

        let coreTemps = [cpu, gpu, soc, ssd].filter { $0 > 0 }
        let avg = mean(coreTemps)

        return (avg, cpu, cpuP, cpuE, gpu, soc, ane, isp, ssd, bat, pmu)
    }
}
