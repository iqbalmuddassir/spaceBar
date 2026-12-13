import Foundation

enum MediaLibrary {
    static func isProtected(_ url: URL) -> Bool {
        if ["photoslibrary", "musiclibrary", "tvlibrary"].contains(url.pathExtension.lowercased()) {
            return true
        }
        let name = url.lastPathComponent.lowercased()
        let parent = url.deletingLastPathComponent().lastPathComponent.lowercased()
        return (name == "tv" && parent == "movies") || (name == "music" && parent == "music")
    }
}
