import Foundation
import Testing
@testable import RheiGitHub

struct DeviceLoginTests {
    @Test("the code to type, and where to type it, are read from GitHub's reply")
    func readsCode() throws {
        let reply = """
            {"device_code":"3584d83530557fdd1f46af8289938c8ef79f9dc5","user_code":"WDJB-MJHT",
             "verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}
            """

        let code = try DeviceLogin.code(from: Data(reply.utf8))

        #expect(code.userCode == "WDJB-MJHT")
        #expect(code.verificationURL.absoluteString == "https://github.com/login/device")
        #expect(code.deviceCode == "3584d83530557fdd1f46af8289938c8ef79f9dc5")
        #expect(code.pollingInterval == 5)
    }

    @Test("while it waits for the code, GitHub answers with a token, a reason to wait, or a failure", arguments: zip(
        [
            #"{"access_token":"gho_16C7e42F292c6912E7710c838347Ae178B4a","token_type":"bearer","scope":"repo"}"#,
            #"{"error":"authorization_pending","error_description":"The authorization request is still pending."}"#,
            #"{"error":"slow_down","error_description":"Too many requests have been made.","interval":10}"#,
            #"{"error":"expired_token","error_description":"The device code has expired."}"#,
            "<html>Bad Gateway</html>",
        ],
        [
            DeviceLogin.Answer.token("gho_16C7e42F292c6912E7710c838347Ae178B4a"),
            .pending,
            .slowDown,
            .failed("The device code has expired."),
            .failed("Sign-in was not completed"),
        ]
    ))
    func readsAnswer(reply: String, expected: DeviceLogin.Answer) {
        let answer = DeviceLogin.answer(from: Data(reply.utf8))

        #expect(answer == expected)
    }
}
