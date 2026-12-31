//
//  TasteModel.swift
//  PixooTimer
//

import Foundation
import Accelerate

/// Predicts whether you'd save an artwork, from the ones you've saved and passed on.
///
/// It's a logistic regression over what the art looks like, how calm it is and how
/// many people like it.
nonisolated struct TasteModel: Sendable {
    typealias Example = (look: ArtLook, likes: Int?, saved: Bool)

    /// Fewer answers than this on either side say too little.
    private static let minimumAnswers = 5
    /// How much popularity and calm count next to content. Chosen by predicting
    /// each of five answer sheets from the other four.
    private static let factWeight: Float = 0.3
    private static let rounds = 1500

    private let likes: Scale
    private let motion: Scale
    private let average: [Float]
    private let weights: [Float]
    private let bias: Float

    init?(examples: [Example]) {
        let savedCount = examples.count(where: \.saved)
        let passedCount = examples.count - savedCount
        guard min(savedCount, passedCount) >= Self.minimumAnswers else { return nil }

        let likes = Scale(examples.compactMap { $0.likes.map(Self.likesValue) })
        let motion = Scale(examples.map { Self.motionValue($0.look) })
        var rows = examples.map { Self.features($0.look, likes: $0.likes, likesScale: likes, motionScale: motion) }

        var average = [Float](repeating: 0, count: rows[0].count)
        for row in rows { vDSP.add(average, row, result: &average) }
        vDSP.divide(average, Float(rows.count), result: &average)
        for index in rows.indices { vDSP.subtract(rows[index], average, result: &rows[index]) }

        // Saves and passes count the same in total, however many there are of each.
        let importance = examples.map {
            Float(examples.count) / Float(2 * ($0.saved ? savedCount : passedCount))
        }

        // Gradient descent with momentum. The step is short enough that it can't overshoot.
        let steepest = 1 + zip(rows, importance).reduce(Float(0)) {
            $0 + 0.25 * $1.1 * (vDSP.sumOfSquares($1.0) + 1)
        }
        let step = 1 / steepest
        var weights = [Float](repeating: 0, count: average.count), bias: Float = 0
        var ahead = weights, aheadBias = bias
        for round in 0..<Self.rounds {
            var slope = ahead, biasSlope: Float = 0
            for (index, row) in rows.enumerated() {
                let chance = 1 / (1 + exp(-(vDSP.dot(ahead, row) + aheadBias)))
                let miss = importance[index] * (chance - (examples[index].saved ? 1 : 0))
                vDSP.add(slope, vDSP.multiply(miss, row), result: &slope)
                biasSlope += miss
            }
            let next = vDSP.subtract(ahead, vDSP.multiply(step, slope))
            let nextBias = aheadBias - step * biasSlope
            let momentum = Float(round) / Float(round + 3)
            ahead = vDSP.add(next, vDSP.multiply(momentum, vDSP.subtract(next, weights)))
            aheadBias = nextBias + momentum * (nextBias - bias)
            weights = next
            bias = nextBias
        }

        self.likes = likes
        self.motion = motion
        self.average = average
        self.weights = weights
        self.bias = bias
    }

    /// Above zero means more like what you save than what you pass on.
    func score(_ look: ArtLook, likes count: Int?) -> Float {
        let features = Self.features(look, likes: count, likesScale: likes, motionScale: motion)
        guard features.count == weights.count else { return 0 }
        return vDSP.dot(weights, vDSP.subtract(features, average)) + bias
    }

    // MARK: - Private

    private struct Scale {
        private let mean: Float
        private let spread: Float

        init(_ values: [Float]) {
            let mean = values.isEmpty ? 0 : values.reduce(0, +) / Float(values.count)
            let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(max(values.count, 1))
            self.mean = mean
            spread = max(variance.squareRoot(), 0.001)
        }

        func callAsFunction(_ value: Float) -> Float {
            (value - mean) / spread
        }
    }

    private static func features(
        _ look: ArtLook, likes: Int?, likesScale: Scale, motionScale: Scale
    ) -> [Float] {
        look.content + [
            factWeight * (likes.map { likesScale(likesValue($0)) } ?? 0),
            factWeight * motionScale(motionValue(look))
        ]
    }

    private static func likesValue(_ likes: Int) -> Float {
        log(Float(max(likes, 0)) + 1)
    }

    private static func motionValue(_ look: ArtLook) -> Float {
        log(look.motion + 0.1)
    }
}
