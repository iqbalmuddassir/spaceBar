import Foundation

struct FileIdentity: Hashable, Codable {
    enum Kind: String, Codable {
        case file
        case directory
        case symlink
        case other
    }

    let device: Int32
    let inode: UInt64
    let kind: Kind

    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        device = info.st_dev
        inode = info.st_ino
        kind = switch info.st_mode & 0o170000 {
        case 0o100000: .file
        case 0o040000: .directory
        case 0o120000: .symlink
        default: .other
        }
    }
}
