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

    func flameColor(isDarkMenuBar: Bool) -> NSColor {
        switch self {
        case .normal:  return NSColor.clear
        case .warning: return isDarkMenuBar
            ? NSColor(calibratedRed: 0.99, green: 0.62, blue: 0.14, alpha: 1.0)
            : NSColor(calibratedRed: 0.90, green: 0.38, blue: 0.04, alpha: 1.0)
        case .danger:  return isDarkMenuBar
            ? NSColor(calibratedRed: 1.00, green: 0.27, blue: 0.23, alpha: 1.0)
            : NSColor(calibratedRed: 0.86, green: 0.15, blue: 0.15, alpha: 1.0)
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

    private static func drawFlame(in rect: NSRect, color: NSColor) {
        let cfg = NSImage.SymbolConfiguration(pointSize: rect.height, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        if let sym = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            sym.draw(in: rect)
        }
    }

    static func render(
        module: MenuBarModule,
        metrics: SystemMetrics,
        fontStyle: AppFontStyle = .system,
        fontScale: AppFontScale = .medium,
        isDarkMenuBar: Bool = true
    ) -> NSImage {
        let height: CGFloat = 22.0
        let sidePad: CGFloat = 2.5
        let level = AlertLevel.forModule(module, metrics: metrics)
        let useTemplate = (level == .normal)
        let textColor: NSColor = useTemplate
            ? NSColor.black
            : (isDarkMenuBar ? NSColor.white : NSColor(white: 0.06, alpha: 1.0))
        let flameColor = level.flameColor(isDarkMenuBar: isDarkMenuBar)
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
            let flameW: CGFloat = (level != .normal) ? 8.5 : 0.0
            let flameGap: CGFloat = (level != .normal) ? 2.0 : 0.0
            let topRowW = wLabel + flameGap + flameW
            let minW: CGFloat = (module == .temp) ? 29.0 : 25.0
            let contentW = ceil(max(minW, max(topRowW, wValue)))
            let totalW = contentW + sidePad * 2

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                labelNS.draw(at: NSPoint(x: sidePad, y: 12.2), withAttributes: labelAttrs)
                if level != .normal {
                    drawFlame(in: NSRect(x: sidePad + wLabel + flameGap, y: 12.4, width: flameW, height: 8.5), color: flameColor)
                }
                valueNS.draw(at: NSPoint(x: sidePad, y: 0.2), withAttributes: valueAttrs)
                return true
            }
            image.isTemplate = useTemplate
            return image

        case .disk:
            let fLabel = "F:" as NSString
            let uLabel = "U:" as NSString
            let freeVal = String(format: "%.1f GB", Double(metrics.diskFreeBytes) / 1_000_000_000.0) as NSString
            let useVal = String(format: "%.1f GB", Double(metrics.diskUsedBytes) / 1_000_000_000.0) as NSString

            let flameW: CGFloat = (level != .normal) ? 9.5 : 0.0
            let flameGap: CGFloat = (level != .normal) ? 2.5 : 0.0
            let labelW = ceil(max(fLabel.size(withAttributes: labelAttrs).width, uLabel.size(withAttributes: labelAttrs).width))
            let valW = ceil(max(freeVal.size(withAttributes: compactValueAttrs).width, useVal.size(withAttributes: compactValueAttrs).width))
            let gap: CGFloat = 3.0
            let totalW = sidePad + flameW + flameGap + labelW + gap + valW + sidePad

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                let topY: CGFloat = 11.2
                let botY: CGFloat = 1.2
                let labelX = sidePad + flameW + flameGap
                let valX = labelX + labelW + gap

                if level != .normal {
                    drawFlame(in: NSRect(x: sidePad, y: 6.0, width: flameW, height: 10.0), color: flameColor)
                }
                fLabel.draw(at: NSPoint(x: labelX, y: topY + 0.8), withAttributes: labelAttrs)
                uLabel.draw(at: NSPoint(x: labelX, y: botY + 0.8), withAttributes: labelAttrs)

                let wFree = freeVal.size(withAttributes: compactValueAttrs).width
                let wUse = useVal.size(withAttributes: compactValueAttrs).width
                freeVal.draw(at: NSPoint(x: valX + (valW - wFree), y: topY), withAttributes: compactValueAttrs)
                useVal.draw(at: NSPoint(x: valX + (valW - wUse), y: botY), withAttributes: compactValueAttrs)
                return true
            }
            image.isTemplate = useTemplate
            return image

        case .net:
            let uLabel = "U:" as NSString
            let dLabel = "D:" as NSString
            let upVal = formatSpeed(metrics.netUploadBps) as NSString
            let dnVal = formatSpeed(metrics.netDownloadBps) as NSString

            let flameW: CGFloat = (level != .normal) ? 9.5 : 0.0
            let flameGap: CGFloat = (level != .normal) ? 2.5 : 0.0
            let labelW = ceil(max(uLabel.size(withAttributes: labelAttrs).width, dLabel.size(withAttributes: labelAttrs).width))
            let minValW: CGFloat = ("999 KB/s" as NSString).size(withAttributes: compactValueAttrs).width
            let valW = ceil(max(minValW, max(upVal.size(withAttributes: compactValueAttrs).width, dnVal.size(withAttributes: compactValueAttrs).width)))
            let gap: CGFloat = 3.0
            let totalW = sidePad + flameW + flameGap + labelW + gap + valW + sidePad

            let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
                let topY: CGFloat = 11.2
                let botY: CGFloat = 1.2
                let labelX = sidePad + flameW + flameGap
                let valX = labelX + labelW + gap

                if level != .normal {
                    drawFlame(in: NSRect(x: sidePad, y: 6.0, width: flameW, height: 10.0), color: flameColor)
                }
                uLabel.draw(at: NSPoint(x: labelX, y: topY + 0.8), withAttributes: labelAttrs)
                dLabel.draw(at: NSPoint(x: labelX, y: botY + 0.8), withAttributes: labelAttrs)

                let wUp = upVal.size(withAttributes: compactValueAttrs).width
                let wDn = dnVal.size(withAttributes: compactValueAttrs).width
                upVal.draw(at: NSPoint(x: valX + (valW - wUp), y: topY), withAttributes: compactValueAttrs)
                dnVal.draw(at: NSPoint(x: valX + (valW - wDn), y: botY), withAttributes: compactValueAttrs)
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
