import AppKit
import CoreGraphics
import SwiftUI

enum VisualMatchColorTarget: Equatable {
    case appleDisplayP3
    case sRGB
    case panelAccurate
}

enum VisualMatchPatch: String, CaseIterable, Identifiable {
    case white
    case middleGray
    case shadow
    case skin
    case red
    case green
    case blue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "高光白"
        case .middleGray: return "中性灰"
        case .shadow: return "暗部灰"
        case .skin: return "肤色色块"
        case .red: return "红色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        }
    }

    var components: (red: Double, green: Double, blue: Double) {
        switch self {
        case .white: return (0.92, 0.92, 0.92)
        case .middleGray: return (0.50, 0.50, 0.50)
        case .shadow: return (0.18, 0.18, 0.18)
        case .skin: return (0.72, 0.45, 0.34)
        case .red: return (0.78, 0.10, 0.08)
        case .green: return (0.10, 0.72, 0.18)
        case .blue: return (0.08, 0.18, 0.78)
        }
    }
}

@MainActor
final class VisualMatchOverlayController {
    enum PresentationMode {
        case macBuiltInReference
        case externalReferenceRequired
    }

    fileprivate final class PatchState: ObservableObject {
        @Published var patch: VisualMatchPatch = .middleGray
        @Published var colorTarget: VisualMatchColorTarget = .panelAccurate
    }

    private let state = PatchState()
    private var windows: [NSWindow] = []

    func show(
        externalDisplayID: CGDirectDisplayID,
        displayName: String,
        colorTarget: VisualMatchColorTarget
    ) -> PresentationMode? {
        close()
        guard
            let targetScreen = NSScreen.screens.first(where: {
                screenDisplayID($0) == externalDisplayID
            })
        else {
            return nil
        }
        state.colorTarget = colorTarget

        windows = [
            makeWindow(
                on: targetScreen,
                roleTitle: "\(displayName) 目标",
                roleDetail: "使用校准窗口调节 RGB、亮度与 Gamma",
                alignLeft: false
            )
        ]
        let mode: PresentationMode
        if let referenceScreen = NSScreen.screens.first(where: {
            screenDisplayID($0).map { CGDisplayIsBuiltin($0) != 0 } ?? false
        }) {
            windows.insert(
                makeWindow(
                    on: referenceScreen,
                    roleTitle: "Mac 内建屏参考",
                    roleDetail: "不要调节这块屏幕",
                    alignLeft: true
                ),
                at: 0
            )
            mode = .macBuiltInReference
        } else {
            mode = .externalReferenceRequired
        }
        windows.forEach { $0.orderFrontRegardless() }
        return mode
    }

    func selectPatch(_ patch: VisualMatchPatch) {
        state.patch = patch
    }

    func close() {
        windows.forEach { $0.close() }
        windows.removeAll()
    }

    private func makeWindow(
        on screen: NSScreen,
        roleTitle: String,
        roleDetail: String,
        alignLeft: Bool
    ) -> NSWindow {
        let visible = screen.visibleFrame
        let size = CGSize(
            width: min(
                max(visible.width * (alignLeft ? 0.46 : 0.62), 460),
                alignLeft ? 760 : 900
            ),
            height: min(max(visible.height * 0.68, 520), 850)
        )
        let frame = CGRect(
            x: alignLeft
                ? visible.minX + 18
                : visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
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
        panel.hasShadow = true
        panel.backgroundColor = .black
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(
            rootView: VisualMatchPatchView(
                state: state,
                roleTitle: roleTitle,
                roleDetail: roleDetail
            )
        )
        return panel
    }

    private func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

private struct VisualMatchPatchView: View {
    @ObservedObject var state: VisualMatchOverlayController.PatchState
    let roleTitle: String
    let roleDetail: String

    var body: some View {
        let components = state.patch.components
        let patchColor = switch state.colorTarget {
        case .appleDisplayP3:
            Color(
                .displayP3,
                red: components.red,
                green: components.green,
                blue: components.blue,
                opacity: 1
            )
        case .sRGB, .panelAccurate:
            Color(
                .sRGB,
                red: components.red,
                green: components.green,
                blue: components.blue,
                opacity: 1
            )
        }
        ZStack {
            Color(.sRGB, white: 0.12, opacity: 1)
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Text(roleTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                    Text(roleDetail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                }

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(patchColor)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(.white.opacity(0.15), lineWidth: 1)
                    }
                    .padding(.horizontal, 44)
                    .frame(maxHeight: .infinity)

                Text(patchDetail)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(28)
        }
    }

    private var patchDetail: String {
        switch state.colorTarget {
        case .appleDisplayP3:
            return "\(state.patch.title) · 两块屏幕显示完全相同的 Display P3 数值"
        case .sRGB:
            return "\(state.patch.title) · 两块屏幕显示完全相同的 sRGB 数值"
        case .panelAccurate:
            return "\(state.patch.title) · 保留目标显示器原生色域映射"
        }
    }
}
