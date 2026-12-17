// Contract tests (XCTest). Written by Özgür.
import XCTest
@testable import DeepLinkRouter


//the test changes auth state directly to simulate a successful login
private final class FakeAuthStateProvider: AuthStateProvider {
    var isAuthenticated = false
}

final class ContractTests: XCTestCase {
    func testPendingTransferResumeOnceAfterLogin() throws {
        let auth = FakeAuthStateProvider()
        let router = DeepLinkRouter(authState: auth)
        let transfer = ["route": "transfer", "recipient": "123"]
        
        let result = router.handle(url: "https://bank.example/transfer?recipient=123"
        )
        
        XCTAssertEqual(result.action, "require_login")
        XCTAssertEqual(result.target, ["route": "login"])
        XCTAssertEqual(result.pendingTarget, transfer)
        
        //An early callback should leave the pending target in place.
        XCTAssertNil(router.completeLogin())
        
        auth.isAuthenticated = true
        
        let afterLogin = try XCTUnwrap(router.completeLogin())
        XCTAssertEqual(afterLogin.action, "navigate")
        XCTAssertEqual(afterLogin.target, transfer)
        
        XCTAssertNil(router.completeLogin())
        
    }
}
