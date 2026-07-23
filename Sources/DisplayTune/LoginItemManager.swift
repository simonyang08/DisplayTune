import Foundation
import ServiceManagement

enum LoginItemState: Equatable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable
    case failed(String)

    var isEnabled: Bool {
        self == .enabled || self == .requiresApproval
    }

    var detail: String {
        switch self {
        case .disabled: return "登录后不会自动启动"
        case .enabled: return "已在登录时自动启动"
        case .requiresApproval: return "请在系统设置中允许后台项目"
        case .unavailable: return "请从打包后的 .app 中设置"
        case let .failed(message): return message
        }
    }
}

@MainActor
final class LoginItemManager: ObservableObject {
    @Published private(set) var state: LoginItemState = .disabled

    init() {
        refresh()
    }

    func refresh() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            state = .unavailable
            return
        }

        switch SMAppService.mainApp.status {
        case .notRegistered:
            state = .disabled
        case .enabled:
            state = .enabled
        case .requiresApproval:
            state = .requiresApproval
        case .notFound:
            state = .unavailable
        @unknown default:
            state = .unavailable
        }
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
