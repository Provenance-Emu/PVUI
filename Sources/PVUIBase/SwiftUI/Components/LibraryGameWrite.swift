import Darwin
import Foundation
import PVLogging
import PVLibrary
import PVRealm
import RealmSwift

/// Resolve the game on the worker that acquires Realm's writer lock.
package enum LibraryGameWrite: Sendable {
    case toggleFavorite
    case artwork(String)
    case offload(URL?)

    package func commit(md5: String) async throws {
        try await RealmContext.withBackgroundRealm { realm in
            try self.apply(md5: md5, in: realm)
        }
    }

    func apply(md5: String, in realm: Realm) throws {
        let original: URL? = if case .offload(let url) = self { url } else { nil }
        try Self.withStagedRemoval(of: original) { detach in
            try realm.write {
                guard let game = realm.object(ofType: PVGame.self, forPrimaryKey: md5) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                switch self {
                case .toggleFavorite:
                    game.isFavorite.toggle()
                case .artwork(let key):
                    game.customArtworkURL = key
                case .offload:
                    guard game.cloudRecordID?.isEmpty == false, game.isDownloaded, game.file?.url == original else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    try detach()
                    game.isDownloaded = false
                    game.file = nil
                }
            }
        }
    }

    /// Only a same-volume rename runs inside the Realm write. Reclaim the bytes
    /// after commit, or restore the original path if committing failed.
    static func withStagedRemoval(of source: URL?, commit: (() throws -> Void) throws -> Void) throws {
        guard let source else {
            try commit({})
            return
        }
        let manager = FileManager.default
        let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: source, create: true)
        let staged = directory.appendingPathComponent("offloaded")
        var moved = false
        do {
            try commit {
                if renamex_np(source.path, staged.path, UInt32(RENAME_EXCL)) == 0 {
                    moved = true
                } else if errno != ENOENT {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        } catch {
            if moved && renamex_np(staged.path, source.path, UInt32(RENAME_EXCL)) != 0 {
                ELOG("Cannot restore offloaded file without replacing another file. Retained at \(staged.path)")
            } else {
                try? manager.removeItem(at: directory)
            }
            throw error
        }
        do {
            try manager.removeItem(at: directory)
        } catch {
            WLOG("Could not purge the offload staging directory \(directory.path): \(error)")
        }
    }
}
