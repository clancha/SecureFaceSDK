import AVFoundation
import Foundation

@available(iOS 15.0, macOS 10.15, *)
public final class SecureFaceCamera: NSObject {
    public struct Configuration {
        public var preset: AVCaptureSession.Preset
        public var videoOrientation: AVCaptureVideoOrientation
        public var isMirrored: Bool
        public var preferredFPS: Int?
        public var alwaysDiscardsLateVideoFrames: Bool
        public var pixelFormatType: OSType

        public init(
            preset: AVCaptureSession.Preset = .high,
            videoOrientation: AVCaptureVideoOrientation = .portrait,
            isMirrored: Bool = true,
            preferredFPS: Int? = nil,
            alwaysDiscardsLateVideoFrames: Bool = true,
            pixelFormatType: OSType = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ) {
            self.preset = preset
            self.videoOrientation = videoOrientation
            self.isMirrored = isMirrored
            self.preferredFPS = preferredFPS
            self.alwaysDiscardsLateVideoFrames = alwaysDiscardsLateVideoFrames
            self.pixelFormatType = pixelFormatType
        }
    }

    public typealias SampleBufferHandler = (CMSampleBuffer) -> Void
    public typealias PixelBufferHandler = (CVPixelBuffer) -> Void

    public weak var delegate: SecureFaceCameraDelegate?
    public var onSampleBuffer: SampleBufferHandler?
    public var onPixelBuffer: PixelBufferHandler?

    public var isLoggingEnabled: Bool = false
    public var logHandler: ((String) -> Void)?

    public var isRunning: Bool {
        readState { $0.isRunning }
    }

    public static var authorizationStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    public static func requestPermission(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video, completionHandler: completion)
    }

    private struct State {
        var isRunning = false
        var isConfigured = false
        var configuration = Configuration()
    }

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.secureface.sdk.session", qos: .userInitiated)
    private let outputQueue = DispatchQueue(label: "com.secureface.sdk.output", qos: .userInitiated)
    private let stateQueue = DispatchQueue(label: "com.secureface.sdk.state", attributes: .concurrent)
    private let sessionQueueKey = DispatchSpecificKey<UInt8>()
    private let sessionQueueValue: UInt8 = 1

    private var state = State()
    private var videoInput: AVCaptureDeviceInput?
    private var videoOutput: AVCaptureVideoDataOutput?

    public override init() {
        super.init()
        sessionQueue.setSpecific(key: sessionQueueKey, value: sessionQueueValue)
    }

    deinit {
        teardownSession()
    }

    public func configure(_ config: Configuration) throws {
        try runOnSessionQueueSync {
            guard Self.authorizationStatus == .authorized else {
                throw SecureFaceError.unauthorized
            }

            do {
                try configureSession(config)
                log("Camera configured successfully.")
            } catch let error as SecureFaceError {
                log("Configuration failed: \(error.localizedDescription)")
                throw error
            } catch {
                let wrapped = SecureFaceError.configurationFailed(reason: error.localizedDescription)
                log("Configuration failed: \(wrapped.localizedDescription)")
                throw wrapped
            }
        }
    }

    public func start() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard readState({ $0.isConfigured }) else {
                notifyFailure(.notConfigured)
                return
            }
            guard Self.authorizationStatus == .authorized else {
                notifyFailure(.unauthorized)
                return
            }
            guard !session.isRunning else {
                setRunningStateIfNeeded(true)
                return
            }

            session.startRunning()
            setRunningStateIfNeeded(session.isRunning)
            log("Session started: \(session.isRunning)")
        }
    }

    public func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard session.isRunning else {
                setRunningStateIfNeeded(false)
                return
            }

            session.stopRunning()
            setRunningStateIfNeeded(session.isRunning)
            log("Session stopped: \(!session.isRunning)")
        }
    }

    public func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = runOnSessionQueueSync {
            AVCaptureVideoPreviewLayer(session: session)
        }

        let currentConfig = readState { $0.configuration }
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection {
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = currentConfig.videoOrientation
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = currentConfig.isMirrored
            }
        }
        return layer
    }

    private func configureSession(_ config: Configuration) throws {
        if session.isRunning {
            session.stopRunning()
            setRunningStateIfNeeded(false)
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        guard session.canSetSessionPreset(config.preset) else {
            throw SecureFaceError.configurationFailed(reason: "Preset \(config.preset.rawValue) is not supported.")
        }
        session.sessionPreset = config.preset

        if let input = videoInput {
            session.removeInput(input)
            videoInput = nil
        }
        if let output = videoOutput {
            output.setSampleBufferDelegate(nil, queue: nil)
            session.removeOutput(output)
            videoOutput = nil
        }

        guard let frontCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            throw SecureFaceError.noCamera
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: frontCamera)
        } catch {
            throw SecureFaceError.configurationFailed(reason: "Unable to create camera input: \(error.localizedDescription)")
        }

        guard session.canAddInput(input) else {
            throw SecureFaceError.cannotAddInput
        }
        session.addInput(input)
        videoInput = input

        if let preferredFPS = config.preferredFPS {
            try configureFrameRate(preferredFPS, for: frontCamera)
        }

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = config.alwaysDiscardsLateVideoFrames
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(config.pixelFormatType)]
        output.setSampleBufferDelegate(self, queue: outputQueue)

        guard session.canAddOutput(output) else {
            throw SecureFaceError.cannotAddOutput
        }
        session.addOutput(output)
        videoOutput = output

        guard let connection = output.connection(with: .video) else {
            throw SecureFaceError.configurationFailed(reason: "Missing output video connection.")
        }
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = config.videoOrientation
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = config.isMirrored
        }

        writeState {
            $0.isConfigured = true
            $0.configuration = config
        }
    }

    private func configureFrameRate(_ fps: Int, for device: AVCaptureDevice) throws {
        guard fps > 0 else {
            throw SecureFaceError.invalidFrameRate(fps)
        }

        let supportsFPS = device.activeFormat.videoSupportedFrameRateRanges.contains { range in
            Double(fps) >= range.minFrameRate && Double(fps) <= range.maxFrameRate
        }
        guard supportsFPS else {
            throw SecureFaceError.invalidFrameRate(fps)
        }

        let duration = CMTime(value: 1, timescale: CMTimeScale(fps))
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        } catch {
            throw SecureFaceError.configurationFailed(reason: "Unable to set FPS: \(error.localizedDescription)")
        }
    }

    private func runOnSessionQueueSync<T>(_ work: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: sessionQueueKey) == sessionQueueValue {
            return try work()
        }
        return try sessionQueue.sync(execute: work)
    }

    private func teardownSession() {
        let teardownBlock = {
            self.videoOutput?.setSampleBufferDelegate(nil, queue: nil)
            if self.session.isRunning {
                self.session.stopRunning()
            }
            if let output = self.videoOutput {
                self.session.removeOutput(output)
            }
            if let input = self.videoInput {
                self.session.removeInput(input)
            }
            self.videoOutput = nil
            self.videoInput = nil
            self.writeState {
                $0.isConfigured = false
                $0.isRunning = false
            }
        }

        if DispatchQueue.getSpecific(key: sessionQueueKey) == sessionQueueValue {
            teardownBlock()
        } else {
            sessionQueue.sync(execute: teardownBlock)
        }
    }

    private func notifyFailure(_ error: SecureFaceError) {
        log("Camera error: \(error.localizedDescription)")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceCamera(self, didFail: error)
        }
    }

    private func setRunningStateIfNeeded(_ newValue: Bool) {
        let shouldNotify = stateQueue.sync(flags: .barrier) { () -> Bool in
            let changed = state.isRunning != newValue
            state.isRunning = newValue
            return changed
        }

        guard shouldNotify else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            delegate?.secureFaceCamera(self, didChangeRunning: newValue)
        }
    }

    private func readState<T>(_ block: (State) -> T) -> T {
        stateQueue.sync {
            block(state)
        }
    }

    private func writeState(_ block: (inout State) -> Void) {
        stateQueue.sync(flags: .barrier) {
            block(&state)
        }
    }

    private func log(_ message: String) {
        guard isLoggingEnabled else { return }
        if let logHandler {
            logHandler(message)
        } else {
            print("[SecureFaceSDK] \(message)")
        }
    }
}

@available(iOS 15.0, macOS 10.15, *)
extension SecureFaceCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    public func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        delegate?.secureFaceCamera(self, didOutput: sampleBuffer)
        onSampleBuffer?(sampleBuffer)

        if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            delegate?.secureFaceCamera(self, didOutput: pixelBuffer)
            onPixelBuffer?(pixelBuffer)
        }
    }
}
