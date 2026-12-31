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
}
