import XCTest
import Foundation
import DeepLinkRouter


//the test changes auth state directly to simulate a successful login
private final class FakeAuthStateProvider: AuthStateProvider {
    var isAuthenticated = false
}

final class ContractTests: XCTestCase {
    
    private struct Fixture: Decodable {
        let schemaVersion: Int
        let scenarios: [Scenario]
    }

    private struct Scenario: Decodable {
        let id: String
        let url: String
        let authenticated: Bool
        let expected: RoutingResult
        let expectedAfterLogin: RoutingResult?
    }
    
    func testSharedDeepLinkContract() throws {
        // Resolve the shared fixture from the repository root.
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("contract", isDirectory: true)
            .appendingPathComponent("deeplink-scenarios.json")

        let data = try Data(contentsOf: fixtureURL)
        let fixture = try JSONDecoder().decode(Fixture.self, from: data)

        guard fixture.schemaVersion == 1 else {
            XCTFail("Unsupported contract schema version: \(fixture.schemaVersion)")
            return
        }

        XCTAssertFalse(fixture.scenarios.isEmpty, "Contract fixture is empty")

        for scenario in fixture.scenarios {
            let auth = FakeAuthStateProvider()
            auth.isAuthenticated = scenario.authenticated
            let router = DeepLinkRouter(authState: auth)

            let result = router.handle(url: scenario.url)
            XCTAssertEqual(result.action, scenario.expected.action, "\(scenario.id): action")
            XCTAssertEqual(result.target, scenario.expected.target, "\(scenario.id): target")
            XCTAssertEqual(result.pendingTarget, scenario.expected.pendingTarget, "\(scenario.id): pendingTarget")
            XCTAssertEqual(result.error, scenario.expected.error, "\(scenario.id): error")

            if let expectedAfterLogin = scenario.expectedAfterLogin {
                // An early callback should leave the pending target in place.
                XCTAssertNil(router.completeLogin(), "\(scenario.id): before login")

                auth.isAuthenticated = true
                XCTAssertEqual(
                    router.completeLogin(),
                    Optional(expectedAfterLogin),
                    "\(scenario.id): after login"
                )
            }

            XCTAssertNil(router.completeLogin(), "\(scenario.id): no pending target")
        }
    }
    func testAuthenticatedLinkReplacesPendingTarget() {
        let auth = FakeAuthStateProvider()
        let router = DeepLinkRouter(authState: auth)

        let first = router.handle(url: "https://bank.example/transfer?recipient=AAA")
        XCTAssertEqual(first.action, "require_login")
        XCTAssertEqual(first.pendingTarget, ["route": "transfer", "recipient": "AAA"])

        auth.isAuthenticated = true

        let second = router.handle(url: "https://bank.example/transfer?recipient=BBB")
        XCTAssertEqual(second.action, "navigate")
        XCTAssertEqual(second.target, ["route": "transfer", "recipient": "BBB"])

        XCTAssertNil(router.completeLogin(), "A late callback must not reopen the old target")
    }
}
