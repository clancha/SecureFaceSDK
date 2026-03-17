Pod::Spec.new do |s|
  s.name             = 'SecureFaceSDK'
  s.version          = '0.1.0'
  s.summary          = 'SDK iOS para captura segura facial y liveness challenges.'
  s.description      = <<-DESC
SecureFaceSDK encapsula camara frontal, deteccion facial y secuencia de retos
(liveness) con overlays UIKit. Este pod integra MediaPipeTasksVision como
dependencia del propio SDK para evitar configuracion por cada app demo.
  DESC
  s.homepage         = 'https://example.com/SecureFaceSDK'
  s.license          = { :type => 'MIT' }
  s.author           = { 'SecureFace Team' => 'dev@secureface.local' }
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.9'

  s.source           = { :git => 'https://example.com/SecureFaceSDK.git', :tag => s.version.to_s }

  s.source_files     = 'Sources/SecureFaceSDK/**/*.{swift}'
  s.resources        = 'Sources/SecureFaceSDK/Resources/Models/*'

  s.frameworks       = 'AVFoundation', 'UIKit', 'Security', 'Vision'
  s.dependency       'MediaPipeTasksVision'
end
