Pod::Spec.new do |s|
  s.name             = 'background_render'
  s.version          = '0.0.1'
  s.summary          = 'Keeps LYRICS Studio rendering when the app is in the background.'
  s.description      = 'Continued processing task (iOS 26+) and a background task fallback.'
  s.homepage         = 'https://github.com/AffanNamu/lyrics'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'LYRICS Studio'
  s.source           = { :path => '.' }
  s.source_files = 'background_render/Sources/background_render/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.frameworks = 'BackgroundTasks', 'UIKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
