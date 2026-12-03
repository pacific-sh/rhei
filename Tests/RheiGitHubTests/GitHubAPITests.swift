import Foundation
import Testing
@testable import RheiGitHub

struct GitHubAPITests {
    @Test("the account and its repositories are read from GitHub's JSON")
    func readsAccount() async throws {
        let api = GitHubAPI.answering { request in
            switch request.url?.path {
            case "/user":
                Reply(body: #"{"login":"octocat","id":583231,"name":null}"#)

            case "/user/repos":
                Reply(body: #"[{"full_name":"octocat/notes","default_branch":"trunk","private":true}]"#)

            default:
                Reply(status: 404)
            }
        }

        let user = try await api.user()
        let repositories = try await api.ownedRepositoriesMostRecentFirst()

        #expect(user.login == "octocat")
        #expect(user.name == nil)
        #expect(user.privateCommitEmail == "583231+octocat@users.noreply.github.com")
        #expect(repositories == [GitHubAPI.Repository(fullName: "octocat/notes", defaultBranch: "trunk")])
    }

    @Test("a new repository is asked for as private")
    func createsPrivateRepository() async throws {
        let api = GitHubAPI.answering { request in
            let body = try jsonBody(of: request)

            #expect(request.httpMethod == "POST")
            #expect(body?["name"] as? String == "notes")
            #expect(body?["private"] as? Bool == true)
            #expect(body?["description"] as? String == "Notes written in Rhei")

            return Reply(status: 201, body: #"{"full_name":"octocat/notes","default_branch":"main"}"#)
        }

        let repository = try await api.createPrivateRepository("notes")

        #expect(repository.fullName == "octocat/notes")
    }

    @Test("a failure carries GitHub's status and message")
    func failureCarriesMessage() async {
        let api = GitHubAPI.answering { _ in
            Reply(status: 401, body: #"{"message":"Bad credentials"}"#)
        }

        let error = await #expect(throws: GitHubError.self) {
            try await api.user()
        }

        #expect(error?.status == 401)
        #expect(error?.message == "Bad credentials")
    }
}
