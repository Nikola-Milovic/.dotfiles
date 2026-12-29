{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.${namespace}.desktop.addons.gammastep;
in
{
  options.${namespace}.desktop.addons.gammastep = {
    enable = mkEnableOption "gammastep";
  };

  config = mkIf cfg.enable { home.packages = [ pkgs.wl-gammarelay-rs ]; };
}
