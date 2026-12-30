import AppKit

enum MenuBarModule: String, CaseIterable {
    case temp
    case cpu
    case gpu
    case ram
    case disk
    case net
}

enum AppLanguage: String, CaseIterable {
    case id = "id"
    case en = "en"

    var label: String {
        switch self {
        case .id: return "ID"
        case .en: return "EN"
        }
    }
}

enum AlertLevel {
    case normal
    case warning
    case danger

    func barGradientColors(isDarkMenuBar: Bool) -> [NSColor] {
        switch self {
        case .normal:
            return []
        case .warning:
            return isDarkMenuBar
                ? [
                    NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.08, alpha: 1.0),
                    NSColor(calibratedRed: 1.00, green: 0.80, blue: 0.16, alpha: 1.0),
                    NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.08, alpha: 1.0)
                ]
                : [
                    NSColor(calibratedRed: 0.85, green: 0.34, blue: 0.03, alpha: 1.0),
                    NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0),
                    NSColor(calibratedRed: 0.85, green: 0.34, blue: 0.03, alpha: 1.0)
                ]
        case .danger:
            return isDarkMenuBar
                ? [
                    NSColor(calibratedRed: 0.94, green: 0.15, blue: 0.15, alpha: 1.0),
                    NSColor(calibratedRed: 1.00, green: 0.42, blue: 0.12, alpha: 1.0),
                    NSColor(calibratedRed: 0.94, green: 0.15, blue: 0.15, alpha: 1.0)
                ]
                : [
                    NSColor(calibratedRed: 0.80, green: 0.09, blue: 0.09, alpha: 1.0),
                    NSColor(calibratedRed: 0.96, green: 0.28, blue: 0.10, alpha: 1.0),
                    NSColor(calibratedRed: 0.80, green: 0.09, blue: 0.09, alpha: 1.0)
                ]
        }
    }

    static func forModule(_ module: MenuBarModule, metrics: SystemMetrics) -> AlertLevel {
        switch module {
        case .temp:
            if metrics.avgTemp >= 75 { return .danger }
            if metrics.avgTemp >= 55 { return .warning }
            return .normal
        case .cpu:
            if metrics.cpuTotal >= 85 { return .danger }
            if metrics.cpuTotal >= 60 { return .warning }
            return .normal
        case .gpu:
            if metrics.gpuUsage >= 85 { return .danger }
            if metrics.gpuUsage >= 60 { return .warning }
            return .normal
        case .ram:
            if metrics.ramPercent >= 90 { return .danger }
            if metrics.ramPercent >= 75 { return .warning }
            return .normal
        case .disk:
            let pct = metrics.diskTotalBytes > 0
                ? (Double(metrics.diskUsedBytes) / Double(metrics.diskTotalBytes) * 100.0)
                : 0
            if pct >= 90 { return .danger }
            if pct >= 75 { return .warning }
            return .normal
        case .net:
            let totalBps = metrics.netUploadBps + metrics.netDownloadBps
            if totalBps >= 50_000_000 { return .danger }
            if totalBps >= 10_000_000 { return .warning }
            return .normal
        }
    }
}

enum AppFontStyle: String, CaseIterable {
    case system = "system"
    case rounded = "rounded"
    case mono = "mono"
    case serif = "serif"

    var nsDesign: NSFontDescriptor.SystemDesign {
        switch self {
        case .system:  return .default
        case .rounded: return .rounded
        case .mono:    return .monospaced
        case .serif:   return .serif
        }
    }
}

enum AppFontScale: String, CaseIterable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var delta: CGFloat {
        switch self {
        case .small:  return -1.0
        case .medium: return 0.0
        case .large:  return 1.5
        }
    }

    var menuBarFactor: CGFloat {
        switch self {
        case .small:  return 0.92
        case .medium: return 1.0
        case .large:  return 1.06
        }
    }
}

enum MenuBarRenderer {
    private static func makeFont(size: CGFloat, weight: NSFont.Weight, style: AppFontStyle, monospacedDigits: Bool) -> NSFont {
        let base = monospacedDigits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
        if style == .system { return base }
        if let desc = base.fontDescriptor.withDesign(style.nsDesign),
           let designed = NSFont(descriptor: desc, size: size) {
            return designed
        }
        return base
    }

    private static func drawAlertLine(width: CGFloat, sidePad: CGFloat, level: AlertLevel, isDarkMenuBar: Bool, pulseBright: Bool) {
        let colors = level.barGradientColors(isDarkMenuBar: isDarkMenuBar)
        guard !colors.isEmpty else { return }

        let alpha: CGFloat = pulseBright ? 1.0 : (level == .danger ? 0.22 : 0.30)
        let adjusted = colors.map { $0.withAlphaComponent(alpha) }
        guard let gradient = NSGradient(colors: adjusted) else { return }

        let lineRect = NSRect(x: sidePad, y: 0.2, width: max(4, width - sidePad * 2), height: 2.0)
        let path = NSBezierPath(roundedRect: lineRect, xRadius: 1.0, yRadius: 1.0)

        if pulseBright {
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowColor = adjusted[1].withAlphaComponent(0.75)
            glow.shadowBlurRadius = 2.5
            glow.shadowOffset = .zero
            glow.set()
            gradient.draw(in: path, angle: 0)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            gradient.draw(in: path, angle: 0)
        }
    }

    static func render(
        module: MenuBarModule,
        metrics: SystemMetrics,
        fontStyle: AppFontStyle = .system,
        fontScale: AppFontScale = .medium,
        isDarkMenuBar: Bool = true,
        pulseBright: Bool = true
    ) -> NSImage {
        let height: CGFloat = 22.0
        let sidePad: CGFloat = 2.5
        let level = AlertLevel.forModule(module, metrics: metrics)
        let useTemplate = (level == .normal)
        let textColor: NSColor = useTemplate
            ? NSColor.black
            : (isDarkMenuBar ? NSColor.white : NSColor(white: 0.06, alpha: 1.0))
        let f = fontScale.menuBarFactor

        let labelFont = makeFont(size: 7.5 * f, weight: .regular, style: fontStyle, monospacedDigits: false)
        let valueFont = makeFont(size: 10.5 * f, weight: .medium, style: fontStyle, monospacedDigits: true)
        let compactValueFont = makeFont(size: 9.0 * f, weight: .medium, style: fontStyle, monospacedDigits: true)

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: textColor
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: valueFont,
            .foregroundColor: textColor
        ]
        let compactValueAttrs: [NSAttributedString.Key: Any] = [
            .font: compactValueFont,
            .foregroundColor: textColor
        ]

        switch module {
        case .temp, .cpu, .gpu, .ram:
            let labelText: String
            let valueText: String
            switch module {
            case .temp:
                labelText = "TEMP"
                valueText = String(format: "%.0f°C", metrics.avgTemp)
            case .cpu:
                labelText = "CPU"
                valueText = String(format: "%.0f%%", metrics.cpuTotal)
            case .gpu:
                labelText = "GPU"
                valueText = String(format: "%.0f%%", metrics.gpuUsage)
            case .ram:
                labelText = "RAM"
                valueText = String(format: "%.0f%%", metrics.ramPercent)
            default:
                labelText = ""
                valueText = ""
            }

            let labelNS = labelText as NSString
            let valueNS = valueText as NSString
            let wLabel = labelNS.size(withAttributes: labelAttrs).width
            let wValue = valueNS.size(withAttributes: valueAttrs).width
            let minW: CGFloat = (module == .temp) ? 29.0 : 25.0
            let contentW = ceil(max(minW, max(wLabel, wValue)))
            let totalW = contentW + sidePad * 2

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                let yShift: CGFloat = (level != .normal) ? 1.2 : 0.0
                labelNS.draw(at: NSPoint(x: sidePad, y: 12.2 + yShift * 0.5), withAttributes: labelAttrs)
                valueNS.draw(at: NSPoint(x: sidePad, y: 0.4 + yShift), withAttributes: valueAttrs)
                if level != .normal {
                    drawAlertLine(width: totalW, sidePad: sidePad, level: level, isDarkMenuBar: isDarkMenuBar, pulseBright: pulseBright)
                }
                return true
            }
            image.isTemplate = useTemplate
            return image

        case .disk:
            let fLabel = "F:" as NSString
            let uLabel = "U:" as NSString
            let freeVal = String(format: "%.1f GB", Double(metrics.diskFreeBytes) / 1_000_000_000.0) as NSString
            let useVal = String(format: "%.1f GB", Double(metrics.diskUsedBytes) / 1_000_000_000.0) as NSString

            let labelW = ceil(max(fLabel.size(withAttributes: labelAttrs).width, uLabel.size(withAttributes: labelAttrs).width))
            let valW = ceil(max(freeVal.size(withAttributes: compactValueAttrs).width, useVal.size(withAttributes: compactValueAttrs).width))
            let gap: CGFloat = 3.0
            let totalW = sidePad + labelW + gap + valW + sidePad

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                let yShift: CGFloat = (level != .normal) ? 1.2 : 0.0
                let topY: CGFloat = 11.2 + yShift * 0.5
                let botY: CGFloat = 1.2 + yShift
                let valX = sidePad + labelW + gap

                fLabel.draw(at: NSPoint(x: sidePad, y: topY + 0.8), withAttributes: labelAttrs)
                uLabel.draw(at: NSPoint(x: sidePad, y: botY + 0.8), withAttributes: labelAttrs)

                let wFree = freeVal.size(withAttributes: compactValueAttrs).width
                let wUse = useVal.size(withAttributes: compactValueAttrs).width
                freeVal.draw(at: NSPoint(x: valX + (valW - wFree), y: topY), withAttributes: compactValueAttrs)
                useVal.draw(at: NSPoint(x: valX + (valW - wUse), y: botY), withAttributes: compactValueAttrs)
                if level != .normal {
                    drawAlertLine(width: totalW, sidePad: sidePad, level: level, isDarkMenuBar: isDarkMenuBar, pulseBright: pulseBright)
                }
                return true
            }
            image.isTemplate = useTemplate
            return image

        case .net:
            let uLabel = "U:" as NSString
            let dLabel = "D:" as NSString
            let upVal = formatSpeed(metrics.netUploadBps) as NSString
            let dnVal = formatSpeed(metrics.netDownloadBps) as NSString

            let labelW = ceil(max(uLabel.size(withAttributes: labelAttrs).width, dLabel.size(withAttributes: labelAttrs).width))
            let minValW: CGFloat = ("999 KB/s" as NSString).size(withAttributes: compactValueAttrs).width
            let valW = ceil(max(minValW, max(upVal.size(withAttributes: compactValueAttrs).width, dnVal.size(withAttributes: compactValueAttrs).width)))
            let gap: CGFloat = 3.0
            let totalW = sidePad + labelW + gap + valW + sidePad

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                let yShift: CGFloat = (level != .normal) ? 1.2 : 0.0
                let topY: CGFloat = 11.2 + yShift * 0.5
                let botY: CGFloat = 1.2 + yShift
                let valX = sidePad + labelW + gap

                uLabel.draw(at: NSPoint(x: sidePad, y: topY + 0.8), withAttributes: labelAttrs)
                dLabel.draw(at: NSPoint(x: sidePad, y: botY + 0.8), withAttributes: labelAttrs)

                let wUp = upVal.size(withAttributes: compactValueAttrs).width
                let wDn = dnVal.size(withAttributes: compactValueAttrs).width
                upVal.draw(at: NSPoint(x: valX + (valW - wUp), y: topY), withAttributes: compactValueAttrs)
                dnVal.draw(at: NSPoint(x: valX + (valW - wDn), y: botY), withAttributes: compactValueAttrs)
                if level != .normal {
                    drawAlertLine(width: totalW, sidePad: sidePad, level: level, isDarkMenuBar: isDarkMenuBar, pulseBright: pulseBright)
                }
                return true
            }
            image.isTemplate = useTemplate
            return image
        }
    }

    static func formatSpeed(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_000_000_000 {
            return String(format: "%.1f GB/s", bytesPerSec / 1_000_000_000)
        } else if bytesPerSec >= 1_000_000 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_000_000)
        } else {
            return String(format: "%.0f KB/s", bytesPerSec / 1_000)
        }
    }
}
