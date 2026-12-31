import Foundation
import PVRealm
import RealmSwift
import Testing
@testable import PVUIBase

struct LibraryGameWriteTests {
    @Test
    func writesUseTheLatestRowAndSkipUnlinkedOffloads() throws {
        let realm = try Realm(configuration: Realm.Configuration(inMemoryIdentifier: UUID().uuidString))
        let game = PVGame()
        game.md5Hash = "test-game"
        game.isDownloaded = true
        try realm.write { realm.add(game) }
        try LibraryGameWrite.toggleFavorite.apply(md5: "test-game", in: realm)
        #expect(game.isFavorite)
        try LibraryGameWrite.artwork("cover").apply(md5: "test-game", in: realm)
        #expect(game.customArtworkURL == "cover")
        #expect(throws: CocoaError.self) { try LibraryGameWrite.offload(nil).apply(md5: "test-game", in: realm) }
        #expect(game.isDownloaded)
        try realm.write { game.cloudRecordID = "" }
        #expect(throws: CocoaError.self) { try LibraryGameWrite.offload(nil).apply(md5: "test-game", in: realm) }
        #expect(game.isDownloaded)
        try realm.write { game.cloudRecordID = "linked" }
        try LibraryGameWrite.offload(nil).apply(md5: "test-game", in: realm)
        #expect(!game.isDownloaded)
        try realm.write { realm.delete(game) }
        #expect(throws: CocoaError.self) { try LibraryGameWrite.toggleFavorite.apply(md5: "test-game", in: realm) }
    }

    @Test
    func failedCommitRestoresTheROMAndSuccessfulCommitLeavesAReplacementAlone() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data([1]).write(to: url)
        #expect(throws: CocoaError.self) {
            try LibraryGameWrite.withStagedRemoval(of: url) { detach in
                try detach()
                #expect(!FileManager.default.fileExists(atPath: url.path))
                throw CocoaError(.fileWriteUnknown)
            }
        }
        #expect(try Data(contentsOf: url) == Data([1]))
        try LibraryGameWrite.withStagedRemoval(of: url) { detach in
            try detach()
            try Data([2]).write(to: url)
        }
        #expect(try Data(contentsOf: url) == Data([2]))
    }
}
