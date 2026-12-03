import Foundation
import RheiNote

extension NoteFolder {
    /// `~/Rhei`, where the note lives on a Mac.
    static var standard: NoteFolder {
        #if DEBUG
        if let root = Debug.folder { return NoteFolder(root: root) }
        #endif
        return NoteFolder(root: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Rhei"))
    }
}
