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

    @Test
    func failedRemovalRestoresTheFileAndLinkForRetry() throws {
        let realm = try Realm(configuration: Realm.Configuration(inMemoryIdentifier: UUID().uuidString))
        let game = PVGame()
        game.md5Hash = "offload-retry"
        game.cloudRecordID = "uploaded"
        game.isDownloaded = true
        game.file = PVFile(withPartialPath: UUID().uuidString + ".rom")
        let url = try #require(game.file?.url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try realm.write { realm.add(game) }
        let write = LibraryGameWrite.offload(url)
        var attempted = false
        do {
            try write.apply(md5: game.md5Hash, in: realm) { _ in
                #expect(!realm.isInWriteTransaction)
                attempted = true
                throw CocoaError(.fileWriteNoPermission)
            }
            Issue.record("Expected the removal error to propagate")
        } catch {
            #expect(attempted)
        }
        #expect(game.isDownloaded)
        #expect(game.file?.url == url)
        #expect(try Data(contentsOf: url) == Data([1]))
        try write.apply(md5: game.md5Hash, in: realm)
        #expect(!game.isDownloaded)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
