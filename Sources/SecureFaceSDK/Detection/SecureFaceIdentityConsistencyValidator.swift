import CoreVideo
import Foundation

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceIdentityConsistencySnapshot: Equatable {
    public let timestampInMilliseconds: Int
    public let bgrFaceCrop: [UInt8]

    public init(
        timestampInMilliseconds: Int,
        bgrFaceCrop: [UInt8]
    ) {
        self.timestampInMilliseconds = timestampInMilliseconds
        self.bgrFaceCrop = bgrFaceCrop
    }
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceIdentityConsistencyMode: Equatable {
    case faceNetEmbedding
    case textureDescriptor
}

@available(iOS 15.0, macOS 10.15, *)
public enum SecureFaceIdentityConsistencyDecision: Equatable {
    case accepted
    case notEnoughSnapshots(required: Int, captured: Int)
    case mismatch(maxDistance: Float, threshold: Float)
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceIdentityConsistencyAssessment: Equatable {
    public let decision: SecureFaceIdentityConsistencyDecision
    public let mode: SecureFaceIdentityConsistencyMode
    public let comparedSnapshotCount: Int
    public let distancesToSnapshots: [Float]
    public let threshold: Float

    public var isAccepted: Bool {
        decision == .accepted
    }
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceIdentityConsistencyValidation: Equatable {
    public let assessment: SecureFaceIdentityConsistencyAssessment
    public let randomSnapshots: [SecureFaceIdentityConsistencySnapshot]
    public let finalFaceCropBGR: [UInt8]
}

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceIdentityConsistencyValidator {
    private struct StoredSnapshot {
        let snapshot: SecureFaceIdentityConsistencySnapshot
        let embedding: [Float]
    }

    public struct Configuration: Equatable {
        public var minimumRandomSnapshots: Int
        public var maximumRandomSnapshots: Int
        public var randomSnapshotIntervalMilliseconds: ClosedRange<Int>
        public var maxEmbeddingDistance: Float
        public var cropOptions: SecureFaceFaceCropOptions

        public init(
            minimumRandomSnapshots: Int = 3,
            maximumRandomSnapshots: Int = 6,
            randomSnapshotIntervalMilliseconds: ClosedRange<Int> = 350...900,
            maxEmbeddingDistance: Float = 0.80,
            cropOptions: SecureFaceFaceCropOptions = SecureFaceFaceCropOptions()
        ) {
            let safeMinSnapshots = max(1, minimumRandomSnapshots)
            let safeMaxSnapshots = max(safeMinSnapshots, maximumRandomSnapshots)
            let safeLowerInterval = max(1, randomSnapshotIntervalMilliseconds.lowerBound)
            let safeUpperInterval = max(safeLowerInterval, randomSnapshotIntervalMilliseconds.upperBound)

            self.minimumRandomSnapshots = safeMinSnapshots
            self.maximumRandomSnapshots = safeMaxSnapshots
            self.randomSnapshotIntervalMilliseconds = safeLowerInterval...safeUpperInterval
            self.maxEmbeddingDistance = max(0.001, maxEmbeddingDistance)
            self.cropOptions = cropOptions
        }
    }

    public let configuration: Configuration

    public var capturedSnapshotCount: Int {
        stateQueue.sync { storedSnapshots.count }
    }

    public var capturedSnapshots: [SecureFaceIdentityConsistencySnapshot] {
        stateQueue.sync { storedSnapshots.map(\.snapshot) }
    }

    public var canRunFinalValidation: Bool {
        capturedSnapshotCount >= configuration.minimumRandomSnapshots
    }

    private let cropper: SecureFaceFaceCropper
    private let embeddingProvider: any SecureFaceIdentityEmbeddingProvider
    private let randomIntervalProvider: (ClosedRange<Int>) -> Int
    private let stateQueue = DispatchQueue(label: "com.secureface.sdk.identity-consistency")
    private var storedSnapshots: [StoredSnapshot] = []
    private var nextSnapshotDueTimestamp: Int?

    public init(
        configuration: Configuration = Configuration(),
        cropper: SecureFaceFaceCropper = SecureFaceFaceCropper(),
        embeddingProvider: any SecureFaceIdentityEmbeddingProvider = SecureFaceTextureEmbeddingProvider()
    ) {
        self.configuration = configuration
        self.cropper = cropper
        self.embeddingProvider = embeddingProvider
        self.randomIntervalProvider = { Int.random(in: $0) }
    }

    init(
        configuration: Configuration,
        cropper: SecureFaceFaceCropper = SecureFaceFaceCropper(),
        embeddingProvider: any SecureFaceIdentityEmbeddingProvider = SecureFaceTextureEmbeddingProvider(),
        randomIntervalProvider: @escaping (ClosedRange<Int>) -> Int
    ) {
        self.configuration = configuration
        self.cropper = cropper
        self.embeddingProvider = embeddingProvider
        self.randomIntervalProvider = randomIntervalProvider
    }

    public func reset() {
        stateQueue.sync {
            storedSnapshots.removeAll(keepingCapacity: true)
            nextSnapshotDueTimestamp = nil
        }
    }

    public func processFrame(
        pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment
    ) {
        guard assessment.faceCount == 1, assessment.faceBoundingBoxNormalized != nil else {
            return
        }

        let dueTimestamp = stateQueue.sync { () -> Int? in
            if storedSnapshots.count >= configuration.maximumRandomSnapshots {
                return nil
            }
            if nextSnapshotDueTimestamp == nil {
                nextSnapshotDueTimestamp = assessment.timestampInMilliseconds + nextSnapshotIntervalMilliseconds()
            }
            return nextSnapshotDueTimestamp
        }

        guard let dueTimestamp else { return }
        guard assessment.timestampInMilliseconds >= dueTimestamp else { return }

        do {
            let snapshot = try makeStoredSnapshot(
                pixelBuffer: pixelBuffer,
                assessment: assessment
            )

            stateQueue.sync {
                guard storedSnapshots.count < configuration.maximumRandomSnapshots else { return }
                storedSnapshots.append(snapshot)
                nextSnapshotDueTimestamp = assessment.timestampInMilliseconds + nextSnapshotIntervalMilliseconds()
            }
        } catch {
            stateQueue.sync {
                nextSnapshotDueTimestamp = assessment.timestampInMilliseconds + nextSnapshotIntervalMilliseconds()
            }
        }
    }

    public func validateFinalFrame(
        pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment
    ) throws -> SecureFaceIdentityConsistencyValidation {
        let finalSnapshot = try makeStoredSnapshot(
            pixelBuffer: pixelBuffer,
            assessment: assessment
        )

        let randomSnapshots = stateQueue.sync { storedSnapshots }
        let distances = randomSnapshots.map { randomSnapshot in
            Self.embeddingDistance(
                from: finalSnapshot.embedding,
                to: randomSnapshot.embedding
            )
        }
        let decision = makeDecision(
            comparedSnapshotCount: distances.count,
            threshold: configuration.maxEmbeddingDistance,
            distances: distances
        )

        let identityAssessment = SecureFaceIdentityConsistencyAssessment(
            decision: decision,
            mode: embeddingProvider.mode,
            comparedSnapshotCount: distances.count,
            distancesToSnapshots: distances,
            threshold: configuration.maxEmbeddingDistance
        )

        return SecureFaceIdentityConsistencyValidation(
            assessment: identityAssessment,
            randomSnapshots: randomSnapshots.map(\.snapshot),
            finalFaceCropBGR: finalSnapshot.snapshot.bgrFaceCrop
        )
    }

    private func nextSnapshotIntervalMilliseconds() -> Int {
        max(1, randomIntervalProvider(configuration.randomSnapshotIntervalMilliseconds))
    }

    private func makeDecision(
        comparedSnapshotCount: Int,
        threshold: Float,
        distances: [Float]
    ) -> SecureFaceIdentityConsistencyDecision {
        guard comparedSnapshotCount >= configuration.minimumRandomSnapshots else {
            return .notEnoughSnapshots(
                required: configuration.minimumRandomSnapshots,
                captured: comparedSnapshotCount
            )
        }

        let maxDistance = distances.max() ?? 0
        guard maxDistance <= threshold else {
            return .mismatch(maxDistance: maxDistance, threshold: threshold)
        }
        return .accepted
    }

    private func makeStoredSnapshot(
        pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment
    ) throws -> StoredSnapshot {
        let bgrFaceCrop = try cropper.makeBGRFaceCrop(
            from: pixelBuffer,
            assessment: assessment,
            options: configuration.cropOptions
        )
        let embedding = try embeddingProvider.makeEmbedding(
            fromBGRFaceCrop: bgrFaceCrop,
            imageSide: configuration.cropOptions.outputSize
        )

        return StoredSnapshot(
            snapshot: SecureFaceIdentityConsistencySnapshot(
                timestampInMilliseconds: assessment.timestampInMilliseconds,
                bgrFaceCrop: bgrFaceCrop
            ),
            embedding: embedding
        )
    }

    private static func embeddingDistance(
        from lhs: [Float],
        to rhs: [Float]
    ) -> Float {
        guard lhs.count == rhs.count, !lhs.isEmpty else {
            return Float.greatestFiniteMagnitude
        }

        var squaredSum: Float = 0
        for index in lhs.indices {
            let delta = lhs[index] - rhs[index]
            squaredSum += delta * delta
        }
        return sqrt(squaredSum)
    }
}
