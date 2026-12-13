class OsxStatsNano < Formula
  desc "Lightweight CPU, memory, GPU and network monitor for the macOS menu bar"
  homepage "https://github.com/hefeicoder/osx_stats_nano"
  url "https://github.com/hefeicoder/osx_stats_nano/archive/refs/tags/v1.0.10.tar.gz"
  sha256 "e3b58c7c6a0377c73330e2b515821b3ae208b13ceb3f68f5db7ff8c5b939e1de"
  license "MIT"

  depends_on macos: :ventura

  def install
    system "swift", "build", *std_swift_args

    # Keep the app in the keg so upgrades and removal never touch /Applications.
    app = libexec/"OSXStatsNano.app"
    contents = app/"Contents"
    (contents/"MacOS").install ".build/release/OSXStatsNano"
    (contents/"Resources").mkpath
    system "sips", "-z", "512", "512", "-s", "format", "icns", "icon.png",
                   "--out", contents/"Resources/AppIcon.icns"
    plist = contents/"Info.plist"
    plist.write({
      CFBundleIdentifier:         "com.hefeicoder.osx-stats-nano",
      CFBundleName:               "OSX Stats Nano",
      CFBundleExecutable:         "OSXStatsNano",
      CFBundlePackageType:        "APPL",
      CFBundleVersion:            version.to_s,
      CFBundleShortVersionString: version.to_s,
      CFBundleIconFile:           "AppIcon",
      LSMinimumSystemVersion:     "13.0",
      LSUIElement:                true,
      NSHighResolutionCapable:    true,
    }.to_json)
    system "plutil", "-convert", "xml1", plist
    system "codesign", "--force", "--sign", "-", app

    (bin/"osx-stats-nano").write <<~SH
      #!/bin/sh
      exec /usr/bin/open "#{opt_libexec}/OSXStatsNano.app"
    SH
  end

  def caveats
    <<~EOS
      To launch OSX Stats Nano in the menu bar, run:
        osx-stats-nano
      Quit any existing copy first.
    EOS
  end

  test do
    app = opt_libexec/"OSXStatsNano.app"
    assert_path_exists app/"Contents/Resources/AppIcon.icns"
    assert_predicate app/"Contents/MacOS/OSXStatsNano", :executable?
    assert_predicate bin/"osx-stats-nano", :executable?
    system "/usr/bin/codesign", "--verify", "--strict", app
    assert_equal version.to_s, shell_output("/usr/bin/plutil -extract CFBundleShortVersionString raw " \
                                            "#{app}/Contents/Info.plist").strip
  end
end
