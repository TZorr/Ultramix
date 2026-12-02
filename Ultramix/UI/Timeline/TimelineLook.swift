//
//  TimelineLook.swift
//  Ultramix
//
//  How solid the timeline draws what Settings › Appearance can change: the
//  clips' own background, the grid's lines and the lanes' tint. The defaults
//  are the look the timeline had before there was a choice.
//
//  The views read the stored values and hand them to the Canvas in the
//  snapshot, the way the accent travels: a Canvas cannot observe them itself.
//

import Foundation

struct TimelineLook: Equatable {
    static let clipFillKey = "timelineClipFill"
    static let gridStrengthKey = "timelineGridStrength"
    static let laneTintKey = "timelineLaneTint"

    static let standard = TimelineLook(clipFill: 0.5, gridStrength: 1, laneTint: 0.035)

    /// Ends at 75 %: the waveform is drawn in the clip's own colour, so on a
    /// solid clip there would be nothing left to see of it.
    static let clipFillRange = 0.10...0.75
    static let gridStrengthRange = 0.5...2.5
    static let laneTintRange = 0.0...0.20

    /// The opacity of a clip's background, in its lane's colour.
    let clipFill: Double
    /// Multiplies the opacity of the bar and beat lines; the ruler keeps its own.
    let gridStrength: Double
    /// The opacity of the lane's colour behind its clips, while it is heard.
    let laneTint: Double

    /// Held to the ranges, whatever was stored.
    init(clipFill: Double, gridStrength: Double, laneTint: Double) {
        func held(_ value: Double, _ range: ClosedRange<Double>) -> Double {
            min(max(value, range.lowerBound), range.upperBound)
        }
        self.clipFill = held(clipFill, Self.clipFillRange)
        self.gridStrength = held(gridStrength, Self.gridStrengthRange)
        self.laneTint = held(laneTint, Self.laneTintRange)
    }
}
