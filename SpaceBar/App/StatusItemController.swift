import AppKit
import Observation
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    static let panelSize = NSSize(width: 420, height: 620)

    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var panel: NSPanel?
    private var outsideClickMonitor: Any?
    private var pill: Pill?

    init(model: AppModel) {
        self.model = model
        super.init()
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(togglePanel)
            button.setAccessibilityHelp("Click to open the cleanup panel.")
        }
        trackPill()
    }

    private func trackPill() {
        let next = withObservationTracking {
            Pill(snapshot: model.disk.snapshot, settings: model.settings)
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackPill() }
        }
        guard next != pill, let button = statusItem.button else { return }
        pill = next
        button.image = next.image()
        button.toolTip = next.accessibilityLabel
        button.setAccessibilityLabel("SpaceBar, \(next.accessibilityLabel)")
    }

    @objc private func togglePanel() {
        if panel?.isVisible == true {
            if !model.blocksDismiss {
                closePanel()
            }
        } else {
            openPanel()
        }
    }

    private func openPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let hosting = NSHostingView(rootView: PanelView().environment(model))
        hosting.frame = NSRect(origin: .zero, size: Self.panelSize)

        let panel = KeyPanel(
            contentRect: hosting.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        panel.onCancel = { [weak self] in
            guard let self, !model.blocksDismiss else { return }
            closePanel()
        }

        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(
            max(anchor.midX - Self.panelSize.width / 2, visible.minX + 8),
            visible.maxX - Self.panelSize.width - 8
        )
        panel.setFrameOrigin(NSPoint(x: x, y: anchor.minY - Self.panelSize.height - 6))

        model.panelOpened()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.panel = panel

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown,
            .rightMouseDown
        ]) { [weak self] _ in
            Task { @MainActor in self?.handleOutsideClick() }
        }
    }

    private func handleOutsideClick() {
        guard let panel, panel.isVisible, !model.blocksDismiss,
              !panel.frame.contains(NSEvent.mouseLocation) else { return }
        closePanel()
    }

    private func closePanel() {
        model.panelClosed()
        panel?.orderOut(nil)
        panel = nil
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
        }
        outsideClickMonitor = nil
    }
}

private final class KeyPanel: NSPanel {
    var onCancel: () -> Void = { }

    override var canBecomeKey: Bool {
        true
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel()
    }
}
