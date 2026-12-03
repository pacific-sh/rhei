public struct RemoteFile: Sendable, Equatable {
    public let text: String
    public let blob: String

    public init(text: String, blob: String) {
        self.text = text
        self.blob = blob
    }
}
