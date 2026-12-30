import Foundation
import XCTest
@testable import PVSwiftUI

final class ServerImportFileTests: XCTestCase {
    func testOnlyCommittedROMCanLaunch() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let staging = root.appendingPathComponent("Incoming")
        let staged = staging.appendingPathComponent("Game.rom")
        let installed = root.appendingPathComponent("Game.rom")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data([1]).write(to: staged)
        XCTAssertThrowsError(try ServerImportFile.verify(nil, outside: staging))
        XCTAssertThrowsError(try ServerImportFile.verify(staged, outside: staging))
        XCTAssertThrowsError(try ServerImportFile.verify(installed, outside: staging))
        try fm.moveItem(at: staged, to: installed)
        XCTAssertNoThrow(try ServerImportFile.verify(installed, outside: staging))
        XCTAssertThrowsError(try ServerImportFile.verify(staged, outside: staging))
        try Data().write(to: installed)
        XCTAssertThrowsError(try ServerImportFile.verify(installed, outside: staging))
    }

    func testCancelledCopyCannotLaunch() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try ServerImportFile.verify(nil, outside: FileManager.default.temporaryDirectory)
        }
        do {
            try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
