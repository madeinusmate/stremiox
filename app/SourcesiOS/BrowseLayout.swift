import SwiftUI

/// Measured inside the window and sidebar. This also tracks iPad split view and Stage Manager.
struct BrowseLayout {
    static let sidebarWidth: CGFloat = 192
    static func usesSidebar(_ size: CGSize) -> Bool { size.width >= 760 && size.height >= 450 }

    var size: CGSize
    var safeArea = EdgeInsets()
    var compactHeight: Bool { size.height < 450 }
    var centered: Bool { size.width < 560 && !compactHeight }
    var inset: CGFloat { size.width > 850 ? 36 : 20 }
    var compactTabClearance: CGFloat { min(58, max(0, size.height - 210)) }
    var heroHeight: CGFloat {
        if compactHeight { return max(210, size.height - compactTabClearance) }
        if centered { return max(340, min(size.height * 0.72, size.width * 1.52)) }
        return max(350, min(size.height * 0.70, size.width * 0.68, 680))
    }
    var posterWidth: CGFloat { min(192, max(104, (size.width - inset) / (centered ? 2.7 : 5.1) - 10)) }
    var resumeWidth: CGFloat { min(340, max(196, posterWidth * 1.85)) }
    var gridMinimum: CGFloat { size.width < 400 ? 92 : size.width < 750 ? 115 : 145 }
}

private struct BrowseLayoutKey: EnvironmentKey {
    static let defaultValue = BrowseLayout(size: CGSize(width: 390, height: 760))
}

extension EnvironmentValues {
    var browseLayout: BrowseLayout {
        get { self[BrowseLayoutKey.self] }
        set { self[BrowseLayoutKey.self] = newValue }
    }
}

/// Keep action labels intact, moving whole controls onto a new line as space narrows.
struct ActionFlow: Layout {
    var spacing: CGFloat = 8

    private func measure(_ subviews: Subviews, width: CGFloat) -> (CGSize, [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(.init(width: width, height: nil)) }
            if x > 0 && x + size.width > width {
                x = 0
                y = bottom + spacing
            }
            let rect = CGRect(origin: CGPoint(x: x, y: y), size: size)
            frames.append(rect)
            bottom = max(bottom, rect.maxY)
            right = max(right, rect.maxX)
            x = rect.maxX + spacing
        }
        return (CGSize(width: min(width, right), height: bottom), frames)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        measure(subviews, width: proposal.width ?? .infinity).0
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = measure(subviews, width: bounds.width).1
        for (view, rect) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(rect.size))
        }
    }
}
