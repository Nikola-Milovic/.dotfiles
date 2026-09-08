{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.programs.graphical.aseprite;
in
{
  options.${namespace}.programs.graphical.aseprite = {
    enable = mkEnableOption "Aseprite";
  };

  config = mkIf cfg.enable {
    ${namespace}.impermanence.directories = [ ".config/aseprite" ];

    # Aseprite also ships bsdunzip; prefer the standalone libarchive tools.
    home.packages = [ (lib.lowPrio pkgs.aseprite) ];
  };
}
