class Yique < Formula
  desc "Menu bar translation and local OCR for macOS"
  homepage "https://github.com/jasondu/yique"
  url "https://github.com/jasondu/yique/releases/download/v0.1.0/yique-0.1.0.tar.gz"
  version "0.1.0"
  sha256 "4ecb8a822185a85530fa022668d261ce5e52a1473bf2937b5618796ef2d758e8"

  depends_on xcode: ["16.0", :build] unless MacOS::CLT.installed?
  depends_on macos: :sequoia

  def install
    system "bash", "scripts/build.sh"
    prefix.install "dist/Yique.app"
  end

  def caveats
    <<~EOS
      Launch from Finder with Go > Go to Folder:
        #{opt_prefix}/Yique.app
      To keep a shortcut, drag the application to your Dock.
    EOS
  end

  test do
    app = prefix/"Yique.app"
    assert_path_exists app/"Contents/Resources/Yique.icns"
    system "/usr/bin/codesign", "--verify", "--strict", "--deep", app
    assert_predicate app/"Contents/MacOS/Yique", :executable?
    info = app/"Contents/Info.plist"
    assert_equal version.to_s, shell_output("/usr/bin/plutil -extract CFBundleShortVersionString raw #{info}").strip
  end
end
