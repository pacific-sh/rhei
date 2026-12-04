public struct Credentials: Sendable, Equatable {
    public let accessToken: String
    /// nil when the access token never expires.
    public let refreshToken: String?

    public init(accessToken: String, refreshToken: String?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}
