#if os(iOS)
import XCTest
@testable import PVSwiftUI

final class LibraryScopeTests: XCTestCase {
    func testCombinedBelongsToTheSelectedServer() {
        XCTAssertEqual(LibraryScope.current(server: "", combinedServer: ""), .local)
        XCTAssertEqual(LibraryScope.current(server: "", combinedServer: "A"), .local)
        XCTAssertEqual(LibraryScope.current(server: "A", combinedServer: "A"), .combined)
        XCTAssertEqual(LibraryScope.current(server: "B", combinedServer: "A"), .remote)
    }
}
#endif
