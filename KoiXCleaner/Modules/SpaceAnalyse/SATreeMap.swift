// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

// Squarified treemap layout, ported from the YMTreeMap pod 1.2.0
// (Adam Kaplan, Copyright 2017 Yahoo Holdings Inc., MIT License) that LemonSpaceAnalyse used.

final class SATreeMap {
    private struct Rect {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        mutating func align(using alignment: FrameAlignment) {
            if alignment == .highPrecision { return }
            let maxX = x + width
            let maxY = y + height
            x = Rect.alignPoint(x, using: alignment)
            y = Rect.alignPoint(y, using: alignment)
            width = Rect.alignPoint(maxX, using: alignment) - x
            height = Rect.alignPoint(maxY, using: alignment) - y
        }

        static func alignPoint(_ point: Double, using alignment: FrameAlignment) -> Double {
            if alignment == .highPrecision { return point }
            let integral = point.rounded(.towardZero)
            let fractional = point - integral
            let subPixel = alignment == .retinaSubPixel
            if subPixel && fractional < 0.25 {
                return integral
            } else if fractional < 0.5 {
                return integral + 0.5
            } else if subPixel && fractional < 0.75 {
                return integral + 0.5
            } else {
                return integral + 1.0
            }
        }
    }

    private enum LayoutDirection {
        case horizontal
        case vertical
    }

    enum FrameAlignment {
        /// Exact frames; may produce blurry, sub-pixel edges.
        case highPrecision
        /// Edges rounded to the nearest 0.5 (default).
        case retinaSubPixel
        /// Edges rounded to whole points.
        case integral
    }

    var alignment = FrameAlignment.retinaSubPixel
    let values: [Double]

    private lazy var allWeights: [Double] = {
        let total = values.reduce(0, +)
        return values.map { $0 / total }
    }()

    /// `values` must be non-negative and are used in the given order.
    init(values: [Double]) {
        self.values = values.map { max($0, 0) }
    }

    /// Port of `-tessellateInRect:`: one rect per value, in the same order.
    func tessellate(inRect rect: NSRect) -> [NSRect] {
        let rects = tessellate(weights: allWeights,
                               inRect: Rect(x: Double(rect.minX), y: Double(rect.minY),
                                            width: Double(rect.width), height: Double(rect.height)))
        return rects.map { NSRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
    }

    private func tessellate(weights: [Double], inRect rect: Rect) -> [Rect] {
        let rectArea = rect.width * rect.height
        var areas = weights.map { $0 * rectArea }
        var rects: [Rect] = []
        var canvas = rect
        while !areas.isEmpty {
            var remainingCanvas = canvas
            let newRects = tessellate(areas: areas, inRect: canvas, remaining: &remainingCanvas)
            rects.append(contentsOf: newRects)
            canvas = remainingCanvas
            areas.removeFirst(newRects.count)
        }
        return rects
    }

    private func tessellate(areas: [Double], inRect rect: Rect, remaining: inout Rect) -> [Rect] {
        let direction: LayoutDirection
        let length: Double
        if rect.width >= rect.height {
            direction = .horizontal
            length = rect.height
        } else {
            direction = .vertical
            length = rect.width
        }

        var aspectRatio = Double.greatestFiniteMagnitude
        var groupWeightAccumulator: Double = 0
        var acceptedAreas: [Double] = []
        for area in areas {
            let worst = worstAspectRatio(forWeights: acceptedAreas, groupWeight: groupWeightAccumulator,
                                         proposedWeight: area, withLength: length, maxAspect: aspectRatio)
            if worst > aspectRatio { break }
            acceptedAreas.append(area)
            groupWeightAccumulator += area
            aspectRatio = worst
        }
        // Guarantees progress even for degenerate (NaN) input.
        if acceptedAreas.isEmpty, let first = areas.first {
            acceptedAreas.append(first)
            groupWeightAccumulator += first
        }

        let computedWidth = groupWeightAccumulator / length
        var lengthOffset = direction == .horizontal ? rect.y : rect.x
        let rects = acceptedAreas.map { area -> Rect in
            let height = area / computedWidth
            let thisOffset = lengthOffset
            lengthOffset += height
            var layoutRect: Rect
            switch direction {
            case .horizontal:
                layoutRect = Rect(x: rect.x, y: thisOffset, width: computedWidth, height: height)
            case .vertical:
                layoutRect = Rect(x: thisOffset, y: rect.y, width: height, height: computedWidth)
            }
            layoutRect.align(using: alignment)
            return layoutRect
        }

        switch direction {
        case .horizontal:
            remaining = Rect(x: rect.x + computedWidth, y: rect.y, width: rect.width - computedWidth, height: rect.height)
        case .vertical:
            remaining = Rect(x: rect.x, y: rect.y + computedWidth, width: rect.width, height: rect.height - computedWidth)
        }
        return rects
    }

    private func worstAspectRatio(forWeights weights: [Double], groupWeight: Double, proposedWeight: Double,
                                  withLength length: Double, maxAspect limit: Double) -> Double {
        let computedGroupWeight = groupWeight + proposedWeight
        let width = computedGroupWeight / length
        var worstAspect = aspectRatio(width, proposedWeight / width)
        for weight in weights {
            worstAspect = max(aspectRatio(width, weight / width), worstAspect)
            if worstAspect > limit { break }
        }
        return worstAspect
    }

    private func aspectRatio(_ edge1: Double, _ edge2: Double) -> Double {
        edge1 > edge2 ? edge1 / edge2 : edge2 / edge1
    }
}
