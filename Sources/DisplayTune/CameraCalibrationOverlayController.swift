import AppKit
import CoreGraphics
import DisplayTuneCameraProtocol
import SwiftUI

@MainActor
final class CameraCalibrationOverlayController {
    fileprivate final class PatchState: ObservableObject {
        @Published var patch: CameraCalibrationPatch = .middleGray
        @Published var colorTarget: VisualMatchColorTarget = .sRGB
        @Published var sequenceIndex = 0
        @Published var sequenceCount = CameraCalibrationPatch.calibrationSequence.count
        @Published var targetTitle = "目标显示器"
    }

    private let state = PatchState()
    private var window: NSWindow?
    private var displayID: CGDirectDisplayID?

    func show(
        on displayID: CGDirectDisplayID,
        targetTitle: String,
        patch: CameraCalibrationPatch,
        colorTarget: VisualMatchColorTarget,
        sequenceIndex: Int,
        sequenceCount: Int
    ) -> Bool {
        guard let screen = NSScreen.screens.first(where: {
            screenDisplayID($0) == displayID
        }) else {
            return false
        }
        state.patch = patch
        state.colorTarget = colorTarget
        state.sequenceIndex = sequenceIndex
        state.sequenceCount = sequenceCount
        state.targetTitle = targetTitle

        if self.displayID != displayID || window == nil {
            close()
            let visible = screen.visibleFrame
            let frame = CGRect(
                x: visible.minX + visible.width * 0.04,
                y: visible.minY + visible.height * 0.04,
                width: visible.width * 0.92,
                height: visible.height * 0.92
            )
            let panel = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            panel.level = .normal
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.backgroundColor = .black
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(
                rootView: CameraCalibrationPatchView(state: state)
            )
            window = panel
            self.displayID = displayID
        }
        window?.orderFrontRegardless()
        return true
    }

    func close() {
        window?.close()
        window = nil
        displayID = nil
    }

    private func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

private struct CameraCalibrationPatchView: View {
    @ObservedObject var state: CameraCalibrationOverlayController.PatchState

    var body: some View {
        let rgb = state.patch.nominalRGB
        let patchColor = switch state.colorTarget {
        case .appleDisplayP3:
            Color(
                .displayP3,
                red: rgb.red,
                green: rgb.green,
                blue: rgb.blue,
                opacity: 1
            )
        case .sRGB, .panelAccurate:
            Color(
                .sRGB,
                red: rgb.red,
                green: rgb.green,
                blue: rgb.blue,
                opacity: 1
            )
        }
        ZStack {
            Color.black
            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.targetTitle)
                            .font(.system(size: 18, weight: .bold))
                        Text("保持 iPhone 与屏幕垂直，并让取景框中心覆盖色块")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(state.sequenceIndex + 1) / \(state.sequenceCount)")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(.white)

                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(patchColor)
                    .overlay {
                        CameraAlignmentReticle()
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(.white.opacity(0.28), lineWidth: 1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("\(state.patch.title) · 自动采集多帧并检查曝光、噪声与裁切")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(24)
        }
    }
}

private struct CameraAlignmentReticle: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * 0.42
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(.white.opacity(0.52), style: StrokeStyle(
                        lineWidth: 2,
                        dash: [9, 7]
                    ))
                    .frame(width: side, height: side)
                Circle()
                    .stroke(.white.opacity(0.65), lineWidth: 1.5)
                    .frame(width: 28, height: 28)
                Rectangle()
                    .fill(.white.opacity(0.55))
                    .frame(width: 42, height: 1)
                Rectangle()
                    .fill(.white.opacity(0.55))
                    .frame(width: 1, height: 42)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
