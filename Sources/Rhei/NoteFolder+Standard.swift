import Foundation
import RheiNote

extension NoteFolder {
    static var standard: NoteFolder {
        NoteFolder(root: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Rhei"))
    }
}
