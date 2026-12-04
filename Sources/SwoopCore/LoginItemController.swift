import Foundation

public enum LoginItemStatus: Equatable, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
}

/// The system side of "open at login". The app implements it with SMAppService.
public protocol LoginItemService {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

public struct LoginItemResult: Equatable, Sendable {
    /// What the toggle should show now.
    public let isEnabled: Bool
    /// Plain message to show when the change did not happen.
    public let message: String?

    public init(isEnabled: Bool, message: String?) {
        self.isEnabled = isEnabled
        self.message = message
    }
}

/// Decides what the "Open at login" toggle shows and says. Holds no state of its own:
/// the real state is always read back from the service.
public struct LoginItemController {
    public static let whereToLook = "System Settings > General > Login Items"

    private let service: LoginItemService

    public init(service: LoginItemService) {
        self.service = service
    }

    /// The real state, for when Settings opens.
    public var isEnabled: Bool { service.status == .enabled }

    public func setEnabled(_ on: Bool) -> LoginItemResult {
        do {
            if on {
                try service.register()
                if service.status == .requiresApproval {
                    try? service.unregister()
                    return LoginItemResult(
                        isEnabled: false,
                        message: "macOS needs your OK first. Allow Swoop in \(Self.whereToLook).")
                }
            } else {
                try service.unregister()
            }
            return LoginItemResult(isEnabled: isEnabled, message: nil)
        } catch {
            return LoginItemResult(
                isEnabled: isEnabled,
                message: "Couldn't change this. You can set it in \(Self.whereToLook).")
        }
    }
}
