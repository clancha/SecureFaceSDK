# SecureFaceSDK (v0.1)

SDK iOS para captura segura de cámara frontal y entrega de frames en tiempo real.

## Que hace este SDK

- Captura video desde la camara frontal (`AVFoundation`).
- Entrega frames por delegado:
  - `CMSampleBuffer`
  - `CVPixelBuffer` (opcional)
- Permite crear `AVCaptureVideoPreviewLayer` para mostrar preview en la app host.
- Permite configuracion basica:
  - `preset`
  - `videoOrientation`
  - `isMirrored`
  - `preferredFPS` (opcional)
- Gestiona un secreto de registro generado localmente y almacenado en Keychain.
- Integra deteccion facial en vivo con MediaPipe cuando el SDK se consume via CocoaPods.
- Mantiene fallback con Vision cuando se integra solo por SPM sin MediaPipe enlazado.
- Incluye reglas de validacion para captura:
  - solo un rostro en pantalla
  - confianza minima configurable (ejemplo 80%)
- Incluye overlay UI responsive para mostrar estado de validacion en tiempo real.
- Incluye `SecureFaceFaceCropper` para recortar rostro detectado y exportar BGR (`160x160x3`).
- Usa colas dedicadas para no bloquear el hilo principal:
  - `sessionQueue`
  - `outputQueue`

## Que NO hace (a proposito en v0.1)

- No implementa backend.
- No implementa login.
- No implementa anti-spoofing avanzado (solo retos basicos configurables).
- No implementa transporte seguro ni protocolo criptografico de backend.

## Requisitos

- iOS 15+
- Swift 5.9+
- Xcode con soporte SPM moderno
- CocoaPods 1.11+ (recomendado para usar MediaPipe real desde el SDK)

## API publica principal

```swift
public final class SecureFaceCamera {
    public struct Configuration
    public weak var delegate: SecureFaceCameraDelegate?

    public static var authorizationStatus: AVAuthorizationStatus { get }
    public static func requestPermission(completion: @escaping (Bool) -> Void)

    public func configure(_ config: Configuration) throws
    public func start()
    public func stop()
    public var isRunning: Bool { get }
    public func makePreviewLayer() -> AVCaptureVideoPreviewLayer

    // Alternativa a delegado
    public var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    public var onPixelBuffer: ((CVPixelBuffer) -> Void)?
}
```

```swift
public final class SecureFaceSecretStore {
    public enum RegistrationStatus {
        case created
        case existing
    }

    @discardableResult
    public func registerIfNeeded() throws -> RegistrationStatus
    public func secret() throws -> Data
    @discardableResult
    public func rotateSecret() throws -> Data
    public func hasSecret() throws -> Bool
    public func deleteSecret() throws
}
```

```swift
public final class SecureFaceMediaPipeFaceDetector: NSObject {
    public struct Configuration {
        public var modelPath: String? // opcional (ruta absoluta)
        public var modelName: String
        public var modelFileExtension: String
        public var modelDirectory: String? // default: "Models"
        public var rules: SecureFaceFaceGateRules
        public var minDetectionConfidence: Float
        public var minSuppressionThreshold: Float
    }

    public weak var delegate: SecureFaceMediaPipeFaceDetectorDelegate?
    public weak var forwardCameraDelegate: SecureFaceCameraDelegate?
    public var onAssessment: ((SecureFaceFaceAssessment) -> Void)?
    public var onError: ((Error) -> Void)?

    public init(configuration: Configuration) throws
    public func process(sampleBuffer: CMSampleBuffer)
}

public struct SecureFaceFaceGateRules {
    public var requiresSingleFace: Bool
    public var minConfidence: Float
}

public final class SecureFaceFaceGateOverlayView: UIView
```

```swift
public enum SecureFaceChallenge {
    case blinkBothEyes
    case winkLeftEye
    case winkRightEye
    case smile
    case openMouth
    case turnHeadLeft
    case turnHeadRight
    case customBlendshape(name: String, minScore: Float)
}

public struct SecureFaceChallengeStep {
    public var challenge: SecureFaceChallenge
    public var holdDurationMilliseconds: Int
    public static var defaultSequence: [SecureFaceChallengeStep] { get }
    public static var easySequencePool: [SecureFaceChallengeStep] { get }
    public static var responsiveTwoStepSequence: [SecureFaceChallengeStep] { get }
    public static func randomEasySequence(count: Int) -> [SecureFaceChallengeStep]
}

public final class SecureFaceMediaPipeFaceLandmarker: NSObject {
    public struct Configuration {
        public var modelPath: String? // opcional
        public var modelName: String // default: face_landmarker
        public var modelFileExtension: String // default: task
        public var modelDirectory: String? // default: Models
        public var challengeSteps: [SecureFaceChallengeStep]
        public var challengeThresholds: SecureFaceChallengeThresholds
    }

    public weak var delegate: SecureFaceMediaPipeFaceLandmarkerDelegate?
    public weak var forwardCameraDelegate: SecureFaceCameraDelegate?
    public var onAssessment: ((SecureFaceFaceLandmarkAssessment) -> Void)?
    public var onError: ((Error) -> Void)?

    public init(configuration: Configuration) throws
    public func process(sampleBuffer: CMSampleBuffer)
    public func resetChallenges()
}

public final class SecureFaceFaceChallengeOverlayView: UIView

public struct SecureFaceFaceCropOptions {
    public var outputSize: Int
    public var paddingRatio: CGFloat
}

public final class SecureFaceFaceCropper {
    public init()
    public func makeBGRFaceCrop(
        from pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment,
        options: SecureFaceFaceCropOptions
    ) throws -> [UInt8]
}

public protocol SecureFaceIdentityEmbeddingProvider {
    var mode: SecureFaceIdentityConsistencyMode { get }
}

public struct SecureFaceTextureEmbeddingProvider: SecureFaceIdentityEmbeddingProvider
public final class SecureFaceFaceNetEmbeddingProvider: SecureFaceIdentityEmbeddingProvider

public final class SecureFaceIdentityConsistencyValidator {
    public struct Configuration {
        public var minimumRandomSnapshots: Int
        public var maximumRandomSnapshots: Int
        public var randomSnapshotIntervalMilliseconds: ClosedRange<Int>
        public var maxEmbeddingDistance: Float
        public var cropOptions: SecureFaceFaceCropOptions
    }

    public var capturedSnapshotCount: Int { get }
    public var canRunFinalValidation: Bool { get }
    public var capturedSnapshots: [SecureFaceIdentityConsistencySnapshot] { get }

    public init(
        configuration: SecureFaceIdentityConsistencyValidator.Configuration,
        cropper: SecureFaceFaceCropper,
        embeddingProvider: SecureFaceIdentityEmbeddingProvider
    )

    public func reset()

    public func processFrame(
        pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment
    )

    public func validateFinalFrame(
        pixelBuffer: CVPixelBuffer,
        assessment: SecureFaceFaceLandmarkAssessment
    ) throws -> SecureFaceIdentityConsistencyValidation
}
```

Errores definidos: `SecureFaceError` (`noCamera`, `cannotAddInput`, `cannotAddOutput`, `unauthorized`, `configurationFailed`, `invalidFrameRate`, `notConfigured`).

## Integracion en app demo

### 1) Integracion recomendada (CocoaPods)

Para que el SDK use MediaPipe en deteccion y retos desde cualquier demo, integra `SecureFaceSDK` via CocoaPods (el SDK arrastra `MediaPipeTasksVision` como dependencia transitiva).

`Podfile` ejemplo (demo consumiendo SDK local):

```ruby
platform :ios, '15.0'
use_frameworks!

target 'SecureFaceDemo' do
  pod 'SecureFaceSDK', :path => '../SecureFaceSDK'
end
```

Luego:
- `pod install`
- abre `SecureFaceDemo.xcworkspace`
- importa `SecureFaceSDK` en el código de la demo

### 1.b) Integracion alternativa (SPM)

En Xcode:
- `File > Add Packages...`
- Selecciona este repositorio/package de `SecureFaceSDK`.
- Vincula el producto `SecureFaceSDK` a tu target demo.

Nota: esta via puede usar fallback con `Vision` si `MediaPipeTasksVision` no esta enlazado en el target que compila el SDK.

### 2) Agregar permiso en `Info.plist`

Incluye:
- `NSCameraUsageDescription` con una descripcion clara para el usuario.

Ejemplo:
- `"Necesitamos acceso a la camara para capturar video facial de forma segura."`

### 3) Crear un `ViewController` de prueba

```swift
import UIKit
import AVFoundation
import SecureFaceSDK

final class DemoCameraViewController: UIViewController {
    private let camera = SecureFaceCamera()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        camera.delegate = self
        requestCameraPermissionAndSetup()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !camera.isRunning {
            camera.start()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        camera.stop()
    }

    private func requestCameraPermissionAndSetup() {
        switch SecureFaceCamera.authorizationStatus {
        case .authorized:
            configureAndStartCamera()
        case .notDetermined:
            SecureFaceCamera.requestPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureAndStartCamera()
                    } else {
                        self.showDeniedState()
                    }
                }
            }
        default:
            showDeniedState()
        }
    }

    private func configureAndStartCamera() {
        var config = SecureFaceCamera.Configuration()
        config.preset = .high
        config.videoOrientation = .portrait
        config.isMirrored = true
        config.preferredFPS = 30

        do {
            try camera.configure(config)
            let preview = camera.makePreviewLayer()
            preview.frame = view.bounds
            preview.videoGravity = .resizeAspectFill
            view.layer.insertSublayer(preview, at: 0)
            previewLayer = preview
            camera.start()
        } catch {
            print("SecureFaceSDK error: \(error)")
        }
    }

    private func showDeniedState() {
        let label = UILabel()
        label.text = "Permiso de camara denegado"
        label.textColor = .white
        label.textAlignment = .center
        label.frame = view.bounds
        view.addSubview(label)
    }
}

extension DemoCameraViewController: SecureFaceCameraDelegate {
    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput sampleBuffer: CMSampleBuffer) {
        // Procesa frame en tiempo real (Vision, ML, etc.)
    }

    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer) {
        // Opcional: acceso directo a pixel buffer
    }

    func secureFaceCamera(_ camera: SecureFaceCamera, didFail error: Error) {
        print("Camera failed: \(error)")
    }

    func secureFaceCamera(_ camera: SecureFaceCamera, didChangeRunning isRunning: Bool) {
        print("Camera running: \(isRunning)")
    }
}
```

### 4) Probar en dispositivo real

- Ejecuta la app demo en iPhone (recomendado).
- Verifica:
  - popup de permisos (solo cuando llamas `requestPermission`)
  - preview visible
  - recepcion de frames en delegado/closures
  - `start()` / `stop()` segun ciclo de vida

### 5) Registrar secreto de forma segura (Keychain)

```swift
import SecureFaceSDK

let secretStore = SecureFaceSecretStore()

let status = try secretStore.registerIfNeeded()
switch status {
case .created:
    print("Secreto generado y guardado en Keychain.")
case .existing:
    print("Ya existia secreto previo en Keychain.")
}

// Leer secreto cuando el SDK lo necesite para autenticacion/firma
let secret = try secretStore.secret()
print("Longitud del secreto: \(secret.count)")

// Rotacion manual (por revocacion, fraude, etc.)
let rotatedSecret = try secretStore.rotateSecret()
print("Secreto rotado: \(rotatedSecret.count)")
```

### 6) Resolucion de MediaPipe

- Si integras el SDK por CocoaPods (`pod 'SecureFaceSDK'`), MediaPipe queda resuelto por el propio SDK y no debes añadir `MediaPipeTasksVision` manualmente en cada demo.
- Si integras el SDK solo por SPM, el flujo puede entrar en fallback con `Vision` cuando `MediaPipeTasksVision` no este disponible en compilacion para el target del SDK.

### 7) Deteccion en directo + restricciones + overlay responsive

```swift
import UIKit
import AVFoundation
import SecureFaceSDK

final class FaceGateViewController: UIViewController {
    private let camera = SecureFaceCamera()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var detector: SecureFaceMediaPipeFaceDetector?
    private let overlay = SecureFaceFaceGateOverlayView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupOverlay()
        configureCameraAndDetector()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func setupOverlay() {
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            overlay.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])
    }

    private func configureCameraAndDetector() {
        var cameraConfig = SecureFaceCamera.Configuration()
        cameraConfig.pixelFormatType = kCVPixelFormatType_32BGRA
        cameraConfig.preferredFPS = 30

        do {
            try camera.configure(cameraConfig)
            let preview = camera.makePreviewLayer()
            preview.frame = view.bounds
            preview.videoGravity = .resizeAspectFill
            view.layer.insertSublayer(preview, at: 0)
            previewLayer = preview

            let detectorConfig = SecureFaceMediaPipeFaceDetector.Configuration(
                rules: .init(requiresSingleFace: true, minConfidence: 0.80),
                minDetectionConfidence: 0.80,
                minSuppressionThreshold: 0.3
            )
            let detector = try SecureFaceMediaPipeFaceDetector(configuration: detectorConfig)
            detector.delegate = overlay
            camera.delegate = detector
            self.detector = detector

            camera.start()
        } catch {
            overlay.apply(error: error)
        }
    }
}
```

### 8) Landmarks + challenges en vivo (MediaPipe FaceLandmarker)

```swift
import UIKit
import AVFoundation
import SecureFaceSDK

final class FaceChallengeViewController: UIViewController {
    private let camera = SecureFaceCamera()
    private var landmarker: SecureFaceMediaPipeFaceLandmarker?
    private let challengeOverlay = SecureFaceFaceChallengeOverlayView()
    private let captureButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        setupOverlay()
        setupCaptureButton()
        setupPipeline()
    }

    private func setupOverlay() {
        view.addSubview(challengeOverlay)
        NSLayoutConstraint.activate([
            challengeOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            challengeOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            challengeOverlay.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])
    }

    private func setupCaptureButton() {
        captureButton.translatesAutoresizingMaskIntoConstraints = false
        captureButton.setTitle("Tomar foto", for: .normal)
        captureButton.isEnabled = false
        view.addSubview(captureButton)
        NSLayoutConstraint.activate([
            captureButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            captureButton.bottomAnchor.constraint(equalTo: challengeOverlay.topAnchor, constant: -16)
        ])
    }

    private func setupPipeline() {
        var cameraConfig = SecureFaceCamera.Configuration()
        cameraConfig.pixelFormatType = kCVPixelFormatType_32BGRA
        cameraConfig.preferredFPS = 30

        do {
            try camera.configure(cameraConfig)

            let challengeConfig = SecureFaceMediaPipeFaceLandmarker.Configuration(
                challengeSteps: SecureFaceChallengeStep.randomEasySequence(count: 1),
                challengeThresholds: .init(
                    blinkMinScore: 0.70,
                    smileMinScore: 0.70,
                    mouthOpenMinScore: 0.70
                )
            )

            let landmarker = try SecureFaceMediaPipeFaceLandmarker(configuration: challengeConfig)
            landmarker.delegate = challengeOverlay // prueba visual en pantalla
            landmarker.onAssessment = { [weak self] assessment in
                print("Faces:", assessment.faceCount)
                print("Yaw:", assessment.yawScore)
                print("Challenge completed:", assessment.isChallengeSequenceCompleted)
                print("Progress:", assessment.challengeProgress.completedSteps, "/", assessment.challengeProgress.totalSteps)
                print("Current step satisfied:", assessment.challengeProgress.isCurrentStepSatisfied)
                self?.captureButton.isEnabled = assessment.isChallengeSequenceCompleted
            }
            landmarker.onError = { error in
                print("Landmarker error:", error.localizedDescription)
            }

            camera.delegate = landmarker
            self.landmarker = landmarker
            camera.start()
        } catch {
            print("Setup error:", error)
        }
    }
}
```

### 9) Recorte facial en SDK a BGR `160x160x3`

```swift
import SecureFaceSDK

final class FaceChallengeViewController: UIViewController, SecureFaceCameraDelegate {
    private let cropper = SecureFaceFaceCropper()
    private var lastPixelBuffer: CVPixelBuffer?
    private var lastAssessment: SecureFaceFaceLandmarkAssessment?

    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer) {
        lastPixelBuffer = pixelBuffer
    }

    private func handleAssessment(_ assessment: SecureFaceFaceLandmarkAssessment) {
        lastAssessment = assessment

        guard assessment.isChallengeSequenceCompleted,
              let pixelBuffer = lastPixelBuffer else { return }

        do {
            let bgr160 = try cropper.makeBGRFaceCrop(
                from: pixelBuffer,
                assessment: assessment,
                options: .init(outputSize: 160, paddingRatio: 0.18)
            )
            // bgr160.count == 160 * 160 * 3
            // Enviar a tu modelo / backend
            print("BGR bytes:", bgr160.count)
        } catch {
            print("Face crop error:", error.localizedDescription)
        }
    }
}
```

### 10) Validacion de identidad consistente (snapshots random + foto final)

```swift
import SecureFaceSDK

final class FaceChallengeViewController: UIViewController, SecureFaceCameraDelegate {
    private let cropper = SecureFaceFaceCropper()
    private let faceNetProvider = try! SecureFaceFaceNetEmbeddingProvider(
        configuration: .init(
            modelPath: Bundle.main.path(
                forResource: "facenet_512",
                ofType: "mlmodelc"
            )!
        )
    )
    private let identityValidator = SecureFaceIdentityConsistencyValidator(
        configuration: .init(
            minimumRandomSnapshots: 3,
            maximumRandomSnapshots: 6,
            randomSnapshotIntervalMilliseconds: 350...900,
            maxEmbeddingDistance: 0.80,
            cropOptions: .init(outputSize: 160, paddingRatio: 0.18)
        ),
        embeddingProvider: faceNetProvider
    )

    private var lastPixelBuffer: CVPixelBuffer?
    private var lastAssessment: SecureFaceFaceLandmarkAssessment?

    func secureFaceCamera(_ camera: SecureFaceCamera, didOutput pixelBuffer: CVPixelBuffer) {
        lastPixelBuffer = pixelBuffer

        if let assessment = lastAssessment {
            identityValidator.processFrame(
                pixelBuffer: pixelBuffer,
                assessment: assessment
            )
        }
    }

    private func handleAssessment(_ assessment: SecureFaceFaceLandmarkAssessment) {
        lastAssessment = assessment
    }

    private func captureAndSendIfValid() {
        guard let pixelBuffer = lastPixelBuffer,
              let assessment = lastAssessment,
              assessment.isChallengeSequenceCompleted else { return }

        do {
            let validation = try identityValidator.validateFinalFrame(
                pixelBuffer: pixelBuffer,
                assessment: assessment
            )

            guard validation.assessment.isAccepted else {
                print("Identidad inconsistente:", validation.assessment.decision)
                identityValidator.reset()
                return
            }

            // validation.finalFaceCropBGR -> imagen final a enviar
            // validation.randomSnapshots -> capturas random para auditoria opcional
            print("Validacion de identidad OK. Enviar al backend.")
        } catch {
            print("Error validando identidad:", error.localizedDescription)
        }
    }
}
```

## Notas tecnicas

- Este SDK no muestra permisos automaticamente por su cuenta.
- `configure(_:)` requiere estado autorizado (`.authorized`).
- `isRunning` y la sesion se gestionan de forma thread-safe.
- Logging opcional:
  - `camera.isLoggingEnabled = true`
  - `camera.logHandler = { print($0) }`
- `SecureFaceSecretStore` usa Keychain con `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` por defecto.
- Para MediaPipe en vivo, `SecureFaceCamera.Configuration.pixelFormatType` debe ser `kCVPixelFormatType_32BGRA`.
- El detector busca por defecto `Models/blaze_face_short_range.tflite` en `Bundle.module` (y fallback a `Bundle.main`).
- `SecureFaceFaceGateRules` usa por defecto `minConfidence = 0.80` (80%).
- Si prefieres ruta manual, puedes pasar `modelPath` en `SecureFaceMediaPipeFaceDetector.Configuration`.
- Si MediaPipe no esta enlazado en el target del SDK, `SecureFaceMediaPipeFaceDetector` usa `Vision` como fallback.
- Para `SecureFaceMediaPipeFaceLandmarker`, el modelo por defecto es `Models/face_landmarker.task`.
- Si MediaPipe no esta enlazado en el target del SDK, `SecureFaceMediaPipeFaceLandmarker` usa fallback con `Vision` y selecciona retos aleatorios degradados (presencia estable, mover izquierda/derecha, acercar/alejar).
- `SecureFaceMediaPipeFaceLandmarker.Configuration` propone por defecto 1 reto aleatorio (pool facil) para habilitar captura al completarlo.
- Si envias `challengeSteps: []`, el SDK aplica fallback automatico a 1 reto aleatorio para evitar captura sin reto.
- Retos disponibles incluyen guiño de un solo ojo: `winkLeftEye` y `winkRightEye`.
- Los umbrales por defecto para retos de blendshapes son 0.70 (70%) en parpadeo, sonrisa y apertura de boca.
- Yaw para challenges de giro se calcula con landmarks (nariz vs pomulos) y puede requerir ajuste de umbral segun dispositivo.
- La validacion de identidad soporta proveedor por embeddings; para produccion usa `SecureFaceFaceNetEmbeddingProvider` con modelo FaceNet CoreML.

## Testing

Incluye test unitario base en:
- `Tests/SecureFaceSDKTests/SecureFaceSDKTests.swift`
