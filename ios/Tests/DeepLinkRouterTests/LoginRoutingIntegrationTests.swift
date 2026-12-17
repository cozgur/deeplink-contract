import XCTest
import DeepLinkRouter
import DemoAuth

private struct SessionAuthState: AuthStateProvider {
    let session: DemoSession

    var isAuthenticated: Bool {
        session.isAuthenticated
    }
}

private final class DemoConsumer {
    private let router: DeepLinkRouter
    private(set) var decisions: [RoutingResult] = []

    init(session: DemoSession) {
        router = DeepLinkRouter(authState: SessionAuthState(session: session))

        // Resume when the session is ready, even if the callback arrived early.
        session.onAuthenticated = { [weak self] in
            self?.resumePendingLink()
        }
    }

    func openLink(_ url: String) {
        decisions.append(router.handle(url: url))
    }

    func loginCallbackReceived() {
        resumePendingLink()
    }

    private func resumePendingLink() {
        if let result = router.completeLogin() {
            decisions.append(result)
        }
    }
}

final class LoginRoutingIntegrationTests: XCTestCase {
    func testSessionUpdateResumesLinkAfterEarlyLoginCallback() {
        let session = DemoSession()
        let consumer = DemoConsumer(session: session)

        consumer.openLink("https://bank.example/transfer?recipient=123")
        XCTAssertEqual(consumer.decisions.map(\.action), ["require_login"])

        consumer.loginCallbackReceived()
        XCTAssertEqual(
            consumer.decisions.map(\.action),
            ["require_login"],
            "An early login callback must not open the transfer screen"
        )

        session.publishAuthenticatedSession()
        XCTAssertEqual(
            consumer.decisions.map(\.action),
            ["require_login", "navigate"]
        )
        XCTAssertEqual(
            consumer.decisions.last?.target,
            ["route": "transfer", "recipient": "123"]
        )

        consumer.loginCallbackReceived()
        XCTAssertEqual(
            consumer.decisions.map(\.action),
            ["require_login", "navigate"],
            "A repeated callback must not reopen the transfer screen"
        )
    }
}
