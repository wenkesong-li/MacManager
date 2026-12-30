cask "mac-manager" do
  version "3.2.0"
  sha256 "9d46bb93a7239f183c5c8336c66695bbdb93cf0b7c1183970bb7080793a27dd1"

  # Homebrew dropped the optional URL hostname check (Homebrew/brew#23280);
  # keeping it only produced a brew-update warning (issue #147). url and
  # homepage already share github.com/wenkesong-li/MacManager.
  url "https://github.com/wenkesong-li/MacManager/releases/download/v#{version}/MacManager-#{version}.dmg"
  name "Mac Manager"
  desc "Mac utilities, clipboard, screenshots, archives and maintenance"
  homepage "https://github.com/wenkesong-li/MacManager"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Symbol form means "this release or newer"; the old comparison-string
  # form (">= :sonoma") is deprecated by Homebrew and warns on every install.
  depends_on macos: :sonoma
  depends_on arch: :arm64

  app "Mac Manager.app"

  # Quit a running Mac Manager before upgrading/uninstalling so the old copy is
  # cleanly replaced instead of lingering (macOS can't swap a running app).
  uninstall quit: "com.wenkesongli.MacManager"

  zap trash: [
    "~/Library/Application Support/MacManager",
    "~/Library/Caches/com.wenkesongli.MacManager",
    "~/Library/HTTPStorages/com.wenkesongli.MacManager",
    "~/Library/Logs/MacManager",
    "~/Library/Preferences/com.wenkesongli.MacManager.plist",
    "~/Library/Preferences/com.wenkesongli.MacManager.shared.plist",
    "~/Library/Saved Application State/com.wenkesongli.MacManager.savedState",
  ]

  caveats <<~EOS
    Some features (Mail, Safari, Privacy scans) require Full Disk Access:
      System Settings → Privacy & Security → Full Disk Access
  EOS
end
