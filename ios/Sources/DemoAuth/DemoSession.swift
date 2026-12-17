public final class DemoSession {
    public private(set) var isAuthenticated = false
    public var onAuthenticated: (() -> Void)?

    public init() {}

    public func publishAuthenticatedSession() {
        // Update the session before notifying the consumer.
        isAuthenticated = true
        onAuthenticated?()
    }
}
