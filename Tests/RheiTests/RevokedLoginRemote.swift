import Foundation
import RheiSync
@testable import RheiGitHub

/// GitHub after the token was revoked: every request is turned away.
struct RevokedLoginRemote: NoteRemote {
    private var rejection: GitHubError {
        GitHubError(status: 401, message: "Bad credentials")
    }

    func head(ifNoneMatch etag: String?) throws -> RemoteHead {
        throw rejection
    }

    func file(at commit: String) throws -> RemoteFile? {
        throw rejection
    }

    func commits(after commit: String?) throws -> [RemoteCommit] {
        throw rejection
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        throw rejection
    }
}
