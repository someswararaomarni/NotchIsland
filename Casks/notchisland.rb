cask "notchisland" do
  version "1.3.1"
  sha256 "cdba8958fed079f41f5b679233ae8e28a8fb5f24f9c1dd27704b8838c1cc2dc6"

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
