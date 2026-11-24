cask "macrazer" do
  version "0.10.0"
  sha256 "19979b95d376ef3eb6994443e52b5d913a54bab1559fb643b0bfa64dbca3633f"

  url "https://github.com/SorcRR/MacRazer/releases/download/v#{version}/MacRazer-#{version}.dmg"
  name "MacRazer"
  desc "Configure Razer peripherals from the macOS menu bar"
  homepage "https://github.com/SorcRR/MacRazer"

  auto_updates true

  app "MacRazer.app"
end
