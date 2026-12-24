require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "ReactNativeBlur"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = package["homepage"]
  s.license      = package["license"]
  s.authors      = package["author"]

  # TUGEN: macOS port (macos/) — AppKit and Core Animation instead of UIKit; iOS sources stay iOS-only
  s.platforms    = { :ios => min_ios_version_supported, :osx => "14.0" }
  s.source       = { :git => "https://github.com/sbaiahmed1/react-native-blur.git", :tag => "#{s.version}" }

  s.ios.source_files = "ios/**/*.{h,m,mm,cpp,swift}"
  s.osx.source_files = "macos/**/*.{h,m,mm}"
  s.swift_version = '5.0'
  s.module_name = "ReactNativeBlur"
  s.ios.private_header_files = "ios/**/*.h"
  s.osx.private_header_files = "macos/**/*.h"
  s.osx.frameworks = "AppKit", "QuartzCore"

  install_modules_dependencies(s)
end
