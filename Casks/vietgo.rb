cask "vietgo" do
  version "1.0.6"
  sha256 "337e94a584485c1557c36fbb6892052310f81855f16d3ef56e7b4b42fc1c04d6"

  url "https://github.com/haiquang/VietGo/releases/download/v#{version}/VietGo-v#{version}-macos-arm64.dmg"
  name "VietGo"
  desc "Native macOS Vietnamese input engine supporting Telex and VNI"
  homepage "https://github.com/haiquang/VietGo"

  depends_on macos: :sonoma
  depends_on arch: :arm64

  app "VietGo.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:         ["-rd", "com.apple.quarantine", "{{appdir}}/VietGo.app"],
        must_succeed: false
  end

  uninstall quit: "org.vietgo.VietGo"

  zap trash: [
    "~/Library/Preferences/org.vietgo.VietGo.plist",
  ]

  caveats <<~EOS
    Sau khi mở VietGo lần đầu, hãy cấp quyền Trợ năng (Accessibility) tại:
      System Settings → Privacy & Security → Accessibility → bật VietGo
  EOS
end
