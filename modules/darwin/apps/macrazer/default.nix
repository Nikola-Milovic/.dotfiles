{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
let
  cfg = config.${namespace}.apps.macrazer;
in
{
  options.${namespace}.apps.macrazer.enable =
    lib.${namespace}.mkBoolOpt true
      "Whether to install MacRazer on Homebrew-managed Macs.";

  config = lib.mkIf (cfg.enable && config.${namespace}.system.homebrew.enable) {
    nix-homebrew.taps."nikola/homebrew-peripherals" = pkgs.writeTextDir "Casks/macrazer.rb" (
      builtins.readFile ./macrazer.rb
    );
    homebrew.casks = [ "nikola/peripherals/macrazer" ];
  };
}
