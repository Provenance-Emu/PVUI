#if os(iOS)
import XCTest
@testable import PVSwiftUI

final class LibraryScopeTests: XCTestCase {
    func testChoosingAScopeBeforeAndAfterSavingAServer() {
        XCTAssertNil(LibraryScope.combined.selection(server: nil))
        XCTAssertNil(LibraryScope.remote.selection(server: ""))
        for scope in LibraryScope.allCases {
            let selected = scope.selection(server: "B")
            XCTAssertEqual(selected?.serverID, scope == .local ? "" : "B")
            XCTAssertEqual(selected?.combinedServer, scope == .combined ? "B" : "")
        }
    }

    func testDiscSetUsesImportedIdentityAndStaysOnItsOwnSystem() {
        let local = LibraryCopyID(system: "A", hash: "abc")
        XCTAssertNotNil(local)
        XCTAssertEqual(local, LibraryCopyID(system: "A", hash: "ABC"))
        XCTAssertEqual(local, LibraryCopyID(system: "A", hash: "disc", importedID: "ABC"))
        XCTAssertNotEqual(local, LibraryCopyID(system: "B", hash: "ABC"))
        XCTAssertNil(LibraryCopyID(system: nil, hash: "abc"))
        XCTAssertNil(LibraryCopyID(system: "A", hash: ""))
    }

    func testSearchAndImportsOnlyReplaceVisiblePlayableGames() throws {
        let id = try XCTUnwrap(LibraryCopyID(system: "A", hash: "abc"))
        let search = CombinedLibraryCopies(visible: [:], remote: [id], missing: [])
        XCTAssertTrue(search.showsRemote(id))
        let imported = CombinedLibraryCopies(visible: [id: ["game.bin"]], remote: [id], missing: [])
        XCTAssertTrue(imported.showsLocal(id))
        XCTAssertFalse(imported.showsRemote(id))
        XCTAssertTrue(imported.showsRemote(nil))
        let evicted = CombinedLibraryCopies(visible: [id: ["game.bin"]], remote: [id], missing: [id])
        XCTAssertFalse(evicted.showsLocal(id))
        XCTAssertTrue(evicted.showsRemote(id))
        let noPath = CombinedLibraryCopies(visible: [id: [""]], remote: [id], missing: [])
        XCTAssertFalse(noPath.showsLocal(id))
        XCTAssertTrue(noPath.showsRemote(id))
        let offline = CombinedLibraryCopies(visible: [id: ["game.bin"]], remote: [], missing: [id])
        XCTAssertTrue(offline.showsLocal(id))
    }

    func testMissingTrackKeepsTheServerDownloadAvailable() {
        let files = ["disc.cue", "track1.bin", "track2.bin"]
        XCTAssertTrue(CombinedLibraryCopies.isIncomplete(files) { $0 != "track2.bin" })
        XCTAssertFalse(CombinedLibraryCopies.isIncomplete(files) { _ in true })
        XCTAssertTrue(CombinedLibraryCopies.isIncomplete([""]) { _ in true })
    }

    func testEvictedServerGameCanDownloadAgainWithoutInterruptingActiveCopies() {
        func action(_ state: NearbyCopyState?) -> NearbyItemAction {
            NearbyItemAction(copyState: state, inLibrary: true, missingFile: true, canPlay: true, isContentServer: true)
        }
        XCTAssertEqual(action(nil), .downloadAndPlay)
        XCTAssertEqual(action(.completed), .downloadAndPlay)
        XCTAssertEqual(action(.downloading(0.5)), .stop)
        XCTAssertEqual(action(.importing), .importing)
    }

    func testCombinedBelongsToTheSelectedServer() {
        XCTAssertEqual(LibraryScope.current(server: "", combinedServer: ""), .local)
        XCTAssertEqual(LibraryScope.current(server: "", combinedServer: "A"), .local)
        XCTAssertEqual(LibraryScope.current(server: "A", combinedServer: "A"), .combined)
        XCTAssertEqual(LibraryScope.current(server: "B", combinedServer: "A"), .remote)
    }
}
#endif
