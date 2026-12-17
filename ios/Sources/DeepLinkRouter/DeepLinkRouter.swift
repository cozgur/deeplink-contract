// DeepLinkRouter (iOS). Implementation: written by Özgür.
import Foundation

// The router only needs a read only view of the current auth state
protocol AuthStateProvider{
    
    var isAuthenticated: Bool { get }
    
}

struct RoutingResult: Decodable, Equatable {
    
    let action: String
    var target: [String: String]? = nil
    var error: String? = nil
    
}

final class DeepLinkRouter {
    
    private let authState: AuthStateProvider
    
    init(authState: AuthStateProvider) {
        self.authState = authState
    }
    
    func handle(url: String) -> RoutingResult {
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
        guard authState.isAuthenticated else {
            return RoutingResult(action: "reject", error: "authentication_required")
        }
        
        let target = ["route": "transfer",
                      "recipient": recipient]
        return RoutingResult(action: "navigate", target: target)
        
    }
    
}
