import Combine
import Foundation
import PVLibrary
import PVRealm
import RealmSwift
import XCTest
@testable import PVUIBase

final class RealmSaveStateDriverTests: XCTestCase {
    @MainActor
    private func makeRealm() throws -> Realm {
        try Realm(configuration: Realm.Configuration(inMemoryIdentifier: UUID().uuidString))
    }

    @MainActor
    private func seed(_ realm: Realm, count: Int) throws -> PVGame {
        let game = PVGame()
        game.md5Hash = UUID().uuidString
        game.title = "Fixture"
        // PVFile's lastSizeCheck is transient. A different Realm thread must
        // be able to read the actual bytes even if the size was cached here.
        let files = try (1...count).map { size in
            let file = PVFile(withPartialPath: "PVSaveFixture-\(UUID().uuidString).state")
            let url = try XCTUnwrap(file.url)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 0, count: size).write(to: url, options: .withoutOverwriting)
            addTeardownBlock { try FileManager.default.removeItem(at: url) }
            return file
        }
        try realm.write {
            realm.add(game)
            for file in files {
                let save = PVSaveState()
                save.game = game
                save.file = file
                realm.add(save)
            }
        }
        return game
    }

    @MainActor
    func testAllRowsAndTotalHaveSizesOnFirstPublication() async throws {
        let realm = try makeRealm()
        let game = try seed(realm, count: 7)
        let driver = RealmSaveStateDriver(realm: realm)
        let rows = expectation(description: "All rows published with sizes")
        let total = expectation(description: "Aggregate size matches the rows")
        let listing = driver.saveStatesPublisher.first { !$0.isEmpty }.sink { models in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(models.map(\.size).sorted(), [1, 2, 3, 4, 5, 6, 7])
            rows.fulfill()
        }
        let sizes = driver.savesSizePublisher.first { $0 > 0 }.sink { size in
            XCTAssertEqual(size, 28)
            total.fulfill()
        }
        defer {
            listing.cancel()
            sizes.cancel()
        }
        driver.loadSaveStates(forGameId: game.id)
        await fulfillment(of: [rows, total], timeout: 10)
        XCTAssertEqual(driver.getAllSaveStates().count, 7)
    }

    @MainActor
    func testChangingFiltersDiscardsOldRowsAndPreservesCachedIdentity() async throws {
        let realm = try makeRealm()
        let first = try seed(realm, count: 2)
        let second = try seed(realm, count: 1)
        let driver = RealmSaveStateDriver(realm: realm)
        let one = try XCTUnwrap(driver.getSaveStates(forGameId: second.id).first)
        let latest = expectation(description: "Only the most recent filter publishes")
        let subscription = driver.saveStatesPublisher.first { !$0.isEmpty }.sink { models in
            XCTAssertEqual(models.map(\.id), [one.id])
            latest.fulfill()
        }
        defer { subscription.cancel() }
        driver.gameId = first.id
        XCTAssertEqual(driver.getAllSaveStates().count, 2)
        driver.gameId = second.id
        let rows = driver.getAllSaveStates()
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.first === one)
        await fulfillment(of: [latest], timeout: 10)
    }

    @MainActor
    func testMetadataChangesPublishAfterWritingOutsideTheCacheLock() async throws {
        let realm = try makeRealm()
        _ = try seed(realm, count: 1)
        let driver = RealmSaveStateDriver(realm: realm)
        let row = try XCTUnwrap(driver.getAllSaveStates().first)
        driver.saveStatesSubject.send([row])
        let edited = expectation(description: "All metadata edits visible")
        let subscription = driver.saveStatesPublisher.first { models in
            guard let model = models.first else { return false }
            return model.isFavorite && model.isPinned && model.description == "Checkpoint"
        }.sink { _ in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertTrue(driver.getAllSaveStates().first === row)
            edited.fulfill()
        }
        defer { subscription.cancel() }
        driver.setFavorite(saveStateId: row.id, isFavorite: true)
        driver.setPin(saveStateId: row.id, isPinned: true)
        driver.updateDescription(saveStateId: row.id, description: "Checkpoint")
        await fulfillment(of: [edited], timeout: 10)
        realm.refresh()
        let saved = try XCTUnwrap(realm.object(ofType: PVSaveState.self, forPrimaryKey: row.id))
        XCTAssertTrue(saved.isFavorite && saved.isPinned)
        XCTAssertEqual(saved.userDescription, "Checkpoint")
    }
}
