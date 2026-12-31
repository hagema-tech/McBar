import AppKit
import SwiftUI

private final class InstantClickView: NSView {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            super.mouseDown(with: event)
            return
        }
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onClick?()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItems: [MenuBarModule: NSStatusItem] = [:]
    private var popover: NSPopover!
    private let monitor = SystemMonitor()
    private let state = AppState()
    private var timer: Timer?
    private let sampleQueue = DispatchQueue(label: "com.ilhamromadhani.mcbar.sample", qos: .utility)
    private var isSamplingMetrics = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = nil
        state.hardwareInfo = monitor.hardwareInfo

        let order: [MenuBarModule] = [.net, .disk, .ram, .gpu, .cpu, .temp]
        for module in order {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "McBar.\(module.rawValue)"
            if let button = item.button {
                button.imagePosition = .imageOnly
                (button.cell as? NSButtonCell)?.highlightsBy = []

                let clickView = InstantClickView()
                clickView.translatesAutoresizingMaskIntoConstraints = false
                clickView.onClick = { [weak self] in
                    self?.togglePopover(for: module)
                }
                button.addSubview(clickView)
                NSLayoutConstraint.activate([
                    clickView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                    clickView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                    clickView.topAnchor.constraint(equalTo: button.topAnchor),
                    clickView.bottomAnchor.constraint(equalTo: button.bottomAnchor)
                ])
            }
            statusItems[module] = item
        }

        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.appearance = nil
        popover.delegate = self

        state.onVisibilityChange = { [weak self] in
            self?.syncVisibility()
        }
        state.onAppearanceChange = { [weak self] in
            self?.redrawMenuBar()
        }
        state.onIntervalChange = { [weak self] in
            self?.restartTimer()
        }
        state.onScanStorage = { [weak self] in
            self?.runManualStorageScan()
        }
        state.onCleanSelected = { [weak self] ids in
            self?.runSafeClean(ids: ids)
        }
        state.onQuit = {
            NSApp.terminate(nil)
        }

        syncVisibility()
        refreshMetrics()
        restartTimer()
    }

    private func syncVisibility() {
        statusItems[.temp]?.isVisible = state.showTemp
        statusItems[.cpu]?.isVisible = state.showCPU
        statusItems[.gpu]?.isVisible = state.showGPU
        statusItems[.ram]?.isVisible = state.showRAM
        statusItems[.disk]?.isVisible = state.showDisk
        statusItems[.net]?.isVisible = state.showNet
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: state.refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshMetrics()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private var isRefreshingProcesses = false
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
        state.topProcesses = []
        state.isSettingsMode = false
        state.showAllProcesses = false
        state.isConfirmingClean = false
        if !state.isScanningStorage && !state.isCleaningStorage {
            popover.contentViewController = nil
            monitor.trimCaches()
        }
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown, !self.state.isScanningStorage, !self.state.isCleaningStorage else { return }
            self.popover.performClose(nil)
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, self.popover.isShown, !self.state.isScanningStorage, !self.state.isCleaningStorage else {
                return event
            }
            if event.type == .keyDown {
                if event.keyCode == 53 {
                    self.popover.performClose(nil)
                    return nil
                }
                return event
            }
            let popWin = self.popover.contentViewController?.view.window
            let isInPopover = (event.window != nil && event.window == popWin)
            let isInStatusBar = self.statusItems.values.contains { $0.button?.window == event.window }
            if !isInPopover && !isInStatusBar {
                self.popover.performClose(nil)
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
    }

    private func renderModule(_ module: MenuBarModule, item: NSStatusItem) {
        let isDark = item.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        item.button?.image = MenuBarRenderer.render(
            module: module,
            metrics: state.metrics,
            fontStyle: state.fontStyle,
            fontScale: state.fontScale,
            isDarkMenuBar: isDark
        )
    }

    private func redrawMenuBar() {
        autoreleasepool {
            for (module, item) in statusItems where item.isVisible {
                renderModule(module, item: item)
            }
        }
    }

    private func refreshMetrics() {
        if isSamplingMetrics { return }
        isSamplingMetrics = true

        sampleQueue.async { [weak self] in
            guard let self else { return }
            let sampled = autoreleasepool { self.monitor.sample() }
            DispatchQueue.main.async {
                self.isSamplingMetrics = false
                self.state.metrics = sampled
                self.redrawMenuBar()

                if self.popover.isShown && !self.state.isSettingsMode && self.state.activeModule != .disk {
                    self.refreshTopProcesses(for: self.state.activeModule)
                }
            }
        }
    }

    private func refreshTopProcesses(for module: MenuBarModule) {
        if isRefreshingProcesses {
            if state.topProcesses.isEmpty { state.isLoadingProcesses = true }
            return
        }
        isRefreshingProcesses = true
        if state.topProcesses.isEmpty {
            state.isLoadingProcesses = true
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let list: [ProcessUsage] = autoreleasepool {
                switch module {
                case .temp, .cpu: return self.monitor.readTopCPU()
                case .gpu:        return self.monitor.readTopGPU()
                case .ram:        return self.monitor.readTopRAM()
                case .disk:       return self.monitor.readTopDisk(forceRefresh: true)
                case .net:        return self.monitor.readTopNetwork()
                }
            }
            DispatchQueue.main.async {
                self.isRefreshingProcesses = false
                if self.state.activeModule == module {
                    self.state.topProcesses = list
                    if module == .disk && !self.state.storageScanItems.isEmpty {
                        let fm = FileManager.default
                        let homeAppsPrefix = "\(fm.homeDirectoryForCurrentUser.path)/Applications/"
                        let existingFolders = self.state.storageScanItems.filter { item in
                            guard let p = item.path,
                                  !p.hasSuffix(".app"),
                                  !p.hasPrefix("/Applications/"),
                                  !p.hasPrefix(homeAppsPrefix) else { return false }
                            return fm.fileExists(atPath: p)
                        }
                        self.state.storageScanItems = (existingFolders + list).sorted { $0.rawValue > $1.rawValue }
                    }
                    self.state.isLoadingProcesses = false
                }
            }
        }
    }

    private func runManualStorageScan() {

        guard !state.isScanningStorage else { return }
        state.isScanningStorage = true
        state.showAllProcesses = false
        let popWin = popover.contentViewController?.view.window
        let prevLevel = popWin?.level ?? .popUpMenu
        popWin?.level = .floating

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let scanned = autoreleasepool { self.monitor.scanStorageDirectories() }
            let cleanables = autoreleasepool { self.monitor.scanCleanableTargets() }
            let sysBreakdown = autoreleasepool { self.monitor.readSystemStorageBreakdown() }
            DispatchQueue.main.async {
                self.state.storageScanItems = scanned
                self.state.cleanableTargets = cleanables
                self.state.systemStorageBreakdown = sysBreakdown
                self.state.selectedCleanIDs = Set(cleanables.filter { $0.defaultSelected }.map { $0.id })
                self.state.isConfirmingClean = false
                self.state.isScanningStorage = false
                self.popover.contentViewController?.view.window?.level = prevLevel
            }
        }
    }

    private func runSafeClean(ids: [String]) {
        guard !ids.isEmpty, !state.isCleaningStorage else { return }
        state.isCleaningStorage = true
        state.isConfirmingClean = false

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            _ = self.monitor.cleanTargets(ids: ids)
            let updatedCleanables = autoreleasepool { self.monitor.scanCleanableTargets() }
            let updatedScanned = autoreleasepool { self.monitor.scanStorageDirectories() }
            let updatedSys = autoreleasepool { self.monitor.readSystemStorageBreakdown() }
            DispatchQueue.main.async {
                self.state.cleanableTargets = updatedCleanables
                self.state.selectedCleanIDs = Set(updatedCleanables.filter { $0.defaultSelected }.map { $0.id })
                self.state.systemStorageBreakdown = updatedSys
                if !updatedScanned.isEmpty {
                    self.state.storageScanItems = updatedScanned
                }
                self.state.isCleaningStorage = false
                self.refreshMetrics()
            }
        }
    }

    private func togglePopover(for module: MenuBarModule) {
        guard let button = statusItems[module]?.button else { return }

        if popover.isShown && state.activeModule == module {
            popover.performClose(nil)
            return
        }

        state.activeModule = module
        state.isSettingsMode = false
        state.topProcesses = []
        state.showAllProcesses = false

        if popover.isShown {
            popover.performClose(nil)
        }

        if popover.contentViewController == nil {
            popover.contentViewController = NSHostingController(rootView: PopoverView(state: state))
        }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installOutsideClickMonitor()
        refreshTopProcesses(for: module)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
