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
    private var pulseTimer: Timer?
    private var pulseTimerInterval: TimeInterval = 0
    private var pulseTickCount: Int = 0
    private var dangerPulseBright: Bool = true
    private var warningPulseBright: Bool = true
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

                let clickView = InstantClickView(frame: button.bounds)
                clickView.autoresizingMask = [.width, .height]
                clickView.onClick = { [weak self] in
                    self?.togglePopover(for: module)
                }
                button.addSubview(clickView)
            }
            statusItems[module] = item
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.appearance = nil
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: PopoverView(state: state))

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

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
        state.topProcesses = []
        state.isSettingsMode = false
        state.showAllProcesses = false
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown, !self.state.isScanningStorage else { return }
            self.popover.performClose(nil)
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    private func renderModule(_ module: MenuBarModule, item: NSStatusItem) {
        let level = AlertLevel.forModule(module, metrics: state.metrics)
        let bright = (level == .danger) ? dangerPulseBright : warningPulseBright
        let isDark = item.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        item.button?.image = MenuBarRenderer.render(
            module: module,
            metrics: state.metrics,
            fontStyle: state.fontStyle,
            fontScale: state.fontScale,
            isDarkMenuBar: isDark,
            pulseBright: bright
        )
    }

    private func redrawMenuBar() {
        var hasDanger = false
        var hasWarning = false
        for (module, item) in statusItems where item.isVisible {
            let level = AlertLevel.forModule(module, metrics: state.metrics)
            if level == .danger { hasDanger = true }
            else if level == .warning { hasWarning = true }
            renderModule(module, item: item)
        }
        syncPulseTimer(hasDanger: hasDanger, hasWarning: hasWarning)
    }

    private func syncPulseTimer(hasDanger: Bool, hasWarning: Bool) {
        let needed: TimeInterval = hasDanger ? 0.5 : (hasWarning ? 1.4 : 0)
        if needed == pulseTimerInterval { return }
        pulseTimer?.invalidate()
        pulseTimer = nil
        pulseTimerInterval = needed
        pulseTickCount = 0
        guard needed > 0 else { return }

        let t = Timer.scheduledTimer(withTimeInterval: needed, repeats: true) { [weak self] _ in
            self?.handlePulseTick()
        }
        RunLoop.main.add(t, forMode: .common)
        pulseTimer = t
    }

    private func handlePulseTick() {
        pulseTickCount &+= 1
        if pulseTimerInterval <= 0.6 {
            dangerPulseBright.toggle()
            if pulseTickCount % 3 == 0 {
                warningPulseBright.toggle()
            }
        } else {
            warningPulseBright.toggle()
        }
        for (module, item) in statusItems where item.isVisible {
            let level = AlertLevel.forModule(module, metrics: state.metrics)
            if level != .normal {
                renderModule(module, item: item)
            }
        }
    }

    private func refreshMetrics() {
        if isSamplingMetrics { return }
        isSamplingMetrics = true

        sampleQueue.async { [weak self] in
            guard let self else { return }
            let sampled = self.monitor.sample()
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
            let list: [ProcessUsage]
            switch module {
            case .temp, .cpu: list = self.monitor.readTopCPU()
            case .gpu:        list = self.monitor.readTopGPU()
            case .ram:        list = self.monitor.readTopRAM()
            case .disk:       list = self.monitor.readTopDisk()
            case .net:        list = self.monitor.readTopNetwork()
            }
            DispatchQueue.main.async {
                self.isRefreshingProcesses = false
                if self.state.activeModule == module {
                    self.state.topProcesses = list
                    self.state.isLoadingProcesses = false
                }
            }
        }
    }

    private func runManualStorageScan() {

        guard !state.isScanningStorage else { return }
        state.isScanningStorage = true
        state.showAllProcesses = false
        popover.behavior = .applicationDefined
        let popWin = popover.contentViewController?.view.window
        let prevLevel = popWin?.level ?? .popUpMenu
        popWin?.level = .floating

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let scanned = self.monitor.scanStorageDirectories()
            DispatchQueue.main.async {
                self.state.storageScanItems = scanned
                self.state.isScanningStorage = false
                self.popover.contentViewController?.view.window?.level = prevLevel
                self.popover.behavior = .transient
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
