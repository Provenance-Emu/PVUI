#if os(iOS)
import SwiftUI
import PVSettings
import Defaults

extension LibraryGrid {
    /// Keep the user's preference when a small pinch rounds to the current column count.
    static func pinchedAdjustment(width: CGFloat, compact: Bool, adjustment: Int, scale: CGFloat) -> Int {
        guard width > 0, scale.isFinite, scale > 0 else { return adjustment }
        let current = columns(forWidth: width, adjustment: adjustment, compactHeight: compact)
        let target = Int((CGFloat(current) / max(scale, 0.1)).rounded())
        let automatic = automaticColumns(forWidth: width, compactHeight: compact)
        let next = min(adjustmentRange.upperBound, max(adjustmentRange.lowerBound, target - automatic))
        return columns(forWidth: width, adjustment: next, compactHeight: compact) == current ? adjustment : next
    }
}

private struct LibraryPinch: ViewModifier {
    let width: CGFloat
    let enabled: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Default(.libraryGridColumnAdjustment) private var adjustment

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            MagnifyGesture().onEnded { value in
                guard enabled else { return }
                let next = LibraryGrid.pinchedAdjustment(width: width, compact: verticalSizeClass == .compact,
                                                         adjustment: adjustment, scale: value.magnification)
                if next != adjustment { adjustment = next }
            }
        )
    }
}

extension View {
    func libraryPinch(width: CGFloat, enabled: Bool = true) -> some View {
        modifier(LibraryPinch(width: width, enabled: enabled))
    }
}
#endif
