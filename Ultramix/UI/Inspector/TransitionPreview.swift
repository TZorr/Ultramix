//
//  TransitionPreview.swift
//  Ultramix
//
//  A picture of a transition before it is applied: the two records in their
//  lanes' colours, each as high as it is loud, and a line for every filter
//  and pan it moves. Drawn from the same functions that write the points
//  (TransitionMoves), so what it shows is what Apply does.
//
//  The lines lie as on the timeline: a low-pass is open at the top, a
//  high-pass off at the bottom, the centre of pan in the middle. Each starts
//  or ends at its neutral place, so its name stands there, on its own
//  record's side, and no two names meet.
//

import SwiftUI

struct TransitionPreview: View {
    let moves: TransitionMoves
    let outgoing: Color
    let incoming: Color
    /// What the picture shows, in words.
    let summary: String

    /// Where the overlap lies in the picture; beside it each record alone.
    private static let overlap = 0.24...0.76
    private static let steps = 48

    var body: some View {
        Canvas { context, size in
            volume(&context, size, incoming: false)
            volume(&context, size, incoming: true)
            for kind in [AutomationKind.lowPass, .highPass, .pan] {
                line(&context, size, kind, incoming: false)
                line(&context, size, kind, incoming: true)
            }
        }
        .frame(height: 48)
        .background(Color.black.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .help(summary)
        .accessibilityElement()
        .accessibilityLabel("Preview")
        .accessibilityValue(summary)
    }

    private func x(_ t: Double, _ size: CGSize) -> CGFloat {
        size.width * (Self.overlap.lowerBound + t * (Self.overlap.upperBound - Self.overlap.lowerBound))
    }

    /// A record: full on its own side, and as high as its volume is in the
    /// overlap. One whose volume is not moved stops, or starts, at full.
    private func volume(_ context: inout GraphicsContext, _ size: CGSize, incoming: Bool) {
        let side = incoming ? moves.incoming : moves.outgoing
        let top: CGFloat = 4
        var edge = (0...Self.steps).map { step in
            let t = Double(step) / Double(Self.steps)
            let gain = side.volume.value(t, incoming: incoming) ?? 1
            return CGPoint(x: x(t, size), y: size.height - (size.height - top) * min(max(gain, 0), 1))
        }
        if incoming {
            edge.append(CGPoint(x: size.width, y: top))
        } else {
            edge.insert(CGPoint(x: 0, y: top), at: 0)
        }
        var area = Path()
        area.move(to: CGPoint(x: edge[0].x, y: size.height))
        area.addLines([CGPoint(x: edge[0].x, y: size.height)] + edge + [CGPoint(x: edge[edge.count - 1].x, y: size.height)])
        area.closeSubpath()
        var outline = Path()
        outline.addLines(edge)
        let color = incoming ? self.incoming : outgoing
        context.fill(area, with: .color(color.opacity(incoming ? 0.8 : 0.9)))
        // Two lanes can have one colour: the edge keeps the records apart.
        context.stroke(outline, with: .color(.black.opacity(0.45)), lineWidth: 1)
    }

    private func line(_ context: inout GraphicsContext, _ size: CGSize, _ kind: AutomationKind, incoming: Bool) {
        guard let value = moves.recipe(incoming: incoming)[kind] else { return }
        let range = kind.range
        let neutral = kind == .lowPass ? range.upperBound : kind == .highPass ? range.lowerBound : 0
        let values = (0...Self.steps).map { value(Double($0) / Double(Self.steps)) }
        // "Centre" holds the record where it is: nothing to see.
        guard values.contains(where: { abs($0 - neutral) > 1e-6 }) else { return }
        let inset: CGFloat = 9
        func y(_ value: Double) -> CGFloat {
            let share = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            return size.height - inset - (size.height - 2 * inset) * min(max(share, 0), 1)
        }
        var path = Path()
        path.addLines(values.enumerated().map { CGPoint(x: x(Double($0.offset) / Double(Self.steps), size), y: y($0.element)) })
        context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [4, 3]))
        // Its name where the record is still, or again, as it is.
        let center = CGPoint(x: incoming ? x(1, size) + 18 : x(0, size) - 18, y: y(neutral))
        let box = CGRect(x: center.x - 13, y: center.y - 6, width: 26, height: 12)
        context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(.black.opacity(0.6)))
        context.draw(Text(kind.shortName).font(.system(size: 8.5, weight: .bold)).foregroundStyle(Color.white), at: center)
    }
}
