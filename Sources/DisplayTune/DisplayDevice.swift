import CoreGraphics
import DisplayTuneCore
import Foundation

struct DisplayDevice: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let name: String
    let vendorID: UInt32
    let modelID: UInt32
    let serialNumber: UInt32
    let isBuiltIn: Bool
    let bounds: CGRect
    let modes: [DisplayModeDescriptor]
    let currentMode: DisplayModeDescriptor?

    var profileKey: String {
        if serialNumber != 0 {
            return "\(vendorID)-\(modelID)-\(serialNumber)"
        }
        return "\(vendorID)-\(modelID)-\(name)"
    }

    var isTargetMonitor: Bool {
        strategy.id == "vg2481-4k"
    }

    var characteristics: DisplayCharacteristics {
        DisplayCharacteristics.analyze(
            modes: modes,
            current: currentMode
        )
    }

    var strategy: ResolvedMonitorStrategy {
        MonitorStrategyCatalog.resolve(
            identity: DisplayIdentity(
                vendorID: vendorID,
                modelID: modelID,
                name: name
            ),
            characteristics: characteristics
        )
    }

    var isVirtualDisplay: Bool {
        // CoreGraphics uses the four-character placeholders "unkn"/"virt"
        // when only a headless/remote virtual framebuffer is available.
        (vendorID == 0x756E_6B6E && modelID == 0x7669_7274) ||
            (
                serialNumber == 0 &&
                modes.count == 1 &&
                currentMode?.ioDisplayModeID == 0
            )
    }

    var nativeSummary: String {
        guard let currentMode else {
            return "\(Int(bounds.width)) × \(Int(bounds.height))"
        }
        return "\(currentMode.resolutionLabel) · \(currentMode.refreshRateLabel)"
    }
}
