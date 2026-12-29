{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.programs.graphical.vlc;
in
{
  options.${namespace}.programs.graphical.vlc = {
    enable = mkEnableOption "vlc";
  };

  config = mkIf cfg.enable { home.packages = [ pkgs.vlc ]; };
}
