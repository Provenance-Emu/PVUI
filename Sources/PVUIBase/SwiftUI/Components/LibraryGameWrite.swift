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

    func apply(md5: String, in realm: Realm, remove: (URL) throws -> Void = FileManager.default.removeItem(at:)) throws {
        let original: URL? = if case .offload(let url) = self { url } else { nil }
        var previousFile: PVFile?
        var previousRecord: String?
        try Self.withStagedRemoval(of: original, remove: remove, restoreLink: {
            guard let file = previousFile else { return }
            try realm.write {
                guard !file.isInvalidated, file.url == original,
                      let game = realm.object(ofType: PVGame.self, forPrimaryKey: md5),
                      !game.isDownloaded, game.file == nil, game.cloudRecordID == previousRecord else { return }
                game.file = file
                game.isDownloaded = true
            }
        }) { detach in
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
                    previousFile = game.file
                    previousRecord = game.cloudRecordID
                    try detach()
                    game.isDownloaded = false
                    game.file = nil
                }
            }
        }
    }

    /// Only a same-volume rename runs inside the Realm write. Reclaim the bytes
    /// after commit. If removal fails, restore the file before making it retryable.
    static func withStagedRemoval(
        of source: URL?,
        remove: (URL) throws -> Void = FileManager.default.removeItem(at:),
        restoreLink: () throws -> Void = {},
        commit: (() throws -> Void) throws -> Void
    ) throws {
        guard let source else {
            try commit({})
            return
        }
        let manager = FileManager.default
        let directory = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: source, create: true)
        let staged = directory.appendingPathComponent("offloaded")
        // Never recursively remove a staged file that could not be restored.
        defer { _ = rmdir(directory.path) }
        var moved = false
        var committed = false
        do {
            try commit {
                if renamex_np(source.path, staged.path, UInt32(RENAME_EXCL)) == 0 {
                    moved = true
                } else if errno != ENOENT {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
            committed = true
            if moved { try remove(staged) }
        } catch {
            if moved {
                if renamex_np(staged.path, source.path, UInt32(RENAME_EXCL)) == 0 {
                    if committed { try restoreLink() }
                } else {
                    ELOG("Could not restore offloaded file. Retained at \(staged.path)")
                }
            }
            throw error
        }
    }
}
