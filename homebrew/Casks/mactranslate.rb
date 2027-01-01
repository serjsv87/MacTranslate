cask "mactranslate" do
  version "1.0.7"
  sha256 :no_check

  url "https://github.com/serjsv87/MacTranslate/releases/download/v#{version}/MacTranslate.dmg"
  name "MacTranslate"
  desc "Native macOS offline-first translation utility powered by Apple Neural Engine"
  homepage "https://github.com/serjsv87/MacTranslate"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "MacTranslate.app"
  binary "#{appdir}/MacTranslate.app/Contents/MacOS/MacTranslate", target: "mactranslate"

  zap trash: [
    "~/Library/Preferences/com.mactranslate.app.plist",
    "~/Library/Application Support/MacTranslate",
    "~/Library/Caches/com.mactranslate.app",
  ]

  caveats <<~EOS
    MacTranslate is currently ad-hoc signed (open-source community build).
    If macOS Gatekeeper blocks the first launch, run:
      xattr -cr /Applications/MacTranslate.app
  EOS
end
