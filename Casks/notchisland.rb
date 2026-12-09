cask "notchisland" do
  version "1.4.3"
  sha256 "18210f06d59dced9cafd5452c12daf27ceae4bac0ce7fb67a49fd1b92b15bcb7"

  url "https://github.com/someswararaomarni/NotchIsland/releases/download/v#{version}/NotchIsland-#{version}.zip"
  name "NotchIsland"
  desc "Dynamic Island for the Mac notch: now playing, live activities, notifications, tools"
  homepage "https://github.com/someswararaomarni/NotchIsland"

  auto_updates true
  depends_on macos: :sonoma

  app "NotchIsland.app"

  # Not notarized: clear the download quarantine so macOS lets it open.
  postflight do
    system_command "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "#{appdir}/NotchIsland.app"]
  end

  uninstall quit: "app.notchisland.NotchIsland",
            login_item: "NotchIsland"

  zap trash: [
    "~/Library/Application Support/NotchIsland",
    "~/Library/Caches/app.notchisland.NotchIsland",
    "~/Library/Preferences/app.notchisland.NotchIsland.plist",
  ]

  caveats <<~EOS
    NotchIsland has no Dock icon: hover the notch (or press ⌥⌘N) to open it.
    It asks for each macOS permission only when you use that feature.
    Full permissions list: https://github.com/someswararaomarni/NotchIsland#permissions
  EOS
end
