import SwiftUI

struct WrapHStackLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let arranged = arrange(maxWidth: proposal.width, subviews: subviews)
        return arranged.bounds
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let arranged = arrange(maxWidth: bounds.width, subviews: subviews)
        for placement in arranged.placements {
            let point = CGPoint(
                x: bounds.minX + placement.origin.x,
                y: bounds.minY + placement.origin.y
            )
            let childProposal = ProposedViewSize(
                width: placement.size.width,
                height: placement.size.height
            )
            subviews[placement.index].place(at: point, proposal: childProposal)
        }
    }

    private struct Placement {
        let index: Int
        let origin: CGPoint
        let size: CGSize
    }

    private struct Arrangement {
        let bounds: CGSize
        let placements: [Placement]
    }

    private func arrange(maxWidth: CGFloat?, subviews: Subviews) -> Arrangement {
        guard !subviews.isEmpty else {
            return Arrangement(bounds: .zero, placements: [])
        }

        let availableWidth = maxWidth.flatMap { $0.isFinite ? max(0, $0) : nil }
        let childProposal = ProposedViewSize(width: availableWidth, height: nil)

        var placements: [Placement] = []
        placements.reserveCapacity(subviews.count)

        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for index in subviews.indices {
            let measured = subviews[index].sizeThatFits(childProposal)
            let clampedWidth = availableWidth.map { min(measured.width, $0) } ?? measured.width
            let itemSize = CGSize(width: clampedWidth, height: measured.height)

            let nextX = currentX > 0 ? currentX + horizontalSpacing : 0
            if let limit = availableWidth,
               currentX > 0,
               nextX + itemSize.width > limit + 0.5 {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            let originX = currentX > 0 ? currentX + horizontalSpacing : 0
            let originY = currentY
            placements.append(
                Placement(index: index, origin: CGPoint(x: originX, y: originY), size: itemSize)
            )

            let endX = originX + itemSize.width
            maxUsedWidth = max(maxUsedWidth, endX)
            rowHeight = max(rowHeight, itemSize.height)
            currentX = endX
        }

        let totalHeight = currentY + rowHeight
        return Arrangement(
            bounds: CGSize(width: availableWidth ?? maxUsedWidth, height: totalHeight),
            placements: placements
        )
    }
}
