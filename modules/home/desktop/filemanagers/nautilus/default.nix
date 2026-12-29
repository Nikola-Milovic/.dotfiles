{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.${namespace}.desktop.filemanagers.nautilus;
in
{
  options.${namespace}.desktop.filemanagers.nautilus = {
    enable = mkEnableOption "Gnome file manager";
  };

  config = mkIf cfg.enable {
    home.packages = [ pkgs.nautilus ];

    ${namespace}.desktop.wms.sway.filemanager = pkgs.nautilus;
  };
}
