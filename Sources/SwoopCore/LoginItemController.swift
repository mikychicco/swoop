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

    /// Set while macOS is still waiting for the person to approve Swoop.
    public var pendingMessage: String? {
        service.status == .requiresApproval ? Self.approvalMessage : nil
    }

    private static let approvalMessage = "macOS needs your OK first. Allow Swoop in \(whereToLook)."

    public func setEnabled(_ on: Bool) -> LoginItemResult {
        do {
            if on {
                try service.register()
                if service.status == .requiresApproval {
                    // Keep the registration: macOS lists it so the person can approve it.
                    return LoginItemResult(isEnabled: false, message: Self.approvalMessage)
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
