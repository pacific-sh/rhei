import Foundation
import RheiSync

struct RevokedLoginRemote: NoteRemote {
    func head(ifNoneMatch etag: String?) throws -> RemoteHead {
        throw RemoteError.loginRevoked
    }

    func file(at commit: String) throws -> RemoteFile? {
        throw RemoteError.loginRevoked
    }

    func texts(at commits: [String]) throws -> [String: String] {
        throw RemoteError.loginRevoked
    }

    func commits(after commit: String?) throws -> [RemoteCommit] {
        throw RemoteError.loginRevoked
    }

    func put(_ text: String, replacing blob: String?, date: Date) throws -> PushedCommit {
        throw RemoteError.loginRevoked
    }
}
