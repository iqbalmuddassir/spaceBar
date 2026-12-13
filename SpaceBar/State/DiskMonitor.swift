import AppKit
import Observation
import SwiftUI

enum DiskLevel: Equatable {
    case healthy
    case warning
    case critical

    var color: Color {
        switch self {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    var nsColor: NSColor {
        switch self {
        case .healthy: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
    }

    var label: String {
        switch self {
        case .healthy: "Plenty of space"
        case .warning: "Running low"
        case .critical: "Critically low"
        }
    }
}

struct DiskSnapshot: Equatable {
    let freeBytes: UInt64
    let totalBytes: UInt64

    var freeFraction: Double {
        totalBytes > 0 ? min(1, Double(freeBytes) / Double(totalBytes)) : 1
    }

    var usedBytes: UInt64 {
        totalBytes > freeBytes ? totalBytes - freeBytes : 0
    }

    static func startupVolume() -> DiskSnapshot? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity, total > 0
        else { return nil }
        return DiskSnapshot(freeBytes: UInt64(max(0, free)), totalBytes: UInt64(total))
    }
}

@MainActor
@Observable
final class DiskMonitor {
    private(set) var snapshot: DiskSnapshot?
    @ObservationIgnored private let read: () -> DiskSnapshot?
    @ObservationIgnored private var timer: Timer?

    init(read: @escaping () -> DiskSnapshot? = DiskSnapshot.startupVolume) {
        self.read = read
        snapshot = read()
    }

    func start(interval: TimeInterval = 15) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        timer.tolerance = interval / 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() async {
        let read = read
        let latest = await BackgroundWork.run { read() }
        if let latest, latest != snapshot {
            snapshot = latest
        }
    }

    func refreshAfterCleaning() {
        Task {
            for delay in [0.0, 1.0, 3.0] {
                try? await Task.sleep(for: .seconds(delay))
                await refresh()
            }
        }
    }
}

struct Pill: Equatable {
    let text: String
    let level: DiskLevel
    let isSolid: Bool
    let fillSteps: Int
    let minimumWidth: CGFloat

    @MainActor
    init(snapshot: DiskSnapshot?, settings: AppSettings) {
        guard let snapshot else {
            text = "…"
            level = .healthy
            isSolid = false
            fillSteps = 0
            minimumWidth = 44
            return
        }
        let fraction = snapshot.freeFraction
        text = settings.showPercentageInPill
            ? "\(Int((fraction * 100).rounded()))%"
            : ByteFormatting.compactFreeSpace(from: snapshot.freeBytes)
        level = settings.level(forFreeFraction: fraction)
        isSolid = settings.pillStyle == .solid && (level == .critical || !settings.fullColorOnlyWhenCritical)
        fillSteps = Int((fraction * 40).rounded())
        minimumWidth = settings.showPercentageInPill ? 44 : 64
    }

    var accessibilityLabel: String {
        "\(text) free, \(level.label)"
    }

    func image() -> NSImage {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let label = text as NSString
        let textSize = label.size(withAttributes: [.font: font])
        let height: CGFloat = 16
        let width = max(minimumWidth, ceil(textSize.width) + 16)
        let fraction = CGFloat(fillSteps) / 40
        let accent = level.nsColor
        let isSolid = isSolid
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { bounds in
            let radius = height / 2
            NSColor.labelColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            if isSolid {
                accent.setFill()
                let fill = NSRect(x: 0, y: 0, width: max(height, width * fraction), height: height)
                NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
            } else {
                accent.withAlphaComponent(0.2).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            }
            let origin = NSPoint(x: (width - textSize.width) / 2, y: (height - textSize.height) / 2 - 0.5)
            guard isSolid else {
                label.draw(at: origin, withAttributes: [.font: font, .foregroundColor: accent])
                return true
            }
            let filled = max(height, width * fraction)
            let parts: [(NSRect, NSColor)] = [
                (NSRect(x: 0, y: 0, width: filled, height: height), .white),
                (NSRect(x: filled, y: 0, width: width - filled, height: height), .labelColor)
            ]
            for (clip, color) in parts where clip.width > 0 {
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect: clip).addClip()
                label.draw(at: origin, withAttributes: [.font: font, .foregroundColor: color])
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = accessibilityLabel
        return image
    }
}
