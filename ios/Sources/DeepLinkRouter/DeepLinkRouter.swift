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
        // Keep the query as received so invalid escapes can be rejected.
        let withoutFragment = url.prefix { $0 != "#" }
        let parts = withoutFragment.split(
            separator: "?", maxSplits: 1, omittingEmptySubsequences: false
        )
        guard let base = parts.first,
              hasUnencodedHost(in: base),
              let components = URLComponents(string: String(base)),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "bank.example" else {
            return RoutingResult(action: "reject", error: "untrusted_source")
        }
        
        guard components.path == "/transfer" else {
            return RoutingResult(action: "reject", error: "unsupported_route")

        }
        
        let rawQuery: Substring? = parts.count == 2 ? parts[1] : nil

        guard let rawQuery,
              let rawRecipient = findRawRecipient(in: rawQuery),
              !rawRecipient.isEmpty else {
            return RoutingResult(action: "reject", error: "missing_parameter")
        }

        guard let recipient = String(rawRecipient).removingPercentEncoding else {
            return RoutingResult(action: "reject", error: "invalid_parameter")
        }

        // Protected routes require an active session.
        let target = ["route": "transfer", "recipient": recipient]

        if authState.isAuthenticated {
            pendingTarget = nil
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
    
    private func findRawRecipient(in query: Substring) -> Substring? {
        for item in query.split(separator: "&") {
            let pair = item.split(
                separator: "=", maxSplits: 1, omittingEmptySubsequences: false
            )

            if String(pair[0]).removingPercentEncoding == "recipient" {
                return pair.count == 2 ? pair[1] : nil
            }
        }

        return nil
    }
    
    private func hasUnencodedHost(in base: Substring) -> Bool {
        guard let separator = base.range(of: "://") else { return false }

        let authority = base[separator.upperBound...].prefix { $0 != "/" }
        let hostAndPort = authority.split(
            separator: "@", omittingEmptySubsequences: false
        ).last

        return hostAndPort?.contains("%") == false
    }
    
}
