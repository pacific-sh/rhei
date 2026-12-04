import Foundation
import os
import RheiSync
import Testing
@testable import RheiGitHub

struct GitHubAPIRenewalTests {
    private static let expired = Credentials(accessToken: "gho_expired", refreshToken: "ghr_first")
    private static let renewed = Credentials(accessToken: "gho_renewed", refreshToken: "ghr_second")

    private static func isRefresh(_ request: URLRequest) -> Bool {
        request.url?.path == "/login/oauth/access_token"
    }

    private static func answerAfterExpiry(_ request: URLRequest, refreshes: OSAllocatedUnfairLock<Int>) -> Reply {
        if isRefresh(request) {
            refreshes.withLock { $0 += 1 }

            let form = String(decoding: request.httpBody ?? Data(), as: UTF8.self)

            #expect(form.contains("grant_type=refresh_token") && form.contains("refresh_token=ghr_first"))

            return Reply(body: #"{"access_token":"gho_renewed","refresh_token":"ghr_second","expires_in":28800}"#)
        }

        if request.value(forHTTPHeaderField: "Authorization") == "Bearer gho_renewed" {
            return Reply(body: #"{"login":"octocat","id":1}"#)
        }

        return Reply(status: 401, body: #"{"message":"Bad credentials"}"#)
    }

    @Test("an expired token is renewed, saved, and the request sent again")
    func renewsExpiredToken() async throws {
        let refreshes = OSAllocatedUnfairLock(initialState: 0)
        let saved = OSAllocatedUnfairLock<Credentials?>(initialState: nil)

        let saveRenewed: GitHubAPI.CredentialsSaver = { renewed in saved.withLock { $0 = renewed } }

        let api = GitHubAPI.answering(as: Self.expired, saveRenewed: saveRenewed) {
            Self.answerAfterExpiry($0, refreshes: refreshes)
        }

        let user = try await api.user()

        #expect(user.login == "octocat")
        #expect(saved.withLock { $0 } == Self.renewed)
    }

    @Test("requests that find the token expired together renew it once")
    func renewsOnce() async throws {
        let refreshes = OSAllocatedUnfairLock(initialState: 0)

        let api = GitHubAPI.answering(as: Self.expired) {
            Self.answerAfterExpiry($0, refreshes: refreshes)
        }

        async let first = api.user()
        async let second = api.user()
        async let third = api.user()
        _ = try await (first, second, third)
        _ = try await api.user()

        #expect(refreshes.withLock { $0 } == 1)
    }

    @Test("a refresh token GitHub turns down means the login was revoked")
    func refusedRenewalRevokesLogin() async {
        let api = GitHubAPI.answering(as: Self.expired) { request in
            if Self.isRefresh(request) {
                return Reply(body: #"{"error":"bad_refresh_token","error_description":"The refresh token is incorrect or expired."}"#)
            }

            return Reply(status: 401, body: #"{"message":"Bad credentials"}"#)
        }

        let error = await #expect(throws: RemoteError.self) {
            try await api.user()
        }

        #expect(error == .loginRevoked)
    }

    @Test("a renewal cut off by the network keeps the login")
    func offlineRenewalKeepsLogin() async {
        let api = GitHubAPI.answering(as: Self.expired) { request in
            if Self.isRefresh(request) {
                throw URLError(.notConnectedToInternet)
            }

            return Reply(status: 401, body: #"{"message":"Bad credentials"}"#)
        }

        await #expect(throws: URLError.self) {
            try await api.user()
        }
    }
}
