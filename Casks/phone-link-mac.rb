cask "phone-link-mac" do
  version "1.0.0"
  sha256 "8078cdd99ea9a28b947ee1c876d0483e17e3bea3cd202ad6ae06cfb347abab9e"

  url "https://github.com/Satyamjha108/phone-link-mac/releases/download/v#{version}/PhoneLinkMac.dmg"
  name "Phone Link for Mac"
  desc "Native Microsoft Phone Link alternative for macOS & Android over local Wi-Fi"
  homepage "https://github.com/Satyamjha108/phone-link-mac"

  depends_on macos: ">= :sonoma"

  app "PhoneLinkMac.app"

  caveats <<~EOS
    Phone Link for Mac is ad-hoc signed. If macOS Gatekeeper blocks the first launch, run:
      xattr -cr "/Applications/PhoneLinkMac.app"

    Install the Android Companion APK from the same release:
      https://github.com/Satyamjha108/phone-link-mac/releases/tag/v#{version}
  EOS

  zap trash: [
    "~/Library/Preferences/com.phonelink.mac.plist",
    "~/Downloads/PhoneLink",
  ]
end
