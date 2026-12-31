import Foundation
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
        try realm.write {
            guard let game = realm.object(ofType: PVGame.self, forPrimaryKey: md5) else {
                throw CocoaError(.fileNoSuchFile)
            }
            switch self {
            case .toggleFavorite:
                game.isFavorite.toggle()
            case .artwork(let key):
                game.customArtworkURL = key
            case .offload(let original):
                guard game.cloudRecordID?.isEmpty == false, game.isDownloaded, game.file?.url == original else {
                    throw CocoaError(.fileWriteUnknown)
                }
                if let original, FileManager.default.fileExists(atPath: original.path) {
                    try FileManager.default.removeItem(at: original)
                }
                game.isDownloaded = false
                game.file = nil
            }
        }
    }
}
