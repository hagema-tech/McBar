import SwiftUI
import ServiceManagement

extension AppFontStyle {
    var swiftUIDesign: Font.Design {
        switch self {
        case .system:  return .default
        case .rounded: return .rounded
        case .mono:    return .monospaced
        case .serif:   return .serif
        }
    }
}

final class AppState: ObservableObject {
    @Published var metrics = SystemMetrics()
    @Published var activeModule: MenuBarModule = .temp
    @Published var isSettingsMode: Bool = false
    @Published var selectedSettingsTab: SettingsTab = .dashboard
    @Published var topProcesses: [ProcessUsage] = []
    @Published var showAllProcesses: Bool = false
    @Published var isLoadingProcesses: Bool = false
    @Published var storageScanItems: [ProcessUsage] = []
    @Published var isScanningStorage: Bool = false
    var hardwareInfo = HardwareInfo()

    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }
    @Published var fontStyle: AppFontStyle {
        didSet { UserDefaults.standard.set(fontStyle.rawValue, forKey: "fontStyle"); onAppearanceChange?() }
    }
    @Published var fontScale: AppFontScale {
        didSet { UserDefaults.standard.set(fontScale.rawValue, forKey: "fontScale"); onAppearanceChange?() }
    }
    @Published var showTemp: Bool {
        didSet { UserDefaults.standard.set(showTemp, forKey: "showTemp"); onVisibilityChange?() }
    }
    @Published var showCPU: Bool {
        didSet { UserDefaults.standard.set(showCPU, forKey: "showCPU"); onVisibilityChange?() }
    }
    @Published var showGPU: Bool {
        didSet { UserDefaults.standard.set(showGPU, forKey: "showGPU"); onVisibilityChange?() }
    }
    @Published var showRAM: Bool {
        didSet { UserDefaults.standard.set(showRAM, forKey: "showRAM"); onVisibilityChange?() }
    }
    @Published var showDisk: Bool {
        didSet { UserDefaults.standard.set(showDisk, forKey: "showDisk"); onVisibilityChange?() }
    }
    @Published var showNet: Bool {
        didSet { UserDefaults.standard.set(showNet, forKey: "showNet"); onVisibilityChange?() }
    }
    @Published var refreshInterval: Double {
        didSet { UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval"); onIntervalChange?() }
    }
    @Published var launchAtLogin: Bool = false

    var onVisibilityChange: (() -> Void)?
    var onAppearanceChange: (() -> Void)?
    var onIntervalChange: (() -> Void)?
    var onScanStorage: (() -> Void)?
    var onQuit: (() -> Void)?

    init() {
        let d = UserDefaults.standard
        self.language = AppLanguage(rawValue: d.string(forKey: "language") ?? "id") ?? .id
        self.fontStyle = AppFontStyle(rawValue: d.string(forKey: "fontStyle") ?? "system") ?? .system
        self.fontScale = AppFontScale(rawValue: d.string(forKey: "fontScale") ?? "medium") ?? .medium
        self.showTemp = d.object(forKey: "showTemp") as? Bool ?? true
        self.showCPU = d.object(forKey: "showCPU") as? Bool ?? true
        self.showGPU = d.object(forKey: "showGPU") as? Bool ?? true
        self.showRAM = d.object(forKey: "showRAM") as? Bool ?? true
        self.showDisk = d.object(forKey: "showDisk") as? Bool ?? true
        self.showNet = d.object(forKey: "showNet") as? Bool ?? true
        let savedInterval = d.double(forKey: "refreshInterval")
        self.refreshInterval = savedInterval > 0 ? savedInterval : 2.0
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    var visibleCount: Int {
        [showTemp, showCPU, showGPU, showRAM, showDisk, showNet].filter { $0 }.count
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func t(_ idText: String, _ enText: String) -> String {
        language == .id ? idText : enText
    }

    func uiFont(_ base: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(8.5, base + fontScale.delta), weight: weight, design: fontStyle.swiftUIDesign)
    }

    func monoFont(_ base: CGFloat, weight: Font.Weight = .medium) -> Font {
        let design: Font.Design = (fontStyle == .system) ? .monospaced : fontStyle.swiftUIDesign
        return .system(size: max(8.5, base + fontScale.delta), weight: weight, design: design)
    }

    var popoverWidth: CGFloat {
        switch fontScale {
        case .small:  return 250
        case .medium: return 270
        case .large:  return 300
        }
    }

    var settingsWidth: CGFloat {
        switch fontScale {
        case .small:  return 390
        case .medium: return 420
        case .large:  return 465
        }
    }
}

struct PopoverView: View {
    @ObservedObject var state: AppState

    private func levelColor(_ level: AlertLevel) -> Color {
        switch level {
        case .normal:  return .accentColor
        case .warning: return .orange
        case .danger:  return .red
        }
    }

    private func levelBadgeText(_ level: AlertLevel) -> String {
        switch level {
        case .normal:  return "Normal"
        case .warning: return state.t("Peringatan", "Warning")
        case .danger:  return state.t("Kritis", "Critical")
        }
    }

    var body: some View {
        if state.isSettingsMode {
            SettingsWindowView(state: state)
        } else {
            modulePopoverBody
        }
    }

    private var modulePopoverBody: some View {
        let activeLevel = AlertLevel.forModule(state.activeModule, metrics: state.metrics)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: moduleIcon)
                    .font(state.uiFont(13, weight: .semibold))
                    .foregroundColor(levelColor(activeLevel))
                Text(moduleTitle)
                    .font(state.uiFont(13.5, weight: .bold))
                if activeLevel != .normal {
                    Text(levelBadgeText(activeLevel))
                        .font(state.uiFont(10, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(levelColor(activeLevel))
                        .cornerRadius(4)
                }
                Spacer()
                Button(action: {
                    state.selectedSettingsTab = .dashboard
                    state.isSettingsMode = true
                }) {
                    Image(systemName: "gearshape")
                        .font(state.uiFont(13))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help(state.t("Pengaturan", "Settings"))
            }

            Divider()

            switch state.activeModule {
            case .temp: tempSection
            case .cpu:  cpuSection
            case .gpu:  gpuSection
            case .ram:  ramSection
            case .disk: diskSection
            case .net:  netSection
            }
        }
        .padding(12)
        .frame(width: state.popoverWidth)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var moduleIcon: String {
        switch state.activeModule {
        case .temp: return "thermometer.medium"
        case .cpu:  return "cpu"
        case .gpu:  return "display"
        case .ram:  return "memorychip"
        case .disk: return "internaldrive"
        case .net:  return "network"
        }
    }

    private var moduleTitle: String {
        switch state.activeModule {
        case .temp: return state.t("Suhu", "Temperature")
        case .cpu:  return "CPU"
        case .gpu:  return "GPU"
        case .ram:  return state.t("Memori", "Memory")
        case .disk: return state.t("Penyimpanan", "Storage")
        case .net:  return state.t("Jaringan", "Network")
        }
    }

    private var tempSection: some View {
        let avg = state.metrics.avgTemp
        let statusText: String
        let statusColor: Color
        if avg >= 75 {
            statusText = state.t("Kritis", "Critical")
            statusColor = .red
        } else if avg >= 55 {
            statusText = state.t("Tinggi", "Elevated")
            statusColor = .orange
        } else {
            statusText = "Normal"
            statusColor = .green
        }

        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(state.t("Rata-rata", "Average"))
                        .font(state.uiFont(11))
                        .foregroundColor(.secondary)
                    Spacer()
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(statusText)
                        .font(state.uiFont(11, weight: .medium))
                        .foregroundColor(statusColor)
                    Text(String(format: "%.1f °C", avg))
                        .font(state.monoFont(11.5, weight: .medium))
                }
                ProgressView(value: min(100, max(0, avg)), total: 100)
                    .progressViewStyle(.linear)
                    .tint(statusColor)
            }

            if state.metrics.cpuPCoreTemp > 0 { metricRow("CPU Performance", String(format: "%.1f °C", state.metrics.cpuPCoreTemp)) }
            if state.metrics.cpuECoreTemp > 0 { metricRow("CPU Efficiency", String(format: "%.1f °C", state.metrics.cpuECoreTemp)) }
            if state.metrics.gpuTemp > 0      { metricRow("GPU", String(format: "%.1f °C", state.metrics.gpuTemp)) }
            if state.metrics.socTemp > 0      { metricRow("SoC", String(format: "%.1f °C", state.metrics.socTemp)) }
            if state.metrics.aneTemp > 0      { metricRow("Neural Engine", String(format: "%.1f °C", state.metrics.aneTemp)) }
            if state.metrics.ispTemp > 0      { metricRow("ISP", String(format: "%.1f °C", state.metrics.ispTemp)) }
            if state.metrics.ssdTemp > 0      { metricRow("SSD", String(format: "%.1f °C", state.metrics.ssdTemp)) }
            if state.metrics.batteryTemp > 0  { metricRow(state.t("Baterai", "Battery"), String(format: "%.1f °C", state.metrics.batteryTemp)) }
            if state.metrics.pmuTemp > 0      { metricRow("PMU", String(format: "%.1f °C", state.metrics.pmuTemp)) }
            topProcessSection(title: state.t("Beban CPU", "CPU Load"))
        }
    }

    private var cpuSection: some View {
        let idle = max(0, 100.0 - state.metrics.cpuTotal)
        let lvl = AlertLevel.forModule(.cpu, metrics: state.metrics)
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                metricRow(state.t("Penggunaan", "Usage"), String(format: "%.1f%%", state.metrics.cpuTotal))
                ProgressView(value: min(100, max(0, state.metrics.cpuTotal)), total: 100)
                    .progressViewStyle(.linear)
                    .tint(levelColor(lvl))
            }
            metricRow("User", String(format: "%.1f%%", state.metrics.cpuUser))
            metricRow(state.t("Sistem", "System"), String(format: "%.1f%%", state.metrics.cpuSystem))
            metricRow("Idle", String(format: "%.1f%%", idle))
            metricRow(state.t("Suhu", "Temperature"), String(format: "%.1f °C", state.metrics.cpuTemp))
            topProcessSection(title: state.t("Proses CPU", "CPU Processes"))
        }
    }

    private var gpuSection: some View {
        let lvl = AlertLevel.forModule(.gpu, metrics: state.metrics)
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                metricRow(state.t("Penggunaan", "Usage"), String(format: "%.0f%%", state.metrics.gpuUsage))
                ProgressView(value: min(100, max(0, state.metrics.gpuUsage)), total: 100)
                    .progressViewStyle(.linear)
                    .tint(levelColor(lvl))
            }
            metricRow("Renderer", String(format: "%.0f%%", state.metrics.gpuRenderer))
            metricRow("Tiler", String(format: "%.0f%%", state.metrics.gpuTiler))
            metricRow(state.t("Suhu", "Temperature"), String(format: "%.1f °C", state.metrics.gpuTemp))
            topProcessSection(title: state.t("Waktu GPU", "GPU Time"))
        }
    }

    private var ramSection: some View {
        let usedGB = Double(state.metrics.ramUsedBytes) / 1_073_741_824.0
        let appGB = Double(state.metrics.ramAppBytes) / 1_073_741_824.0
        let wiredGB = Double(state.metrics.ramWiredBytes) / 1_073_741_824.0
        let compGB = Double(state.metrics.ramCompressedBytes) / 1_073_741_824.0
        let totalGB = Double(state.metrics.ramTotalBytes) / 1_073_741_824.0
        let freeGB = max(0, totalGB - usedGB)
        let lvl = AlertLevel.forModule(.ram, metrics: state.metrics)

        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                metricRow(state.t("Terpakai", "Used"), String(format: "%.2f GB", usedGB))
                ProgressView(value: min(100, max(0, state.metrics.ramPercent)), total: 100)
                    .progressViewStyle(.linear)
                    .tint(levelColor(lvl))
            }
            metricRow(state.t("Memori Aplikasi", "App Memory"), String(format: "%.2f GB", appGB))
            metricRow(state.t("Memori Kernel", "Wired Memory"), String(format: "%.2f GB", wiredGB))
            metricRow(state.t("Terkompresi", "Compressed"), String(format: "%.2f GB", compGB))
            metricRow(state.t("Tersedia", "Available"), String(format: "%.2f GB", freeGB))
            metricRow(state.t("Kapasitas", "Capacity"), String(format: "%.0f GB", totalGB))
            if state.metrics.swapTotalBytes > 0 {
                metricRow("Swap", String(format: "%.2f GB", Double(state.metrics.swapUsedBytes) / 1_073_741_824.0))
            }
            topProcessSection(title: state.t("Proses Memori", "Memory Processes"))
        }
    }

    private var diskSection: some View {
        let usedPct = state.metrics.diskTotalBytes > 0
            ? (Double(state.metrics.diskUsedBytes) / Double(state.metrics.diskTotalBytes) * 100.0)
            : 0
        let purgeable = state.metrics.diskFreeBytes > state.metrics.diskPureFreeBytes
            ? (state.metrics.diskFreeBytes - state.metrics.diskPureFreeBytes)
            : 0
        let lvl = AlertLevel.forModule(.disk, metrics: state.metrics)

        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                metricRow(state.t("Terpakai", "Used"), formatDecimalGB(state.metrics.diskUsedBytes))
                ProgressView(value: min(100, max(0, usedPct)), total: 100)
                    .progressViewStyle(.linear)
                    .tint(levelColor(lvl))
            }
            metricRow(state.t("Tersedia", "Available"), formatDecimalGB(state.metrics.diskFreeBytes))
            metricRow(state.t("Kosong", "Free"), formatDecimalGB(state.metrics.diskPureFreeBytes))
            if purgeable > 0 {
                metricRow(state.t("Dapat Dihapus", "Purgeable"), formatDecimalGB(purgeable))
            }
            metricRow(state.t("Kapasitas", "Capacity"), formatDecimalGB(state.metrics.diskTotalBytes))
            topProcessSection(title: state.t("Penggunaan Disk", "Disk Usage"))
        }
    }

    private var netSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            metricRow("Upload", MenuBarRenderer.formatSpeed(state.metrics.netUploadBps))
            metricRow("Download", MenuBarRenderer.formatSpeed(state.metrics.netDownloadBps))
            Divider()
            metricRow(state.t("Sesi Upload", "Session Upload"), formatBytes(state.metrics.netTotalUpBytes))
            metricRow(state.t("Sesi Download", "Session Download"), formatBytes(state.metrics.netTotalDownBytes))
            metricRow(state.t("Antarmuka", "Interface"), state.metrics.netInterface)
            metricRow(state.t("IP Lokal", "Local IP"), state.metrics.netLocalIP)
            topProcessSection(title: state.t("Aktivitas Jaringan", "Network Activity"))
        }
    }

    private func displayPath(_ rawPath: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if rawPath.hasPrefix(home) {
            return "~" + rawPath.dropFirst(home.count)
        }
        return rawPath
    }

    private func totalLabel(for module: MenuBarModule, isScannedStorage: Bool) -> String {
        switch module {
        case .temp, .cpu:
            return "Total CPU"
        case .gpu:
            return state.t("Total Waktu GPU", "Total GPU Time")
        case .ram:
            return state.t("Total Proses", "Processes Total")
        case .disk:
            return isScannedStorage
                ? state.t("Total Terpindai", "Total Scanned")
                : state.t("Total Aplikasi", "Total Applications")
        case .net:
            return state.t("Total Trafik", "Total Traffic")
        }
    }

    private func formattedTotal(for module: MenuBarModule, list: [ProcessUsage]) -> String {
        let sum = list.reduce(0.0) { $0 + $1.rawValue }
        switch module {
        case .temp, .cpu:
            return String(format: "%.1f%%", min(100.0, sum))
        case .gpu:
            if sum >= 3600 { return String(format: "%.1fh", sum / 3600.0) }
            if sum >= 60 { return String(format: "%.1fm", sum / 60.0) }
            if sum >= 1 { return String(format: "%.1fs", sum) }
            return String(format: "%.0fms", sum * 1000.0)
        case .ram:
            let mb = sum / 1_048_576.0
            return mb >= 1024 ? String(format: "%.2f GB", mb / 1024.0) : String(format: "%.0f MB", mb)
        case .disk:
            return String(format: "%.1f GB", sum / 1_000_000_000.0)
        case .net:
            if sum >= 1_000_000_000 { return String(format: "%.2f GB", sum / 1_000_000_000.0) }
            if sum >= 1_000_000 { return String(format: "%.1f MB", sum / 1_000_000.0) }
            return String(format: "%.0f KB", sum / 1_000.0)
        }
    }

    @ViewBuilder
    private func topProcessSection(title: String) -> some View {
        let isDisk = (state.activeModule == .disk)
        let activeList = (isDisk && !state.storageScanItems.isEmpty) ? state.storageScanItems : state.topProcesses

        Divider().padding(.vertical, 2)
        HStack(spacing: 6) {
            Text(title)
                .font(state.uiFont(10.5, weight: .semibold))
                .foregroundColor(.secondary)
                .lineLimit(1)
            if !activeList.isEmpty {
                Text("\(activeList.count)")
                    .font(state.monoFont(10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.14))
                    .cornerRadius(4)
            }
            Spacer()
            if isDisk {
                if state.isScanningStorage {
                    HStack(spacing: 4) {
                        ProgressView()
                            .scaleEffect(0.5)
                            .frame(width: 11, height: 11)
                        Text(state.t("Memindai", "Scanning"))
                            .font(state.uiFont(10))
                            .foregroundColor(.secondary)
                    }
                } else {
                    Button(action: { state.onScanStorage?() }) {
                        Text("Scan")
                            .font(state.uiFont(10, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.accentColor)
                            .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                }
            }
            if activeList.count > 10 {
                Button(action: { state.showAllProcesses.toggle() }) {
                    Text(state.showAllProcesses ? "Top 10" : "All")
                        .font(state.uiFont(10.5, weight: .semibold))
                        .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
            }
        }

        if (isDisk && state.isScanningStorage && activeList.isEmpty) || (!isDisk && state.isLoadingProcesses && activeList.isEmpty) || (isDisk && !state.isScanningStorage && state.isLoadingProcesses && activeList.isEmpty) {
            Text(state.t("Memuat...", "Loading..."))
                .font(state.uiFont(11))
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
        } else if activeList.isEmpty {
            Text(state.t("Tidak aktif", "No activity"))
                .font(state.uiFont(11))
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
        } else if isDisk && !state.storageScanItems.isEmpty {
            let folders = state.storageScanItems.filter { $0.path != nil && !$0.path!.hasSuffix(".app") }
            let apps = state.storageScanItems.filter { $0.path?.hasSuffix(".app") == true }
            let shownFolders = state.showAllProcesses ? folders : Array(folders.prefix(10))
            let shownApps = state.showAllProcesses ? apps : Array(apps.prefix(10))
            let foldersBytes = folders.reduce(0.0) { $0 + $1.rawValue }
            let appsBytes = apps.reduce(0.0) { $0 + $1.rawValue }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if !shownFolders.isEmpty {
                        groupHeader(
                            title: state.t("Folder", "Folders"),
                            count: folders.count,
                            total: String(format: "%.1f GB", foldersBytes / 1_000_000_000.0)
                        )
                        ForEach(shownFolders) { proc in
                            diskRow(proc, isFolder: true)
                        }
                    }
                    if !shownApps.isEmpty {
                        Divider().padding(.vertical, 2)
                        groupHeader(
                            title: state.t("Aplikasi", "Applications"),
                            count: apps.count,
                            total: String(format: "%.1f GB", appsBytes / 1_000_000_000.0)
                        )
                        ForEach(shownApps) { proc in
                            diskRow(proc, isFolder: false)
                        }
                    }
                }
            }
            .frame(height: state.showAllProcesses ? 300.0 : 220.0)

            fixedTotalFooter(
                label: totalLabel(for: .disk, isScannedStorage: true),
                count: activeList.count,
                totalText: formattedTotal(for: .disk, list: activeList)
            )
        } else {
            let displayed = state.showAllProcesses
                ? activeList
                : Array(activeList.prefix(10))
            let rowH: CGFloat = 21.0 + max(0, state.fontScale.delta * 2.0)
            let listH = min(CGFloat(displayed.count) * rowH, state.showAllProcesses ? 300.0 : 210.0)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 5) {
                    ForEach(displayed) { proc in
                        HStack(alignment: .center, spacing: 6) {
                            if let icon = proc.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 15, height: 15)
                            } else {
                                Image(systemName: "terminal")
                                    .font(state.uiFont(10))
                                    .foregroundColor(.secondary)
                                    .frame(width: 15, height: 15)
                            }
                            Text(proc.name)
                                .font(state.uiFont(11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(proc.value)
                                .font(state.monoFont(11.5, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .frame(height: max(22, listH))

            fixedTotalFooter(
                label: totalLabel(for: state.activeModule, isScannedStorage: false),
                count: activeList.count,
                totalText: formattedTotal(for: state.activeModule, list: activeList)
            )
        }
    }

    private func fixedTotalFooter(label: String, count: Int, totalText: String) -> some View {
        VStack(spacing: 6) {
            Divider()
            HStack(spacing: 6) {
                Text(label)
                    .font(state.uiFont(11, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(count)")
                    .font(state.monoFont(10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.14))
                    .cornerRadius(4)
                Spacer()
                Text(totalText)
                    .font(state.monoFont(11.5, weight: .semibold))
                    .foregroundColor(.primary)
            }
        }
    }

    private func groupHeader(title: String, count: Int, total: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(state.uiFont(10.5, weight: .semibold))
                .foregroundColor(.primary)
            Text("\(count)")
                .font(state.monoFont(10.5, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 0.5)
                .background(Color.secondary.opacity(0.14))
                .cornerRadius(4)
            Spacer()
            Text(total)
                .font(state.monoFont(10.5, weight: .semibold))
                .foregroundColor(.secondary)
        }
    }

    private func diskRow(_ proc: ProcessUsage, isFolder: Bool) -> some View {
        HStack(alignment: .center, spacing: 6) {
            if let icon = proc.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 15, height: 15)
            } else {
                Image(systemName: "folder")
                    .font(state.uiFont(10))
                    .foregroundColor(.secondary)
                    .frame(width: 15, height: 15)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(proc.name)
                    .font(state.uiFont(11))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isFolder, let path = proc.path {
                    Text(displayPath(path))
                        .font(state.monoFont(9.5, weight: .regular))
                        .underline()
                        .foregroundColor(.accentColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            Text(proc.value)
                .font(state.monoFont(11.5, weight: .medium))
                .foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isFolder, let path = proc.path {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
    }

    private func metricRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(state.uiFont(11))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(state.monoFont(11.5, weight: .medium))
        }
    }

    private func formatDecimalGB(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000.0)
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        let d = Double(bytes)
        if d >= 1_000_000_000 { return String(format: "%.2f GB", d / 1_000_000_000) }
        if d >= 1_000_000 { return String(format: "%.1f MB", d / 1_000_000) }
        return String(format: "%.0f KB", d / 1_000)
    }
}

enum SettingsTab: String, CaseIterable {
    case dashboard
    case settings
}

struct SettingsWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var state: AppState

    private var paneBg: Color {
        colorScheme == .dark
            ? Color(red: 0.11, green: 0.12, blue: 0.14)
            : Color(red: 0.96, green: 0.97, blue: 0.99)
    }

    private var cardBg: Color {
        colorScheme == .dark
            ? Color(red: 0.16, green: 0.17, blue: 0.20)
            : Color.white
    }

    private var cardBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color.accentColor.opacity(0.15)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: { state.isSettingsMode = false }) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(state.uiFont(11, weight: .semibold))
                        Text(state.t("Kembali", "Back"))
                            .font(state.uiFont(11.5, weight: .medium))
                    }
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 4) {
                    topbarTab(.dashboard, icon: "square.grid.2x2.fill", title: "Dashboard")
                    topbarTab(.settings, icon: "gearshape.fill", title: state.t("Pengaturan", "Settings"))
                }
                .padding(3)
                .background(Color.secondary.opacity(0.12))
                .cornerRadius(7)

                Spacer()

                Button(action: { state.onQuit?() }) {
                    Image(systemName: "power")
                        .font(state.uiFont(12.5, weight: .semibold))
                        .foregroundColor(.red)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(state.t("Keluar", "Quit"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                switch state.selectedSettingsTab {
                case .dashboard: dashboardPane
                case .settings:  generalPane
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(paneBg)
        }
        .frame(width: state.settingsWidth)
    }

    private func topbarTab(_ tab: SettingsTab, icon: String, title: String) -> some View {
        let active = (state.selectedSettingsTab == tab)
        return Button(action: { state.selectedSettingsTab = tab }) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(state.uiFont(11))
                Text(title)
                    .font(state.uiFont(11.5, weight: active ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(active ? Color.accentColor : Color.clear)
            .foregroundColor(active ? .white : .primary)
            .cornerRadius(5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dashboardPane: some View {
        let hw = state.hardwareInfo
        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 4) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 46, height: 46)
                Text(hw.modelName)
                    .font(state.uiFont(14, weight: .bold))
                Text(hw.osVersion)
                    .font(state.uiFont(11.5))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)

            VStack(spacing: 8) {
                infoRow(state.t("Prosesor", "Processor"), hw.chipName)
                Divider()
                infoRow(state.t("Inti CPU", "CPU Cores"), "\(hw.totalCores) cores")
                if hw.perfCores > 0 && hw.effCores > 0 {
                    Divider()
                    infoRow(state.t("Inti Performa", "Performance Cores"), "\(hw.perfCores) cores")
                    Divider()
                    infoRow(state.t("Inti Efisiensi", "Efficiency Cores"), "\(hw.effCores) cores")
                }
                Divider()
                infoRow(state.t("Memori", "Memory"), "\(hw.memoryGB) GB")
                Divider()
                infoRow(state.t("Grafis", "Graphics"), hw.chipName)
                Divider()
                infoRow(state.t("Penyimpanan", "Storage"), String(format: "%@ · %.1f GB", hw.diskName, hw.diskCapacityGB))
            }
            .padding(12)
            .background(cardBg)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
            .cornerRadius(10)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(state.uiFont(11.5))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(state.uiFont(11.5, weight: .medium))
                .multilineTextAlignment(.trailing)
        }
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 9) {
                HStack {
                    Text(state.t("Bahasa", "Language"))
                        .font(state.uiFont(11.5))
                    Spacer()
                    pillPicker(
                        options: [(AppLanguage.id, "Indonesia"), (AppLanguage.en, "English")],
                        selection: $state.language
                    )
                }

                Divider()

                HStack {
                    Text(state.t("Jenis Font", "Font Family"))
                        .font(state.uiFont(11.5))
                    Spacer()
                    pillPicker(
                        options: [
                            (AppFontStyle.system, "System"),
                            (AppFontStyle.rounded, "Rounded"),
                            (AppFontStyle.mono, "Mono"),
                            (AppFontStyle.serif, "Serif")
                        ],
                        selection: $state.fontStyle
                    )
                }

                Divider()

                HStack {
                    Text(state.t("Ukuran Font", "Font Size"))
                        .font(state.uiFont(11.5))
                    Spacer()
                    pillPicker(
                        options: [
                            (AppFontScale.small, state.t("Kecil", "Small")),
                            (AppFontScale.medium, state.t("Normal", "Default")),
                            (AppFontScale.large, state.t("Besar", "Large"))
                        ],
                        selection: $state.fontScale
                    )
                }

                Divider()

                HStack {
                    Text(state.t("Interval Pembaruan", "Refresh Interval"))
                        .font(state.uiFont(11.5))
                    Spacer()
                    pillPicker(
                        options: [(1.0, "1s"), (2.0, "2s"), (3.0, "3s"), (5.0, "5s")],
                        selection: $state.refreshInterval
                    )
                }

                Divider()

                HStack {
                    Text(state.t("Jalankan saat masuk", "Launch at Login"))
                        .font(state.uiFont(11.5))
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.toggleLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                }
            }
            .padding(12)
            .background(cardBg)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
            .cornerRadius(10)

            VStack(alignment: .leading, spacing: 8) {
                Text(state.t("Modul Menu Bar", "Menu Bar Modules"))
                    .font(state.uiFont(11, weight: .semibold))
                    .foregroundColor(.secondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    moduleSwitch(state.t("Suhu", "Temperature"), isOn: $state.showTemp, disabled: state.showTemp && state.visibleCount <= 1)
                    moduleSwitch("CPU", isOn: $state.showCPU, disabled: state.showCPU && state.visibleCount <= 1)
                    moduleSwitch("GPU", isOn: $state.showGPU, disabled: state.showGPU && state.visibleCount <= 1)
                    moduleSwitch(state.t("Memori", "Memory"), isOn: $state.showRAM, disabled: state.showRAM && state.visibleCount <= 1)
                    moduleSwitch(state.t("Penyimpanan", "Storage"), isOn: $state.showDisk, disabled: state.showDisk && state.visibleCount <= 1)
                    moduleSwitch(state.t("Jaringan", "Network"), isOn: $state.showNet, disabled: state.showNet && state.visibleCount <= 1)
                }
            }
            .padding(12)
            .background(cardBg)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(cardBorder, lineWidth: 1))
            .cornerRadius(10)
        }
    }

    private func pillPicker<T: Hashable>(options: [(T, String)], selection: Binding<T>) -> some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { item in
                let active = (selection.wrappedValue == item.0)
                Button(action: { selection.wrappedValue = item.0 }) {
                    Text(item.1)
                        .font(state.uiFont(11, weight: active ? .semibold : .regular))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(active ? Color.accentColor : Color.clear)
                        .foregroundColor(active ? .white : .primary)
                        .cornerRadius(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.12))
        .cornerRadius(7)
    }

    private func moduleSwitch(_ title: String, isOn: Binding<Bool>, disabled: Bool) -> some View {
        HStack {
            Text(title)
                .font(state.uiFont(11.5))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(disabled)
        }
    }
}
