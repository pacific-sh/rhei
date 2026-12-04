/// The OAuth app Rhei signs in to GitHub as. A device login needs no secret,
/// so the client ID is all there is.
enum GitHubApp {
    static let clientID = "Ov23liVhbwqsHdFOYD0L"
    static let scope = "repo"
    static let deviceCodeURL = "https://github.com/login/device/code"
    static let accessTokenURL = "https://github.com/login/oauth/access_token"
    static let deviceCodeGrantType = "urn:ietf:params:oauth:grant-type:device_code"
    static let refreshTokenGrantType = "refresh_token"
}
