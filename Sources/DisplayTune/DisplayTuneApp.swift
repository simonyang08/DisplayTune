import SwiftUI

@main
struct DisplayTuneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager = DisplayManager()
    @StateObject private var loginItemManager = LoginItemManager()
    @StateObject private var argyllManager = ArgyllCMSManager()
    @StateObject private var calibrationWindow = CalibrationWindowController()

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(manager)
                .environmentObject(loginItemManager)
                .environmentObject(argyllManager)
                .environmentObject(calibrationWindow)
        } label: {
            Label("DisplayTune", systemImage: "display.2")
        }
        .menuBarExtraStyle(.window)
    }
}
