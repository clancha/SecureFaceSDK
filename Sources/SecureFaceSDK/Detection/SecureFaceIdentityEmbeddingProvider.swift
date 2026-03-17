import Foundation

#if canImport(CoreML)
import CoreML
#endif

@available(iOS 15.0, macOS 10.15, *)
public protocol SecureFaceIdentityEmbeddingProvider {
    var mode: SecureFaceIdentityConsistencyMode { get }

    func makeEmbedding(
        fromBGRFaceCrop bgrFaceCrop: [UInt8],
        imageSide: Int
    ) throws -> [Float]
}

@available(iOS 15.0, macOS 10.15, *)
public struct SecureFaceTextureEmbeddingProvider: SecureFaceIdentityEmbeddingProvider {
    public var mode: SecureFaceIdentityConsistencyMode {
        .textureDescriptor
    }

    public init() {}

    public func makeEmbedding(
        fromBGRFaceCrop bgrFaceCrop: [UInt8],
        imageSide: Int
    ) throws -> [Float] {
        guard imageSide > 0, bgrFaceCrop.count == imageSide * imageSide * 3 else {
            return []
        }

        let descriptorGridSide = 16
        let descriptorCount = descriptorGridSide * descriptorGridSide
        var sums = [Float](repeating: 0, count: descriptorCount)
        var counts = [Int](repeating: 0, count: descriptorCount)

        for y in 0..<imageSide {
            let cellY = min(descriptorGridSide - 1, (y * descriptorGridSide) / imageSide)

            for x in 0..<imageSide {
                let cellX = min(descriptorGridSide - 1, (x * descriptorGridSide) / imageSide)
                let descriptorIndex = (cellY * descriptorGridSide) + cellX
                let pixelIndex = ((y * imageSide) + x) * 3

                let b = Float(bgrFaceCrop[pixelIndex])
                let g = Float(bgrFaceCrop[pixelIndex + 1])
                let r = Float(bgrFaceCrop[pixelIndex + 2])
                let luminance = ((0.114 * b) + (0.587 * g) + (0.299 * r)) / 255

                sums[descriptorIndex] += luminance
                counts[descriptorIndex] += 1
            }
        }

        var descriptor = [Float](repeating: 0, count: descriptorCount)
        for index in 0..<descriptorCount {
            guard counts[index] > 0 else { continue }
            descriptor[index] = sums[index] / Float(counts[index])
        }

        Self.normalizeL2(&descriptor)
        return descriptor
    }

    private static func normalizeL2(_ vector: inout [Float]) {
        guard !vector.isEmpty else { return }

        let mean = vector.reduce(0, +) / Float(vector.count)
        var variance: Float = 0
        for value in vector {
            let centered = value - mean
            variance += centered * centered
        }

        let std = sqrt(max(variance / Float(vector.count), 0.000001))
        for index in vector.indices {
            vector[index] = (vector[index] - mean) / std
        }

        var norm: Float = 0
        for value in vector {
            norm += value * value
        }
        let safeNorm = sqrt(max(norm, 0.000001))
        for index in vector.indices {
            vector[index] /= safeNorm
        }
    }
}

#if canImport(CoreML)
@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceFaceNetEmbeddingProvider: SecureFaceIdentityEmbeddingProvider {
    public enum InputLayout: Equatable {
        case nchw
        case nhwc
    }

    public enum InputNormalization: Equatable {
        case zeroToOne
        case minusOneToOne
    }

    public enum FaceNetError: Error, Equatable {
        case modelFileNotFound(path: String)
        case unsupportedModelInput(name: String)
        case invalidInputImageSide(expected: Int, received: Int)
        case outputEmbeddingNotFound(name: String?)
        case emptyEmbedding
    }

    public struct Configuration: Equatable {
        public var modelPath: String
        public var inputFeatureName: String
        public var outputFeatureName: String?
        public var inputImageSide: Int
        public var inputLayout: InputLayout
        public var inputNormalization: InputNormalization

        public init(
            modelPath: String,
            inputFeatureName: String = "input",
            outputFeatureName: String? = nil,
            inputImageSide: Int = 160,
            inputLayout: InputLayout = .nhwc,
            inputNormalization: InputNormalization = .minusOneToOne
        ) {
            self.modelPath = modelPath
            self.inputFeatureName = inputFeatureName
            self.outputFeatureName = outputFeatureName
            self.inputImageSide = max(1, inputImageSide)
            self.inputLayout = inputLayout
            self.inputNormalization = inputNormalization
        }
    }

    public var mode: SecureFaceIdentityConsistencyMode {
        .faceNetEmbedding
    }

    public let configuration: Configuration

    private let model: MLModel

    public init(configuration: Configuration) throws {
        self.configuration = configuration

        let path = configuration.modelPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            throw FaceNetError.modelFileNotFound(path: configuration.modelPath)
        }

        model = try MLModel(contentsOf: URL(fileURLWithPath: path))
    }

    public func makeEmbedding(
        fromBGRFaceCrop bgrFaceCrop: [UInt8],
        imageSide: Int
    ) throws -> [Float] {
        guard imageSide == configuration.inputImageSide else {
            throw FaceNetError.invalidInputImageSide(
                expected: configuration.inputImageSide,
                received: imageSide
            )
        }

        let expectedByteCount = imageSide * imageSide * 3
        guard bgrFaceCrop.count == expectedByteCount else {
            throw FaceNetError.invalidInputImageSide(
                expected: configuration.inputImageSide,
                received: imageSide
            )
        }

        let floatInput = makeNormalizedRGBInput(
            fromBGRFaceCrop: bgrFaceCrop,
            imageSide: imageSide
        )
        let inputArray = try makeInputArray(
            from: floatInput,
            imageSide: imageSide
        )

        let provider = try MLDictionaryFeatureProvider(
            dictionary: [configuration.inputFeatureName: inputArray]
        )
        let output = try model.prediction(from: provider)
        let embeddingArray = try resolveEmbeddingArray(from: output)

        var embedding = [Float]()
        embedding.reserveCapacity(embeddingArray.count)
        for index in 0..<embeddingArray.count {
            embedding.append(Float(truncating: embeddingArray[index]))
        }

        guard !embedding.isEmpty else {
            throw FaceNetError.emptyEmbedding
        }
        normalizeL2(&embedding)
        return embedding
    }

    private func makeInputArray(
        from input: [Float],
        imageSide: Int
    ) throws -> MLMultiArray {
        let shape: [NSNumber]
        switch configuration.inputLayout {
        case .nchw:
            shape = [1, 3, NSNumber(value: imageSide), NSNumber(value: imageSide)]
        case .nhwc:
            shape = [1, NSNumber(value: imageSide), NSNumber(value: imageSide), 3]
        }

        let inputArray = try MLMultiArray(shape: shape, dataType: .float32)
        guard inputArray.count == input.count else {
            throw FaceNetError.unsupportedModelInput(name: configuration.inputFeatureName)
        }

        for index in 0..<input.count {
            inputArray[index] = NSNumber(value: input[index])
        }
        return inputArray
    }

    private func makeNormalizedRGBInput(
        fromBGRFaceCrop bgrFaceCrop: [UInt8],
        imageSide: Int
    ) -> [Float] {
        let pixelCount = imageSide * imageSide
        var output = [Float]()
        output.reserveCapacity(pixelCount * 3)

        switch configuration.inputLayout {
        case .nhwc:
            for pixelIndex in 0..<pixelCount {
                let sourceIndex = pixelIndex * 3
                let r = normalizeChannel(Float(bgrFaceCrop[sourceIndex + 2]) / 255)
                let g = normalizeChannel(Float(bgrFaceCrop[sourceIndex + 1]) / 255)
                let b = normalizeChannel(Float(bgrFaceCrop[sourceIndex]) / 255)
                output.append(r)
                output.append(g)
                output.append(b)
            }

        case .nchw:
            var channelR = [Float]()
            var channelG = [Float]()
            var channelB = [Float]()
            channelR.reserveCapacity(pixelCount)
            channelG.reserveCapacity(pixelCount)
            channelB.reserveCapacity(pixelCount)

            for pixelIndex in 0..<pixelCount {
                let sourceIndex = pixelIndex * 3
                channelR.append(normalizeChannel(Float(bgrFaceCrop[sourceIndex + 2]) / 255))
                channelG.append(normalizeChannel(Float(bgrFaceCrop[sourceIndex + 1]) / 255))
                channelB.append(normalizeChannel(Float(bgrFaceCrop[sourceIndex]) / 255))
            }

            output.append(contentsOf: channelR)
            output.append(contentsOf: channelG)
            output.append(contentsOf: channelB)
        }

        return output
    }

    private func normalizeChannel(_ value: Float) -> Float {
        switch configuration.inputNormalization {
        case .zeroToOne:
            return value
        case .minusOneToOne:
            return (value * 2) - 1
        }
    }

    private func resolveEmbeddingArray(
        from output: MLFeatureProvider
    ) throws -> MLMultiArray {
        if let explicitName = configuration.outputFeatureName {
            if let array = output.featureValue(for: explicitName)?.multiArrayValue {
                return array
            }
            throw FaceNetError.outputEmbeddingNotFound(name: explicitName)
        }

        for featureName in output.featureNames {
            if let array = output.featureValue(for: featureName)?.multiArrayValue {
                return array
            }
        }

        throw FaceNetError.outputEmbeddingNotFound(name: nil)
    }

    private func normalizeL2(_ vector: inout [Float]) {
        var norm: Float = 0
        for value in vector {
            norm += value * value
        }
        let safeNorm = sqrt(max(norm, 0.000001))
        for index in vector.indices {
            vector[index] /= safeNorm
        }
    }
}
#endif
