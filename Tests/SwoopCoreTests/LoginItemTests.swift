import Testing
@testable import SwoopCore

private final class FakeLoginService: LoginItemService {
    struct Failure: Error {}
    var status: LoginItemStatus = .notRegistered
    var registerResult: LoginItemStatus = .enabled
    var fails = false
    var registerCalls = 0

    func register() throws {
        registerCalls += 1
        if fails { throw Failure() }
        status = registerResult
    }

    func unregister() throws {
        if fails { throw Failure() }
        status = .notRegistered
    }
}

@Suite struct LoginItemTests {
    @Test func defaultIsOffAndNothingRegistered() {
        let fake = FakeLoginService()
        #expect(!(LoginItemController(service: fake).isEnabled))
        #expect(fake.registerCalls == 0)
    }

    @Test func enabledStateIsReadBack() {
        let fake = FakeLoginService()
        fake.status = .enabled
        #expect(LoginItemController(service: fake).isEnabled)
    }

    @Test func turningOnAndOff() {
        let fake = FakeLoginService()
        let controller = LoginItemController(service: fake)
        #expect(controller.setEnabled(true) == LoginItemResult(isEnabled: true, message: nil))
        #expect(controller.setEnabled(false) == LoginItemResult(isEnabled: false, message: nil))
    }

    @Test func requiresApprovalRevertsWithMessage() {
        let fake = FakeLoginService()
        fake.registerResult = .requiresApproval
        let result = LoginItemController(service: fake).setEnabled(true)
        #expect(!(result.isEnabled))
        #expect(result.message?.contains("System Settings > General > Login Items") ?? false)
        #expect(fake.status == .requiresApproval)
    }

    @Test func pendingApprovalIsShownOnOpen() {
        let fake = FakeLoginService()
        fake.status = .requiresApproval
        let controller = LoginItemController(service: fake)
        #expect(!controller.isEnabled)
        #expect(controller.pendingMessage?.contains("System Settings > General > Login Items") ?? false)
    }

    @Test func failingUnregisterKeepsRealStateWithMessage() {
        let fake = FakeLoginService()
        fake.status = .enabled
        fake.fails = true
        let result = LoginItemController(service: fake).setEnabled(false)
        #expect(result.isEnabled)
        #expect(result.message != nil)
    }

    @Test func errorRevertsWithMessage() {
        let fake = FakeLoginService()
        fake.fails = true
        let result = LoginItemController(service: fake).setEnabled(true)
        #expect(!(result.isEnabled))
        #expect(result.message?.contains("System Settings > General > Login Items") ?? false)
    }
}
