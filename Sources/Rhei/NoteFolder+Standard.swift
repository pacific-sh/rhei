import Foundation
import RheiNote

extension NoteFolder {
    /// `~/Rhei`, where the note lives on a Mac.
    static var standard: NoteFolder {
        NoteFolder(root: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Rhei"))
    }
}
