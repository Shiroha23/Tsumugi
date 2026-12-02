#
# 替代 media_kit_libs_ios_video 1.1.4 的 podspec（docs/architecture.md §6.4.6 第 2 项）。
# 原包在这里运行 Makefile，下载 media-kit 2023 年构建的 libmpv（mpv 0.36 + FFmpeg 6.0）的多个 xcframework；
# 本项目改为运行 fetch_libmpv.sh：按 ios/libmpv.lock 下载自建的 Mpv.xcframework（mpv + FFmpeg 及全部依赖静态链接进
# 一个 Mpv.framework），校验 sha256 后放到 Frameworks/。
#
Pod::Spec.new do |s|
  fetch = File.join(File.expand_path(__dir__), 'fetch_libmpv.sh')
  unless system('/bin/bash', fetch)
    raise "media_kit_libs_ios_video: #{fetch} failed (see the output above)"
  end

  s.name             = 'media_kit_libs_ios_video'
  s.version          = '1.1.4'
  s.summary          = 'iOS native libraries for package:media_kit (Tsumugi self-built libmpv)'
  s.description      = <<-DESC
  iOS dependency package for package:media_kit, bundling the libmpv built by Tsumugi-libmpv.
                       DESC
  s.homepage         = 'https://github.com/Shiroha23/Tsumugi'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Hitesh Kumar Saini' => 'saini123hitesh@gmail.com' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'

  s.vendored_frameworks = 'Frameworks/Mpv.xcframework'

  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    # Flutter.framework does not contain a i386 slice.
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
  }
  s.swift_version = '5.0'
end
