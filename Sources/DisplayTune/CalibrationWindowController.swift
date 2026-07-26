import AppKit
import CoreGraphics
import SwiftUI

@MainActor
final class CalibrationWindowController: NSObject, ObservableObject, NSWindowDelegate {
    private weak var displayManager: DisplayManager?
    private let cameraCalibration = CameraCalibrationManager()
    private let continuityCamera = ContinuityCameraManager()
    private let cameraPeer = CameraPeerReceiver()
    private var window: NSWindow?

    func show(
        displayManager: DisplayManager,
        argyllManager: ArgyllCMSManager
    ) {
        self.displayManager = displayManager
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = CalibrationStudioView()
            .environmentObject(displayManager)
            .environmentObject(argyllManager)
            .environmentObject(cameraCalibration)
            .environmentObject(continuityCamera)
            .environmentObject(cameraPeer)
        let controller = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: controller)
        window.title = "DisplayTune 显示器校准"
        window.setContentSize(NSSize(width: 780, height: 880))
        window.minSize = NSSize(width: 720, height: 760)
        window.styleMask = [
            .titled,
            .closable,
            .miniaturizable,
            .resizable
        ]
        window.isReleasedWhenClosed = false
        if let builtInScreen = NSScreen.screens.first(where: { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else {
                return false
            }
            return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0
        }) {
            let visible = builtInScreen.visibleFrame
            let frame = CGRect(
                x: visible.maxX - 800,
                y: visible.midY - 440,
                width: 780,
                height: 880
            )
            window.setFrame(frame, display: false)
        } else {
            window.center()
        }
        window.level = .floating
        window.hidesOnDeactivate = false
        window.delegate = self
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if displayManager?.isVisualMatchActive == true {
            displayManager?.cancelVisualMatchSession()
        }
        cameraCalibration.cancel(clearResult: true)
        displayManager?.cancelCameraCalibrationSession()
        continuityCamera.stop()
        cameraPeer.stopAdvertising()
        window = nil
    }
}
