// DeepLinkRouter (iOS). Implementation: written by Özgür.
import Foundation

// The router only needs a read only view of the current auth state
public protocol AuthStateProvider{
    
    var isAuthenticated: Bool { get }
    
}

public struct RoutingResult: Decodable, Equatable {
    
    public let action: String
    public var target: [String: String]? = nil
    public var pendingTarget: [String: String]? = nil
    public var error: String? = nil
    
}

public final class DeepLinkRouter {
    
    private let authState: AuthStateProvider
    private var pendingTarget: [String: String]?
    
    public init(authState: AuthStateProvider) {
        self.authState = authState
    }
    
    
    
    public func handle(url: String) -> RoutingResult {
        guard let components = URLComponents(string: url),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "bank.example" else {
            return RoutingResult(action: "reject", error: "untrusted_source")
        }
        
        guard components.path == "/transfer" else {
            return RoutingResult(action: "reject", error: "unsupported_route")

        }
        
        let recipientItem = components.queryItems?.first { $0.name == "recipient"}
        
        guard let recipient = recipientItem?.value, !recipient.isEmpty else {
            return RoutingResult(action: "reject", error: "missing_parameter")
        }

        // Protected routes require an active session.
        let target = ["route": "transfer", "recipient": recipient]

        if authState.isAuthenticated {
            return RoutingResult(action: "navigate", target: target)
        }

        // Keep the validated transfer target until login succeeds.
        pendingTarget = target
        return RoutingResult(
            action: "require_login",
            target: ["route": "login"],
            pendingTarget: target
        )
        
    }
    
    public func completeLogin() -> RoutingResult? {
        guard let target = pendingTarget, authState.isAuthenticated else {
            return nil
        }

        // Consume the target once so a repeated callback cannot reopen it.
        pendingTarget = nil
        return RoutingResult(action: "navigate", target: target)
    }
    
}
