import Foundation
import RheiGitHub
import RheiSync

/// GitHub after the token was revoked: every request is turned away.
struct RevokedLoginRemote: NoteRemote {
    func head(ifNoneMatch etag: String?) throws -> RemoteHead {
        throw GitHubError.loginRevoked
    }

    func file(at commit: String) throws -> RemoteFile? {
        throw GitHubError.loginRevoked
    }

    func commits(after commit: String?) throws -> [RemoteCommit] {
        throw GitHubError.loginRevoked
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        throw GitHubError.loginRevoked
    }
}
