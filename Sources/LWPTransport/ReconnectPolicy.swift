/// How a connection that was lost by accident is set up again.
///
/// Every attempt addresses the same hub. The waiting time doubles after each attempt.
/// A Move Hub can be found for about 10 s after a loss, then it turns itself off. The default timeout is longer, so that
/// somebody can press its button. SPEC-A35
public struct ReconnectPolicy: Hashable, Sendable {
    /// Before the first attempt.
    public var initialDelay: Duration
    public var maximumDelay: Duration
    /// How long one attempt may take. The hub is found as soon as it advertises itself within this time.
    public var attemptTimeout: Duration
    /// For everything together. Afterwards the connection is closed for good.
    public var timeout: Duration

    public init(
        initialDelay: Duration = .milliseconds(500), maximumDelay: Duration = .seconds(8),
        attemptTimeout: Duration = .seconds(10), timeout: Duration = .seconds(60)
    ) {
        self.initialDelay = initialDelay
        self.maximumDelay = maximumDelay
        self.attemptTimeout = attemptTimeout
        self.timeout = timeout
    }

    /// - Parameter attempt: Counted from 1.
    func delay(beforeAttempt attempt: Int) -> Duration {
        var delay = initialDelay
        for _ in 1..<max(attempt, 1) where delay < maximumDelay { delay *= 2 }
        return min(delay, maximumDelay)
    }
}
