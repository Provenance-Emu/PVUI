import Foundation
import PVLibrary
import Testing
@testable import PVUIBase

@Suite("Library extraction updates")
struct ExtractionUpdateTests {
    private let archive = URL(fileURLWithPath: "/Import/Game.zip")
    private let cue = URL(fileURLWithPath: "/Import/Game.cue")
    private let track = URL(fileURLWithPath: "/Import/Game.bin")

    @Test("Archive progress and temporary paths never enter the import queue")
    func archiveProgress() {
        let start = ExtractionUpdate(.startedArchive(path: archive))
        let progress = ExtractionUpdate(.updatedArchive(path: track))
        let done = ExtractionUpdate(.completedArchive(paths: [cue, track]))
        #expect(start.importPaths == nil)
        #expect(progress.importPaths == nil)
        #expect(done.importPaths == nil)
        #expect(start.hideAfter == nil)
        #expect(progress.hideAfter == nil)
        #expect(done.hideAfter == .seconds(1))
        guard case let .titleAndProgress(title, _, value) = start.state else {
            Issue.record("Expected progress for the archive")
            return
        }
        #expect(title.contains("Game.zip"))
        #expect(value == 0)
    }

    @Test("Forward individual files and keep completed multi-file sets in order")
    func fileEvents() {
        #expect(ExtractionUpdate(.started(path: cue)).importPaths == nil)
        #expect(ExtractionUpdate(.updated(path: track)).importPaths == [track])
        #expect(ExtractionUpdate(.completed(paths: [cue, track])).importPaths == [cue, track])
        #expect(ExtractionUpdate(.idle).importPaths == nil)
        let failure = ExtractionUpdate(.failed(error: CocoaError(.fileReadCorruptFile)))
        #expect(failure.importPaths == nil)
        #expect(failure.hideAfter == .seconds(3))
    }

    @Test("An expired extraction delay cannot dismiss a newer import")
    func supersededDelay() async throws {
        let hud = HUDCoordinator()
        await hud.showExtraction(.title("Previous archive"), hideAfter: .milliseconds(10))
        await hud.updateHUD(.title("New import"))
        try await Task.sleep(for: .milliseconds(100))
        guard case .title("New import", _) = await hud.getCurrentState() else {
            Issue.record("Stale timer replaced the new import")
            return
        }
    }
}
