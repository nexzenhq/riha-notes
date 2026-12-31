Pod::Spec.new do |s|
  s.name           = 'RihaInk'
  s.version        = '1.0.0'
  s.summary        = 'The ink canvas of Riha Notes'
  s.license        = 'GPL-3.0'
  s.author         = 'Riha Notes'
  s.homepage       = 'https://rihanotes.nexzen.sh'
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '5.9'
  s.source         = { git: '' }
  s.static_framework = true

  s.dependency 'ExpoModulesCore'
  # The same version as in Package.swift.
  s.dependency 'ZIPFoundation', '~> 0.9.21'

  s.source_files = '**/*.swift'
  # Core also builds as a Swift package, so its tests run without a device.
  s.exclude_files = 'Package.swift', 'Tests/**/*', '.build/**/*'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'SWIFT_COMPILATION_MODE' => 'wholemodule' }
end
