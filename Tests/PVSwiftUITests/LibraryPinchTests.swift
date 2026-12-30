#if os(iOS)
import XCTest
@testable import PVSwiftUI

final class LibraryPinchTests: XCTestCase {
    func testColumnAdjustmentFollowsGestureAndStaysInRange() {
        for compact in [false, true] {
            for width: CGFloat in [320, 390, 768, 1024, 1440] {
                for start in LibraryGrid.adjustmentRange {
                    func result(_ scale: CGFloat) -> Int {
                        LibraryGrid.pinchedAdjustment(width: width, compact: compact, adjustment: start, scale: scale)
                    }
                    XCTAssertEqual(result(1), start)
                    XCTAssertEqual(result(.nan), start)
                    XCTAssertEqual(result(0), start)
                    XCTAssertLessThanOrEqual(result(2), start)
                    XCTAssertGreaterThanOrEqual(result(0.5), start)
                    XCTAssertTrue(LibraryGrid.adjustmentRange.contains(result(0.01)))
                    XCTAssertTrue(LibraryGrid.adjustmentRange.contains(result(100)))
                }
            }
        }
    }

    func testGestureChangesDensityWhenThereIsRoom() {
        XCTAssertLessThan(LibraryGrid.pinchedAdjustment(width: 390, compact: false, adjustment: 0, scale: 2), 0)
        XCTAssertGreaterThan(LibraryGrid.pinchedAdjustment(width: 390, compact: false, adjustment: 0, scale: 0.5), 0)
    }
}
#endif
